#pragma once

#include <QDBusVariant>
#include <QObject>
#include <QPalette>
#include <QString>
#include <array>
#include <memory>
#include <qpa/qplatformtheme.h>

#include "purpura-recolor.h"

// QT_QPA_PLATFORMTHEME=purpura: another platform theme (qt6ct, or
// $PURPURA_QPA_BASE) with its palettes following the shell's highlight color
// live. Everything but the palettes is the other theme's own.
//
// The color comes from purpura-themed (helpers/theme/purpura-themed.c),
// about 30 times a second while it fades. Each one recolors the other
// theme's palettes from its highlight to the color (purpura_recolor - the
// same move purpura.sh makes when it installs a color), and the app takes
// them up the way it does when the system's palette changes.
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

private:
    bool takeColor(const QVariant &value);
    void rebuildPalettes();
    void applyPalettes();

    std::unique_ptr<QPlatformTheme> m_base;
    // The other theme's palettes, recolored, by QPlatformTheme::Palette. An
    // empty one is the other theme's own; types it answers with one palette
    // (qt6ct answers all of them with one) share one here too.
    std::array<std::shared_ptr<const QPalette>, NPalettes> m_palettes;
    PurpuraRgb m_color = { 0, 0, 0 };
    bool m_haveColor = false;
};
