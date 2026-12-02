#pragma once

#include <QByteArray>
#include <QDBusVariant>
#include <QDateTime>
#include <QObject>
#include <QPalette>
#include <QString>
#include <array>
#include <memory>
#include <qpa/qplatformtheme.h>

#include "purpura-recolor.h"

class QTimer;

// QT_QPA_PLATFORMTHEME=purpura: another platform theme (qt6ct, or
// $PURPURA_QPA_BASE) with its palettes following the shell's highlight color
// live. Everything but the palettes is the other theme's own.
//
// The color comes from purpura-themed (helpers/theme/purpura-themed.c),
// about 30 times a second while it fades. Each one recolors the other
// theme's palettes from its highlight to the color (purpura_recolor - the
// same move purpura.sh makes when it installs a color), and the app takes
// them up the way it does when the system's palette changes.
//
// Breeze draws focus and hover (outlines, the scrollbar of the view that has
// focus) in KDE's color scheme's colors instead, which it reads once and
// keeps - so that's recolored the same way, a copy at a time: see
// updateKdeColors().
class PurpuraTheme : public QObject, public QPlatformTheme
{
    Q_OBJECT

public:
    explicit PurpuraTheme(QPlatformTheme *base);
    ~PurpuraTheme() override;

    const QPalette *palette(Palette type = SystemPalette) const override;

    // The rest is the other theme's.
    QPlatformMenuItem *createPlatformMenuItem() const override;
    QPlatformMenu *createPlatformMenu() const override;
    QPlatformMenuBar *createPlatformMenuBar() const override;
    void showPlatformMenuBar() override;
    bool usePlatformNativeDialog(DialogType type) const override;
    QPlatformDialogHelper *createPlatformDialogHelper(DialogType type) const override;
#ifndef QT_NO_SYSTEMTRAYICON
    QPlatformSystemTrayIcon *createPlatformSystemTrayIcon() const override;
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    Qt::ColorScheme colorScheme() const override;
#endif
    const QFont *font(Font type = SystemFont) const override;
    QVariant themeHint(ThemeHint hint) const override;
    QPixmap standardPixmap(StandardPixmap sp, const QSizeF &size) const override;
    QIcon fileIcon(const QFileInfo &fileInfo, QPlatformTheme::IconOptions iconOptions = {}) const override;
    QIconEngine *createIconEngine(const QString &iconName) const override;
#if QT_CONFIG(shortcut)
    QList<QKeySequence> keyBindings(QKeySequence::StandardKey key) const override;
#endif
    QString standardButtonText(int button) const override;
#if QT_CONFIG(shortcut)
    QKeySequence standardButtonShortcut(int button) const override;
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 8, 0)
    void requestColorScheme(Qt::ColorScheme scheme) override;
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 10, 0)
    Qt::ContrastPreference contrastPreference() const override;
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 12, 0)
    Qt::MotionPreference motionPreference() const override;
#endif

private Q_SLOTS:
    void onSettingChanged(const QString &ns, const QString &key, const QDBusVariant &value);
    void onKdeSettingsChanged();

private:
    bool takeColor(const QVariant &value);
    void rebuildPalettes();
    void applyPalettes();
    void scheduleKdeColors();
    void updateKdeColors();

    std::unique_ptr<QPlatformTheme> m_base;
    // The other theme's palettes, recolored, by QPlatformTheme::Palette. An
    // empty one is the other theme's own; types it answers with one palette
    // (qt6ct answers all of them with one) share one here too.
    std::array<std::shared_ptr<const QPalette>, NPalettes> m_palettes;
    PurpuraRgb m_color = { 0, 0, 0 };
    bool m_haveColor = false;

    // KDE's color scheme: the one KColorScheme was reading (qt6ct-kde's, or
    // kdeglobals), as last read, and the recolored copy it reads instead.
    struct KdeScheme {
        QString path;
        QDateTime modified;
        qint64 size = -1;
        QByteArray text;
        PurpuraRgb color = { 0, 0, 0 }; // its highlight
        QString copy;
        PurpuraRgb copyFrom = { 0, 0, 0 };
        PurpuraRgb copyTo = { 0, 0, 0 };
        int serial = 0;
    } m_kde;
    QTimer *m_kdeTimer = nullptr;
};
