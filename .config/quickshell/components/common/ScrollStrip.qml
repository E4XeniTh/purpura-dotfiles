import QtQuick
import "../../Config.js" as Config

// A Flickable's scroll bar, there only while its content is taller than it:
// drag the handle, or press anywhere on the bar to bring the handle there and
// drag on from it. The wheel scrolls over it as over the content. Whoever
// uses it places it - beside the Flickable or over its right edge - and sizes
// its height; the handle runs down its right side.
Item {
    id: strip

    // The Flickable it scrolls.
    property Flickable flickable: null
    property real uiScale: 1

    // How far the content scrolls, and how far the handle travels for it.
    readonly property real range: strip.flickable ? Math.max(0, strip.flickable.contentHeight - strip.flickable.height) : 0
    readonly property real travel: Math.max(0, strip.height - handle.height)

    function scrollTo(handleY) {
        if (strip.range <= 0 || strip.travel <= 0) return
        strip.flickable.contentY = Math.max(0, Math.min(1, handleY / strip.travel)) * strip.range
    }

    width: Config.scaled(12, strip.uiScale)
    visible: strip.range > 0

    Rectangle {
        id: handle

        anchors.right: parent.right
        y: strip.range > 0 ? Math.max(0, Math.min(1, strip.flickable.contentY / strip.range)) * strip.travel : 0
        // Wider under the mouse, to say it can be taken hold of.
        width: (stripMouse.containsMouse || stripMouse.pressed)
            ? Config.scaled(6, strip.uiScale) : Config.scaled(4, strip.uiScale)
        height: Math.max(Config.scaled(24, strip.uiScale),
            strip.flickable ? strip.height * strip.flickable.height / Math.max(1, strip.flickable.contentHeight) : 0)
        color: stripMouse.pressed ? Config.fgcolorlight : Config.fgcolor
    }

    MouseArea {
        id: stripMouse

        // Where on the handle it was taken hold of.
        property real grab: 0

        anchors.fill: parent
        hoverEnabled: true
        onPressed: (mouse) => {
            if (!strip.flickable) return
            strip.flickable.cancelFlick()
            const onHandle = mouse.y >= handle.y && mouse.y <= handle.y + handle.height
            stripMouse.grab = onHandle ? mouse.y - handle.y : handle.height / 2
            if (!onHandle) strip.scrollTo(mouse.y - stripMouse.grab)
        }
        onPositionChanged: (mouse) => {
            if (stripMouse.pressed) strip.scrollTo(mouse.y - stripMouse.grab)
        }
        onWheel: (wheel) => {
            if (!strip.flickable) return
            strip.flickable.cancelFlick()
            strip.flickable.contentY = Math.max(0, Math.min(strip.range,
                strip.flickable.contentY - wheel.angleDelta.y / 120 * Config.scaled(60, strip.uiScale)))
        }
    }
}
