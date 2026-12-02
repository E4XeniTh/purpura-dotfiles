#pragma once

#include <QObject>
#include <QPalette>
#include <QString>
#include <memory>
#include <qpa/qplatformtheme.h>

#include "purpura-recolor.h"

class QDBusVariant;

// QT_QPA_PLATFORMTHEME=purpura: another platform theme (qt6ct, or
// $PURPURA_QPA_BASE) with its palette following the shell's highlight color
// live. Everything but the palette is the other theme's own.
//
// The color comes from purpura-themed (helpers/theme/purpura-themed.c),
// about 30 times a second while it fades. Each one recolors the other
// theme's palette from its highlight to the color (purpura_recolor - the
// same move purpura.sh makes when it installs a color) and hands it to the
// app, which repaints in it.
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
#if QT_CONFIG(systemtrayicon)
    QPlatformSystemTrayIcon *createPlatformSystemTrayIcon() const override;
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    Qt::ColorScheme colorScheme() const override;
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 8, 0)
    void requestColorScheme(Qt::ColorScheme scheme) override;
#endif
    const QFont *font(Font type = SystemFont) const override;
    QVariant themeHint(ThemeHint hint) const override;
    QPixmap standardPixmap(StandardPixmap sp, const QSizeF &size) const override;
    QIcon fileIcon(const QFileInfo &fileInfo, QPlatformTheme::IconOptions iconOptions = {}) const override;
    QIconEngine *createIconEngine(const QString &iconName) const override;
    QList<QKeySequence> keyBindings(QKeySequence::StandardKey key) const override;
    QString standardButtonText(int button) const override;

private Q_SLOTS:
    void onSettingChanged(const QString &ns, const QString &key, const QDBusVariant &value);

private:
    bool takeColor(const QVariant &value);
    void rebuildPalette();
    void applyPalette();

    std::unique_ptr<QPlatformTheme> m_base;
    std::unique_ptr<QPalette> m_palette;
    PurpuraRgb m_color = { 0, 0, 0 };
    bool m_haveColor = false;
    // Whether this has handed the app a palette yet - after that it's the
    // app's palette to keep following.
    bool m_applied = false;
};
