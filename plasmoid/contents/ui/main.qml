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
        call("SetOpacity", "i", [new DBus.int32(dimOpacity)], reply => {});
    }

    function setDimEnabled(enabled) {
        dimEnabled = enabled;
        call("SetEnabled", "b", [new DBus.bool(enabled)], reply => {});
    }

    DBus.DBusServiceWatcher {
        id: watcher
        busType: DBus.BusType.Session
        watchedService: "org.kde.kdedimmer"
        onRegisteredChanged: if (registered) root.refresh()
    }

    onExpandedChanged: if (expanded) refresh()

    Plasmoid.icon: "brightness-low"
    Plasmoid.status: running ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus
    toolTipMainText: i18n("Screen Dimmer")
    toolTipSubText: !running ? i18n("Not running")
        : dimEnabled ? i18n("%1% dim", dimOpacity)
        : i18n("Disabled")

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Enabled")
            checkable: true
            checked: root.dimEnabled
            enabled: root.running
            onTriggered: root.setDimEnabled(checked)
        }
    ]

    // Left-click: popup, middle-click: toggle, scroll up: less dim
    compactRepresentation: MouseArea {
        property bool wasExpanded: false

        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        hoverEnabled: true
        onEntered: root.refresh()
        onPressed: mouse => wasExpanded = root.expanded
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton) {
                root.setDimEnabled(!root.dimEnabled);
            } else {
                root.expanded = !wasExpanded;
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
            active: parent.containsMouse
        }
    }

    fullRepresentation: RowLayout {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 16
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents3.Label {
            text: i18n("Dim:")
        }

        PlasmaComponents3.Slider {
            Layout.fillWidth: true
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
