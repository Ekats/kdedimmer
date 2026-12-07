pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.workspace.dbus as DBus

// Tray UI for the kdedimmer daemon, which owns the overlays and exposes
// org.kde.kdedimmer on the session bus.
PlasmoidItem {
    id: root

    property int dimOpacity: 50
    property bool dimEnabled: true
    readonly property bool running: watcher.registered

    function call(member, signature, args, resolve) {
        DBus.SessionBus.asyncCall({
            "service": "org.kde.kdedimmer",
            "path": "/Dimmer",
            "interface": "org.kde.kdedimmer",
            "member": member,
            "signature": signature,
            "arguments": args,
        }, resolve, reply => {});
    }

    // The daemon has no change signals (CLI/shortcuts change it too), so
    // re-read state whenever the user is about to look at it
    function refresh() {
        call("GetOpacity", "", [], reply => root.dimOpacity = reply.value?.value ?? reply.value);
        call("GetEnabled", "", [], reply => root.dimEnabled = reply.value?.value ?? reply.value);
    }

    function setDimOpacity(value) {
        dimOpacity = Math.max(0, Math.min(90, value));
        if (dimOpacity > 0) dimEnabled = true;
        // The encoder treats the signature as one type covering the whole
        // argument list, so it must be a struct: "(i)", not "i"
        call("SetOpacity", "(i)", [dimOpacity], reply => {});
    }

    function setDimEnabled(enabled) {
        dimEnabled = enabled;
        call("SetEnabled", "(b)", [enabled], reply => {});
    }

    DBus.DBusServiceWatcher {
        id: watcher
        busType: DBus.BusType.Session
        watchedService: "org.kde.kdedimmer"
        onRegisteredChanged: if (registered) root.refresh()
    }

    Plasmoid.icon: "brightness-low"
    Plasmoid.status: running ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus
    toolTipMainText: i18n("Screen Dimmer")
    toolTipSubText: !running ? i18n("Not running")
        : dimEnabled ? i18n("%1% dim", dimOpacity)
        : i18n("Disabled")

    preferredRepresentation: compactRepresentation

    // Left-click: popup, middle-click: toggle, scroll up: less dim
    compactRepresentation: MouseArea {
        id: compact

        property bool wasVisible: false

        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true
        onEntered: root.refresh()
        onPressed: mouse => wasVisible = popup.visible
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton) {
                root.setDimEnabled(!root.dimEnabled);
            } else {
                popup.visible = !wasVisible;
            }
        }
        onWheel: wheel => {
            if (wheel.angleDelta.y !== 0) {
                root.setDimOpacity(root.dimOpacity + (wheel.angleDelta.y > 0 ? -5 : 5));
            }
        }

        Kirigami.Icon {
            anchors.fill: parent
            source: Plasmoid.icon
            active: compact.containsMouse
        }

        // Our own popup instead of the tray's shared one, which has a fixed
        // 24x24 gridUnit minimum. Same window type and placement settings as
        // the tray's AppletPopup, so it looks and positions natively.
        PlasmaCore.PopupPlasmaWindow {
            id: popup

            visualParent: compact
            popupDirection: switch (Plasmoid.location) {
                case PlasmaCore.Types.TopEdge: return Qt.BottomEdge;
                case PlasmaCore.Types.LeftEdge: return Qt.RightEdge;
                case PlasmaCore.Types.RightEdge: return Qt.LeftEdge;
                default: return Qt.TopEdge;
            }
            floating: Plasmoid.location === PlasmaCore.Types.Floating
            margin: (Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersFloatingApplets)
                ? Kirigami.Units.largeSpacing : 0
            removeBorderStrategy: floating ? PlasmaCore.PopupPlasmaWindow.AtScreenEdges
                : PlasmaCore.PopupPlasmaWindow.AtScreenEdges | PlasmaCore.PopupPlasmaWindow.AtPanelEdges
            hideOnWindowDeactivate: true

            // PlasmaWindow doesn't follow mainItem's size; drive it from content
            width: row.implicitWidth + leftPadding + rightPadding
            height: row.implicitHeight + topPadding + bottomPadding

            onVisibleChanged: if (visible) {
                root.refresh();
                requestActivate();
            }

            mainItem: Loader {
                id: row
                sourceComponent: dimRow
                focus: true
                Keys.onEscapePressed: popup.visible = false

                HoverHandler {
                    id: hover
                }
            }

            // Auto-hide 3s after opening or after the mouse leaves
            Timer {
                interval: 3000
                running: popup.visible && !hover.hovered
                onTriggered: popup.visible = false
            }
        }
    }

    // Only shown if the user moves the entry into the tray's hidden section
    fullRepresentation: dimRow
    onExpandedChanged: if (root.expanded) refresh()

    Component {
        id: dimRow

        RowLayout {
            spacing: Kirigami.Units.smallSpacing

            PlasmaComponents3.Switch {
                checked: root.dimEnabled
                enabled: root.running
                onToggled: root.setDimEnabled(checked)
            }

            PlasmaComponents3.Slider {
                Layout.fillWidth: true
                Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                from: 0
                to: 90
                stepSize: 1
                value: root.dimOpacity
                enabled: root.running
                onMoved: root.setDimOpacity(Math.round(value))
            }

            PlasmaComponents3.Label {
                Layout.minimumWidth: Kirigami.Units.gridUnit * 2
                horizontalAlignment: Text.AlignRight
                text: root.running ? i18n("%1%", root.dimOpacity) : i18n("Off")
            }
        }
    }
}
