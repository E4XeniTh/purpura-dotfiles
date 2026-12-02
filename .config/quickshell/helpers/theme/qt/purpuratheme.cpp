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
#include <QWidget>
#include <algorithm>
#include <utility>
#include <vector>
#include <private/qguiapplication_p.h>
#include <qpa/qplatformthemefactory_p.h>
#include <qpa/qplatformthemeplugin.h>
#if QT_CONFIG(tooltip)
#include <QToolTip>
#endif

namespace
{
const QString busName = QStringLiteral("org.freedesktop.impl.portal.desktop.purpura");
const QString objectPath = QStringLiteral("/org/freedesktop/portal/desktop");
const QString interfaceName = QStringLiteral("org.freedesktop.impl.portal.Settings");
const QString settingNamespace = QStringLiteral("org.freedesktop.appearance");
const QString settingKey = QStringLiteral("accent-color");

// A palette with every color in it moved from one highlight to another,
// alpha kept. Which roles it sets is the original's, so the app's style
// still fills in the ones that one leaves to it.
std::shared_ptr<const QPalette> recolored(const QPalette &base, PurpuraRgb from, PurpuraRgb to)
{
    auto palette = std::make_shared<QPalette>(base);
    for (int g = 0; g < QPalette::NColorGroups; ++g) {
        for (int r = 0; r < QPalette::NColorRoles; ++r) {
            const auto group = QPalette::ColorGroup(g);
            const auto role = QPalette::ColorRole(r);
            if (role == QPalette::NoRole) continue;
            QBrush brush = base.brush(group, role);
            const QColor c = brush.color();
            const PurpuraRgb moved = purpura_recolor(purpura_rgb(c.red(), c.green(), c.blue()), from, to);
            brush.setColor(QColor(moved.r, moved.g, moved.b, c.alpha()));
            palette->setBrush(group, role, brush);
        }
    }
    palette->setResolveMask(base.resolveMask());
    return palette;
}
}

PurpuraTheme::PurpuraTheme(QPlatformTheme *base)
    : m_base(base)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) return;

    // The color now, before the first window's drawn: quick when
    // purpura-themed is up, and D-Bus starts it when it isn't. Without it,
    // the other theme's palettes are used as they are.
    QDBusMessage read = QDBusMessage::createMethodCall(busName, objectPath, interfaceName, QStringLiteral("Read"));
    read << settingNamespace << settingKey;
    const QDBusMessage reply = bus.call(read, QDBus::Block, 300);
    if (reply.type() == QDBusMessage::ReplyMessage && !reply.arguments().isEmpty()) {
        const QVariant value = reply.arguments().constFirst().value<QDBusVariant>().variant();
        if (takeColor(value)) rebuildPalettes();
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
    if (argument.currentSignature() != QLatin1String("(ddd)")) return false;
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
    rebuildPalettes();
    applyPalettes();
}

// The other theme's palettes, every color in them moved from its highlight
// to the color - or none, when there's nothing to move (no color yet, it's
// in the color already, or its highlight is a grey whose shades can't be
// told from the neutral greys).
void PurpuraTheme::rebuildPalettes()
{
    m_palettes.fill(nullptr);
    const QPalette *system = m_base ? m_base->palette(SystemPalette) : nullptr;
    if (!system || !m_haveColor) return;

    const QColor highlight = system->color(QPalette::Active, QPalette::Highlight);
    const PurpuraRgb source = purpura_rgb(highlight.red(), highlight.green(), highlight.blue());
    if (!purpura_can_recolor_from(source) || purpura_rgb_equal(source, m_color)) return;

    // Qt asks for one per kind of widget (buttons, item views, menus...) as
    // well as the system one, and they're all moved from the system's
    // highlight, which is the color installed.
    std::vector<std::pair<const QPalette *, std::shared_ptr<const QPalette>>> done;
    for (int type = 0; type < NPalettes; ++type) {
        const QPalette *base = m_base->palette(Palette(type));
        if (!base) continue;
        auto it = std::find_if(done.begin(), done.end(), [base](const auto &d) { return d.first == base; });
        if (it == done.end()) {
            done.emplace_back(base, recolored(*base, source, m_color));
            it = done.end() - 1;
        }
        m_palettes[type] = it->second;
    }
}

// Has the app take them up as it does when the system's palette changes
// (KDE's own platform theme announces a new color scheme the same way): it
// resolves its palette against the theme's again, so one the app sets
// itself still wins, and widgets repaint. Without the rest of a theme
// change - icons and fonts reloaded - which 30 times a second would make
// the fade stutter.
void PurpuraTheme::applyPalettes()
{
    if (!qGuiApp || QGuiApplicationPrivate::platformTheme() != this) return;
    const auto *app = qobject_cast<QApplication *>(QCoreApplication::instance());

    // qt6ct, when its folder changes (an install rewriting it), hands the app
    // and every widget its palette outright - after which they keep that one
    // instead of the theme's. Where that's what they have, they go back to
    // the theme's.
    const QPalette *base = m_base ? m_base->palette(SystemPalette) : nullptr;
    if (base && QCoreApplication::testAttribute(Qt::AA_SetPalette) && QGuiApplication::palette() == *base) {
        if (app) {
            const QWidgetList widgets = QApplication::allWidgets();
            for (QWidget *widget : widgets) {
                if (widget->testAttribute(Qt::WA_SetPalette) && widget->palette() == *base)
                    widget->setPalette(QPalette());
            }
            QApplication::setPalette(QPalette());
        } else {
            QGuiApplication::setPalette(QPalette());
        }
    }

    QGuiApplicationPrivate::updatePalette();
#if QT_CONFIG(tooltip)
    if (app) {
        if (const QPalette *tip = palette(ToolTipPalette)) QToolTip::setPalette(*tip);
    }
#endif
}

const QPalette *PurpuraTheme::palette(Palette type) const
{
    if (type >= 0 && type < NPalettes && m_palettes[type]) return m_palettes[type].get();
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

#ifndef QT_NO_SYSTEMTRAYICON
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

#if QT_CONFIG(shortcut)
QList<QKeySequence> PurpuraTheme::keyBindings(QKeySequence::StandardKey key) const
{
    return m_base ? m_base->keyBindings(key) : QPlatformTheme::keyBindings(key);
}
#endif

QString PurpuraTheme::standardButtonText(int button) const
{
    return m_base ? m_base->standardButtonText(button) : QPlatformTheme::standardButtonText(button);
}

#if QT_CONFIG(shortcut)
QKeySequence PurpuraTheme::standardButtonShortcut(int button) const
{
    return m_base ? m_base->standardButtonShortcut(button) : QPlatformTheme::standardButtonShortcut(button);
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

#if QT_VERSION >= QT_VERSION_CHECK(6, 10, 0)
Qt::ContrastPreference PurpuraTheme::contrastPreference() const
{
    return m_base ? m_base->contrastPreference() : QPlatformTheme::contrastPreference();
}
#endif

#if QT_VERSION >= QT_VERSION_CHECK(6, 12, 0)
Qt::MotionPreference PurpuraTheme::motionPreference() const
{
    return m_base ? m_base->motionPreference() : QPlatformTheme::motionPreference();
}
#endif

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
        // a Qt update, rebuild with make -C ~/.config/quickshell/helpers theme-qt
        // (or ./purpura.sh --update).
        const QVersionNumber running = QLibraryInfo::version();
        if (running.majorVersion() != QT_VERSION_MAJOR || running.minorVersion() != QT_VERSION_MINOR) {
            qWarning("purpura: built for Qt %s but running on %s - rebuild it: make -C ~/.config/quickshell/helpers theme-qt",
                     QT_VERSION_STR, qPrintable(running.toString()));
            return nullptr;
        }

        // The theme it builds on, from the plugin folders Qt is looking in for
        // this one (the same extra one too, so Qt keeps the plugins it has).
        const QString baseKey = qEnvironmentVariable("PURPURA_QPA_BASE", QStringLiteral("qt6ct"));
        QPlatformTheme *base = baseKey.section(QLatin1Char(':'), 0, 0).compare(QLatin1String("purpura"), Qt::CaseInsensitive) == 0
            ? nullptr
            : QPlatformThemeFactory::create(baseKey, qEnvironmentVariable("QT_QPA_PLATFORM_PLUGIN_PATH"));
        if (!base) qWarning("purpura: couldn't load the %s platform theme to build on", qPrintable(baseKey));
        return new PurpuraTheme(base);
    }
};

#include "purpuratheme.moc"
