import QtQuick
import "../../wallpaper"

// The avatar (Avatar.qml) as Settings > General > Style > Avatar has it: the
// image picked, following the accent the way "Follow accent" says (see
// Recolored.qml). The lock screen's, the dashboard's and that page's own
// preview.
Recolored {
    source: Avatar.imageUrl
    recolored: Avatar.mode !== "off"
    recolorMode: Avatar.mode
    accent: Theme.hexOf(Theme.primary)
    shader: Avatar.shader
    edgesShader: Avatar.edgesShader
}
