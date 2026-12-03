#include "purpuratheme.h"

#include <QApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusVariant>
#include <QDir>
#include <QDockWidget>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QIcon>
#include <QLibraryInfo>
#include <QList>
#include <QProxyStyle>
#include <QStandardPaths>
#include <QStyle>
#include <QTimer>
#include <QVersionNumber>
#include <QWidget>
#include <cstdlib>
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

// ---------------- KDE color schemes ----------------
// (kdeglobals and *.colors: INI files, colors as "r,g,b" or "r,g,b,a".)

// "r,g,b" or "r,g,b,a", each 0-255.
bool parseKdeColor(const QByteArray &value, int channels[4], int *count)
{
    const QList<QByteArray> parts = value.trimmed().split(',');
    if (parts.size() != 3 && parts.size() != 4) return false;
    for (int i = 0; i < parts.size(); ++i) {
        bool ok = false;
        channels[i] = parts[i].trimmed().toInt(&ok);
        if (!ok || channels[i] < 0 || channels[i] > 255) return false;
    }
    *count = int(parts.size());
    return true;
}

// The highlight a scheme's written in: its selection background, which is
// what the palette's highlight is made from.
bool kdeSchemeHighlight(const QByteArray &text, PurpuraRgb *out)
{
    bool selection = false;
    const QList<QByteArray> lines = text.split('\n');
    for (const QByteArray &raw : lines) {
        const QByteArray line = raw.trimmed();
        if (line.startsWith('[')) {
            selection = line == "[Colors:Selection]";
            continue;
        }
        const qsizetype eq = line.indexOf('=');
        if (!selection || eq < 0 || line.left(eq).trimmed() != "BackgroundNormal") continue;
        int c[4];
        int count = 0;
        if (!parseKdeColor(line.mid(eq + 1), c, &count)) return false;
        *out = purpura_rgb(c[0], c[1], c[2]);
        return true;
    }
    return false;
}

// The scheme with every color in it moved from one highlight to another -
// the same move as the palette's - and everything else as it was.
QByteArray recoloredKdeScheme(const QByteArray &text, PurpuraRgb from, PurpuraRgb to)
{
    if (purpura_rgb_equal(from, to)) return text;
    QByteArray out;
    out.reserve(text.size() + 64);
    bool colors = false;
    const QList<QByteArray> lines = text.split('\n');
    for (qsizetype i = 0; i < lines.size(); ++i) {
        QByteArray line = lines[i];
        const QByteArray trimmed = line.trimmed();
        const qsizetype eq = line.indexOf('=');
        int c[4];
        int count = 0;
        if (trimmed.startsWith('[')) {
            colors = trimmed.startsWith("[Colors:") || trimmed.startsWith("[ColorEffects:")
                || trimmed == "[WM]" || trimmed == "[General]";
        } else if (colors && eq > 0 && parseKdeColor(line.mid(eq + 1), c, &count)) {
            const PurpuraRgb moved = purpura_recolor(purpura_rgb(c[0], c[1], c[2]), from, to);
            line = line.left(eq + 1) + QByteArray::number(moved.r) + ',' + QByteArray::number(moved.g) + ','
                + QByteArray::number(moved.b);
            if (count == 4) line += ',' + QByteArray::number(c[3]);
        }
        out += line;
        if (i + 1 < lines.size()) out += '\n';
    }
    return out;
}

// Two colors a rounding apart.
bool nearlyEqual(PurpuraRgb a, PurpuraRgb b)
{
    return std::abs(a.r - b.r) <= 6 && std::abs(a.g - b.g) <= 6 && std::abs(a.b - b.b) <= 6;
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

    // KDE's "the color scheme's changed" - purpura.sh sends it once it's
    // rewritten them in a new color (and the app's style is up by then).
    bus.connect(QString(), QStringLiteral("/KGlobalSettings"), QStringLiteral("org.kde.KGlobalSettings"),
                QStringLiteral("notifyChange"), this, SLOT(onKdeSettingsChanged()));
    if (m_haveColor) QMetaObject::invokeMethod(this, &PurpuraTheme::scheduleKdeColors, Qt::QueuedConnection);
}

PurpuraTheme::~PurpuraTheme()
{
    if (!m_kde.copy.isEmpty()) QFile::remove(m_kde.copy);
}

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
    scheduleKdeColors();
}

void PurpuraTheme::onKdeSettingsChanged()
{
    scheduleKdeColors();
}

// At most every 50 ms (Breeze reloading its settings is more than a palette
// change), and always for the last color.
void PurpuraTheme::scheduleKdeColors()
{
    if (!m_kdeTimer) {
        m_kdeTimer = new QTimer(this);
        m_kdeTimer->setSingleShot(true);
        m_kdeTimer->setInterval(50);
        connect(m_kdeTimer, &QTimer::timeout, this, &PurpuraTheme::updateKdeColors);
    }
    if (!m_kdeTimer->isActive()) m_kdeTimer->start();
}

// Breeze takes its focus and hover colors from KColorScheme, which reads the
// scheme the app's KDE_COLOR_SCHEME_PATH names (qt6ct-kde sets that to its
// own), or kdeglobals - once: nothing tells it to read it again outside
// Plasma. So the app's pointed at a copy of that scheme moved to the color,
// a new one for each color (KColorScheme reads a file again only under
// another name), and Breeze reloads its settings. Each copy's taken from the
// scheme as it is right then, so once purpura.sh has rewritten it in the
// color, the copy's that exactly.
void PurpuraTheme::updateKdeColors()
{
    auto *app = qobject_cast<QApplication *>(QCoreApplication::instance());
    if (!app || !m_haveColor || QGuiApplicationPrivate::platformTheme() != this) return;

    // Breeze, from behind qt6ct's proxy style.
    QStyle *style = QApplication::style();
    while (auto *proxy = qobject_cast<QProxyStyle *>(style)) {
        QStyle *inner = proxy->baseStyle();
        if (!inner || inner == style) break;
        style = inner;
    }
    if (!style || style->metaObject()->indexOfMethod("configurationChanged()") < 0) return;

    const QString inUse = app->property("KDE_COLOR_SCHEME_PATH").toString();
    QString path = m_kde.path;
    if (!inUse.isEmpty() && inUse != m_kde.copy)
        path = inUse;
    else if (path.isEmpty())
        path = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/kdeglobals");

    const QFileInfo info(path);
    if (path != m_kde.path || info.lastModified() != m_kde.modified || info.size() != m_kde.size) {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly)) return;
        const QByteArray text = file.readAll();
        PurpuraRgb color;
        if (!kdeSchemeHighlight(text, &color)) return;
        // A scheme not seen before has to be the one the palette's from (or
        // be in the color already): one an app picked for itself, in another
        // color altogether, is left to it.
        if (path != m_kde.path) {
            const QPalette *system = m_base ? m_base->palette(SystemPalette) : nullptr;
            const QColor highlight = system ? system->color(QPalette::Active, QPalette::Highlight) : QColor();
            const PurpuraRgb source = purpura_rgb(highlight.red(), highlight.green(), highlight.blue());
            if (!nearlyEqual(color, source) && !nearlyEqual(color, m_color)) return;
        }
        m_kde.path = path;
        m_kde.modified = info.lastModified();
        m_kde.size = info.size();
        m_kde.text = text;
        m_kde.color = color;
    }

    if (m_kde.copy.isEmpty()) {
        // Nothing to do while it's in the color.
        if (purpura_rgb_equal(m_kde.color, m_color)) return;
    } else if (inUse == m_kde.copy && purpura_rgb_equal(m_kde.copyFrom, m_kde.color) && purpura_rgb_equal(m_kde.copyTo, m_color)) {
        return;
    }

    QString dir = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (dir.isEmpty()) dir = QDir::tempPath();
    dir += QStringLiteral("/purpura");
    if (!QDir().mkpath(dir)) return;
    const QString copy = QStringLiteral("%1/kcolorscheme-%2-%3.colors")
                             .arg(dir)
                             .arg(QCoreApplication::applicationPid())
                             .arg(++m_kde.serial);
    const QByteArray text = recoloredKdeScheme(m_kde.text, m_kde.color, m_color);
    QFile out(copy);
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) return;
    if (out.write(text) != text.size()) {
        out.remove();
        return;
    }
    out.close();

    const QString previous = m_kde.copy;
    m_kde.copy = copy;
    m_kde.copyFrom = m_kde.color;
    m_kde.copyTo = m_color;
    app->setProperty("KDE_COLOR_SCHEME_PATH", copy);
    QMetaObject::invokeMethod(style, "configurationChanged", Qt::DirectConnection);

    // What Breeze made from the scheme before, and keeps. Its toolbars and
    // menu bar have a palette of their own - the app's, with the scheme's
    // header colors, which their text and icons and the line under them are
    // drawn in - made again when the app's palette changes, and only then:
    // so in an app the color reached after its palette's last change (one
    // opened mid-fade), they'd stay in the one before. And dock widgets'
    // title buttons keep the icons it drew for them (it draws them again now,
    // its cache cleared), asking again only when the style changes.
    QEvent paletteChange(QEvent::ApplicationPaletteChange);
    QCoreApplication::sendEvent(app, &paletteChange);
    const QWidgetList widgets = QApplication::allWidgets();
    for (QWidget *widget : widgets) {
        if (qobject_cast<QDockWidget *>(widget)) {
            QEvent styleChange(QEvent::StyleChange);
            QCoreApplication::sendEvent(widget, &styleChange);
        }
    }
    if (!previous.isEmpty()) QFile::remove(previous);

    const QWidgetList windows = QApplication::topLevelWidgets();
    for (QWidget *window : windows) {
        if (window->isVisible()) window->update();
    }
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
