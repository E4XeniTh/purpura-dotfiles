#include "purpuratheme.h"

#include <QApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QIcon>
#include <QLibraryInfo>
#include <QVersionNumber>
#include <qpa/qplatformthemefactory_p.h>
#include <qpa/qplatformthemeplugin.h>

namespace
{
const QString busName = QStringLiteral("org.freedesktop.impl.portal.desktop.purpura");
const QString objectPath = QStringLiteral("/org/freedesktop/portal/desktop");
const QString interfaceName = QStringLiteral("org.freedesktop.impl.portal.Settings");
const QString settingNamespace = QStringLiteral("org.freedesktop.appearance");
const QString settingKey = QStringLiteral("accent-color");
}

PurpuraTheme::PurpuraTheme(QPlatformTheme *base)
    : m_base(base)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) return;

    // The color now, before the first window's drawn: quick when
    // purpura-themed is up, and D-Bus starts it when it isn't. Without it,
    // the other theme's palette is used as it is.
    QDBusMessage read = QDBusMessage::createMethodCall(busName, objectPath, interfaceName, QStringLiteral("Read"));
    read << settingNamespace << settingKey;
    const QDBusMessage reply = bus.call(read, QDBus::Block, 300);
    if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
        const QVariant value = reply.arguments().constFirst().value<QDBusVariant>().variant();
        if (takeColor(value)) rebuildPalette();
    }

    bus.connect(busName, objectPath, interfaceName, QStringLiteral("SettingChanged"), this,
                SLOT(onSettingChanged(QString, QString, QDBusVariant)));
}

PurpuraTheme::~PurpuraTheme() = default;

// (ddd), each 0-1 - true when it's a color, and not the one there already.
bool PurpuraTheme::takeColor(const QVariant &value)
{
    if (!value.canConvert<QDBusArgument>()) return false;
    const QDBusArgument argument = value.value<QDBusArgument>();
    double r = 0, g = 0, b = 0;
    argument.beginStructure();
    argument >> r >> g >> b;
    argument.endStructure();
    const PurpuraRgb color = purpura_to_int(purpura_rgbf(r, g, b));
    if (m_haveColor && purpura_rgb_equal(color, m_color)) return false;
    m_color = color;
    m_haveColor = true;
    return true;
}

void PurpuraTheme::onSettingChanged(const QString &ns, const QString &key, const QDBusVariant &value)
{
    if (ns != settingNamespace || key != settingKey) return;
    if (!takeColor(value.variant())) return;
    rebuildPalette();
    applyPalette();
}

// The other theme's palette, every color in it moved from its highlight to
// the color - or none, when there's nothing to move (no color yet, it's in
// the color already, or its highlight is a grey whose shades can't be told
// from the neutral greys).
void PurpuraTheme::rebuildPalette()
{
    const QPalette *base = m_base ? m_base->palette(SystemPalette) : nullptr;
    m_palette.reset();
    if (!base || !m_haveColor) return;

    const QColor highlight = base->color(QPalette::Active, QPalette::Highlight);
    const PurpuraRgb source = purpura_rgb(highlight.red(), highlight.green(), highlight.blue());
    if (!purpura_can_recolor_from(source) || purpura_rgb_equal(source, m_color)) return;

    auto recolored = std::make_unique<QPalette>(*base);
    for (int g = 0; g < QPalette::NColorGroups; ++g) {
        for (int r = 0; r < QPalette::NColorRoles; ++r) {
            const auto group = QPalette::ColorGroup(g);
            const auto role = QPalette::ColorRole(r);
            if (role == QPalette::NoRole) continue;
            QBrush brush = base->brush(group, role);
            const QColor c = brush.color();
            const PurpuraRgb moved = purpura_recolor(purpura_rgb(c.red(), c.green(), c.blue()), source, m_color);
            brush.setColor(QColor(moved.r, moved.g, moved.b, c.alpha()));
            recolored->setBrush(group, role, brush);
        }
    }
    m_palette = std::move(recolored);
}

// Hands the app the palette, as qt6ct and KDE's own platform theme do when
// theirs changes - unless the app has set one of its own.
void PurpuraTheme::applyPalette()
{
    if (!qApp) return;
    if (!m_applied && QCoreApplication::testAttribute(Qt::AA_SetPalette)) return;

    const QPalette *base = m_base ? m_base->palette(SystemPalette) : nullptr;
    const QPalette *palette = m_palette ? m_palette.get() : base;
    if (!palette) return;

    m_applied = true;
    if (qobject_cast<QApplication *>(QCoreApplication::instance()))
        QApplication::setPalette(*palette);
    else
        QGuiApplication::setPalette(*palette);
}

const QPalette *PurpuraTheme::palette(Palette type) const
{
    if (type == SystemPalette && m_palette) return m_palette.get();
    return m_base ? m_base->palette(type) : QPlatformTheme::palette(type);
}

// ---------------- the rest: the other theme's ----------------

QPlatformMenuItem *PurpuraTheme::createPlatformMenuItem() const
{
    return m_base ? m_base->createPlatformMenuItem() : QPlatformTheme::createPlatformMenuItem();
}

QPlatformMenu *PurpuraTheme::createPlatformMenu() const
{
    return m_base ? m_base->createPlatformMenu() : QPlatformTheme::createPlatformMenu();
}

QPlatformMenuBar *PurpuraTheme::createPlatformMenuBar() const
{
    return m_base ? m_base->createPlatformMenuBar() : QPlatformTheme::createPlatformMenuBar();
}

void PurpuraTheme::showPlatformMenuBar()
{
    if (m_base) m_base->showPlatformMenuBar();
}

bool PurpuraTheme::usePlatformNativeDialog(DialogType type) const
{
    return m_base ? m_base->usePlatformNativeDialog(type) : QPlatformTheme::usePlatformNativeDialog(type);
}

QPlatformDialogHelper *PurpuraTheme::createPlatformDialogHelper(DialogType type) const
{
    return m_base ? m_base->createPlatformDialogHelper(type) : QPlatformTheme::createPlatformDialogHelper(type);
}

#if QT_CONFIG(systemtrayicon)
QPlatformSystemTrayIcon *PurpuraTheme::createPlatformSystemTrayIcon() const
{
    return m_base ? m_base->createPlatformSystemTrayIcon() : QPlatformTheme::createPlatformSystemTrayIcon();
}
#endif

#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
Qt::ColorScheme PurpuraTheme::colorScheme() const
{
    return m_base ? m_base->colorScheme() : QPlatformTheme::colorScheme();
}
#endif

#if QT_VERSION >= QT_VERSION_CHECK(6, 8, 0)
void PurpuraTheme::requestColorScheme(Qt::ColorScheme scheme)
{
    if (m_base)
        m_base->requestColorScheme(scheme);
    else
        QPlatformTheme::requestColorScheme(scheme);
}
#endif

const QFont *PurpuraTheme::font(Font type) const
{
    return m_base ? m_base->font(type) : QPlatformTheme::font(type);
}

QVariant PurpuraTheme::themeHint(ThemeHint hint) const
{
    return m_base ? m_base->themeHint(hint) : QPlatformTheme::themeHint(hint);
}

QPixmap PurpuraTheme::standardPixmap(StandardPixmap sp, const QSizeF &size) const
{
    return m_base ? m_base->standardPixmap(sp, size) : QPlatformTheme::standardPixmap(sp, size);
}

QIcon PurpuraTheme::fileIcon(const QFileInfo &fileInfo, QPlatformTheme::IconOptions iconOptions) const
{
    return m_base ? m_base->fileIcon(fileInfo, iconOptions) : QPlatformTheme::fileIcon(fileInfo, iconOptions);
}

QIconEngine *PurpuraTheme::createIconEngine(const QString &iconName) const
{
    return m_base ? m_base->createIconEngine(iconName) : QPlatformTheme::createIconEngine(iconName);
}

QList<QKeySequence> PurpuraTheme::keyBindings(QKeySequence::StandardKey key) const
{
    return m_base ? m_base->keyBindings(key) : QPlatformTheme::keyBindings(key);
}

QString PurpuraTheme::standardButtonText(int button) const
{
    return m_base ? m_base->standardButtonText(button) : QPlatformTheme::standardButtonText(button);
}

// ---------------- the plugin ----------------

class PurpuraThemePlugin : public QPlatformThemePlugin
{
    Q_OBJECT
    Q_PLUGIN_METADATA(IID "org.qt-project.Qt.QPA.QPlatformThemeFactoryInterface.5.1" FILE "purpura.json")

public:
    QPlatformTheme *create(const QString &key, const QStringList &params) override
    {
        Q_UNUSED(params);
        if (key.compare(QLatin1String("purpura"), Qt::CaseInsensitive) != 0) return nullptr;

        // Built against Qt's private API, which changes between versions: after
        // a Qt update, rebuild with make -C ~/.config/quickshell/helpers theme
        // (or ./purpura.sh --update).
        const QVersionNumber running = QLibraryInfo::version();
        if (running.majorVersion() != QT_VERSION_MAJOR || running.minorVersion() != QT_VERSION_MINOR) {
            qWarning("purpura: built for Qt %s but running on %s - rebuild it: make -C ~/.config/quickshell/helpers theme",
                     QT_VERSION_STR, qPrintable(running.toString()));
            return nullptr;
        }

        const QString baseKey = qEnvironmentVariable("PURPURA_QPA_BASE", QStringLiteral("qt6ct"));
        QPlatformTheme *base = baseKey.compare(QLatin1String("purpura"), Qt::CaseInsensitive) == 0
            ? nullptr
            : QPlatformThemeFactory::create(baseKey);
        if (!base) qWarning("purpura: couldn't load the %s platform theme to build on", qPrintable(baseKey));
        return new PurpuraTheme(base);
    }
};

#include "purpuratheme.moc"
