#include <QApplication>
#include <QWidget>
#include <QPainter>
#include <QScreen>
#include <QWindow>
#include <QDBusConnection>
#include <QDBusInterface>
#include <QDBusReply>
#include <QCommandLineParser>
#include <QTimer>
#include <QPointer>

#include <LayerShellQt/Shell>
#include <LayerShellQt/Window>

#include <qpa/qplatformnativeinterface.h>
#include <wayland-client.h>

#define DBUS_SERVICE "org.kde.kdedimmer"
#define DBUS_PATH "/Dimmer"
#define DBUS_INTERFACE "org.kde.kdedimmer"

class DimOverlay : public QWidget {
    Q_OBJECT
public:
    DimOverlay(QScreen *screen, QWidget *parent = nullptr)
        : QWidget(parent), m_screen(screen), m_opacity(50) {
        setWindowFlags(Qt::FramelessWindowHint | Qt::Tool);
        setAttribute(Qt::WA_TranslucentBackground);
        setAttribute(Qt::WA_NoSystemBackground);
        setAttribute(Qt::WA_ShowWithoutActivating);
        setAutoFillBackground(false);
        setScreen(screen);
        setGeometry(screen->geometry());
    }

    void setDimOpacity(int opacity) {
        m_opacity = qBound(0, opacity, 90);
        update();
    }

    int dimOpacity() const { return m_opacity; }

protected:
    void paintEvent(QPaintEvent *) override {
        QPainter p(this);
        p.setCompositionMode(QPainter::CompositionMode_Source);
        p.fillRect(rect(), QColor(0, 0, 0, m_opacity * 255 / 100));
    }

    void showEvent(QShowEvent *event) override {
        QWidget::showEvent(event);
        configureLayerShell();
        QTimer::singleShot(50, this, &DimOverlay::configureLayerShell);
    }

private:
    void configureLayerShell() {
        auto *window = windowHandle();
        if (!window) return;

        auto *lsh = LayerShellQt::Window::get(window);
        if (!lsh) return;

        if (m_screen)
            lsh->setScreen(m_screen);
        // KWin types unknown scopes as Normal windows, which Show Desktop
        // hides and the Alt+Tab highlight fades out; docks are exempt from both
        lsh->setScope(QStringLiteral("dock"));
        lsh->setLayer(LayerShellQt::Window::LayerOverlay);
        lsh->setAnchors(LayerShellQt::Window::Anchors(
            LayerShellQt::Window::AnchorTop |
            LayerShellQt::Window::AnchorBottom |
            LayerShellQt::Window::AnchorLeft |
            LayerShellQt::Window::AnchorRight));
        lsh->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        lsh->setExclusiveZone(-1);

        // Set empty input region for click-through
        auto *native = QGuiApplication::platformNativeInterface();
        if (!native) return;

        auto *compositor = static_cast<wl_compositor*>(
            native->nativeResourceForIntegration("compositor"));
        auto *surface = static_cast<wl_surface*>(
            native->nativeResourceForWindow("surface", window));

        if (compositor && surface) {
            wl_region *region = wl_compositor_create_region(compositor);
            // Empty region = click-through
            wl_surface_set_input_region(surface, region);
            wl_surface_commit(surface);
            wl_region_destroy(region);
        }
    }

    QPointer<QScreen> m_screen;
    int m_opacity;
};

// Owns the overlays and exposes them over D-Bus. The tray icon and popup
// live in the Plasma applet (plasmoid/), which talks to this interface.
class DimController : public QObject {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", DBUS_INTERFACE)

public:
    DimController(QObject *parent = nullptr)
        : QObject(parent), m_enabled(false), m_opacity(50) {

        // Monitors disappear on suspend and reappear on resume (or hotplug):
        // recreate overlays once the screen list settles
        m_rebuildTimer = new QTimer(this);
        m_rebuildTimer->setSingleShot(true);
        m_rebuildTimer->setInterval(500);
        connect(m_rebuildTimer, &QTimer::timeout, this, &DimController::rebuildOverlays);
        connect(qApp, &QGuiApplication::screenAdded, m_rebuildTimer, qOverload<>(&QTimer::start));
        connect(qApp, &QGuiApplication::screenRemoved, m_rebuildTimer, qOverload<>(&QTimer::start));
        rebuildOverlays();

        // Register D-Bus service
        auto bus = QDBusConnection::sessionBus();
        bus.registerObject(DBUS_PATH, this, QDBusConnection::ExportAllSlots);
        bus.registerService(DBUS_SERVICE);
    }

public slots:
    // D-Bus methods
    int GetOpacity() { return m_opacity; }
    bool GetEnabled() { return m_enabled; }

    void SetOpacity(int value) {
        m_opacity = qBound(0, value, 90);
        for (auto *overlay : m_overlays) {
            overlay->setDimOpacity(m_opacity);
        }
        if (m_opacity > 0 && !m_enabled) {
            SetEnabled(true);
        }
    }

    void AdjustOpacity(int delta) {
        SetOpacity(m_opacity + delta);
    }

    void SetEnabled(bool enabled) {
        m_enabled = enabled;
        for (auto *overlay : m_overlays) {
            if (enabled) {
                overlay->show();
            } else {
                overlay->hide();
            }
        }
    }

    void Toggle() {
        SetEnabled(!m_enabled);
    }

private slots:
    void rebuildOverlays() {
        qDeleteAll(m_overlays);
        m_overlays.clear();
        for (QScreen *screen : QGuiApplication::screens()) {
            // Qt's placeholder screen (no outputs connected) has no name
            if (screen->name().isEmpty()) continue;
            auto *overlay = new DimOverlay(screen);
            overlay->setDimOpacity(m_opacity);
            if (m_enabled) overlay->show();
            m_overlays.append(overlay);
        }
    }

private:
    QList<DimOverlay*> m_overlays;
    QTimer *m_rebuildTimer;
    bool m_enabled;
    int m_opacity;
};

// CLI client functions
int sendCommand(const QString &method, const QVariant &arg = QVariant()) {
    QDBusInterface iface(DBUS_SERVICE, DBUS_PATH, DBUS_INTERFACE, QDBusConnection::sessionBus());
    if (!iface.isValid()) {
        fprintf(stderr, "Error: kdedimmer service not running\n");
        return 1;
    }

    QDBusReply<void> reply;
    if (arg.isValid()) {
        reply = iface.call(method, arg);
    } else {
        reply = iface.call(method);
    }

    if (!reply.isValid()) {
        fprintf(stderr, "Error: %s\n", qPrintable(reply.error().message()));
        return 1;
    }
    return 0;
}

int getOpacity() {
    QDBusInterface iface(DBUS_SERVICE, DBUS_PATH, DBUS_INTERFACE, QDBusConnection::sessionBus());
    if (!iface.isValid()) {
        fprintf(stderr, "Error: kdedimmer service not running\n");
        return -1;
    }
    QDBusReply<int> reply = iface.call("GetOpacity");
    if (!reply.isValid()) {
        fprintf(stderr, "Error: %s\n", qPrintable(reply.error().message()));
        return -1;
    }
    return reply.value();
}

void printUsage() {
    printf("Usage: kdedimmer [command]\n\n");
    printf("Commands:\n");
    printf("  (none)      Start the dimmer daemon\n");
    printf("  set <0-90>  Set opacity to value\n");
    printf("  +<N>        Increase opacity by N%%\n");
    printf("  -<N>        Decrease opacity by N%%\n");
    printf("  toggle      Toggle dimmer on/off\n");
    printf("  on          Enable dimmer\n");
    printf("  off         Disable dimmer\n");
    printf("  get         Print current opacity\n");
    printf("  status      Print current status\n");
}

int main(int argc, char *argv[]) {
    // Handle CLI commands (no GUI needed)
    if (argc > 1) {
        QCoreApplication app(argc, argv);
        QString cmd = argv[1];

        if (cmd == "help" || cmd == "--help" || cmd == "-h") {
            printUsage();
            return 0;
        } else if (cmd == "get") {
            int val = getOpacity();
            if (val >= 0) printf("%d\n", val);
            return val >= 0 ? 0 : 1;
        } else if (cmd == "status") {
            QDBusInterface iface(DBUS_SERVICE, DBUS_PATH, DBUS_INTERFACE, QDBusConnection::sessionBus());
            if (!iface.isValid()) {
                printf("stopped\n");
                return 1;
            }
            QDBusReply<int> opacity = iface.call("GetOpacity");
            QDBusReply<bool> enabled = iface.call("GetEnabled");
            printf("running, %s, opacity=%d%%\n",
                   enabled.value() ? "enabled" : "disabled",
                   opacity.value());
            return 0;
        } else if (cmd == "toggle") {
            return sendCommand("Toggle");
        } else if (cmd == "on") {
            return sendCommand("SetEnabled", true);
        } else if (cmd == "off") {
            return sendCommand("SetEnabled", false);
        } else if (cmd == "set" && argc > 2) {
            return sendCommand("SetOpacity", QString(argv[2]).toInt());
        } else if (cmd.startsWith('+') || cmd.startsWith('-')) {
            int delta = cmd.toInt();
            return sendCommand("AdjustOpacity", delta);
        } else {
            fprintf(stderr, "Unknown command: %s\n", argv[1]);
            printUsage();
            return 1;
        }
    }

    // Daemon mode
    LayerShellQt::Shell::useLayerShell();

    QApplication app(argc, argv);
    app.setQuitOnLastWindowClosed(false);
    app.setApplicationName("kdedimmer");

    // Check if already running
    QDBusInterface iface(DBUS_SERVICE, DBUS_PATH, DBUS_INTERFACE, QDBusConnection::sessionBus());
    if (iface.isValid()) {
        fprintf(stderr, "kdedimmer is already running\n");
        return 1;
    }

    DimController controller;

    return app.exec();
}

#include "main.moc"
