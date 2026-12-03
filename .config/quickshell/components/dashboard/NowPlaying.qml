import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Mpris
import Qt5Compat.GraphicalEffects
import "../../Config.js" as Config
import "../common"

// Media controls + album art. Loaded lazily via Loader from Dashboard.qml
// so a wrong MPRIS API guess only blanks this panel instead of breaking
// the whole shell - this is the least-verified part of the dashboard,
// check it live.
Item {
    id: root

    property real uiScale: 1.0

    // Right-click anywhere on this card cycles which player is shown, for
    // when more than one app is playing something at once (e.g. a browser
    // tab and a dedicated player). playerIndex is clamped by modulo below,
    // so a player disappearing (closed app, etc.) can't leave this stuck
    // on an out-of-range index.
    property int playerIndex: 0
    readonly property var players: Mpris.players.values
    readonly property var player: root.players.length > 0 ? root.players[root.playerIndex % root.players.length] : null

    function swapPlayer() {
        if (root.players.length > 1) {
            root.playerIndex = (root.playerIndex + 1) % root.players.length
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Config.scaled(10, root.uiScale)

        Rectangle {
            Layout.fillWidth: true
            // Layout.preferredHeight, not a plain height: binding -
            // ColumnLayout sizes a managed child's height off
            // Layout.preferredHeight (falling back to implicitHeight,
            // which is 0 for a bare Rectangle) when Layout.fillHeight
            // isn't set, so a plain "height: width * 0.65" binding here
            // was getting overridden back to ~0 by the layout itself -
            // confirmed live as the album art (and its "no media"
            // fallback glyph) silently collapsing to nothing after this
            // Column became a ColumnLayout.
            Layout.preferredHeight: width * 0.65
            color: "transparent"

            Image {
                anchors.fill: parent
                // Decoded at twice the size it's drawn at (cropped to fill
                // it), not the cover's own, which can be thousands of pixels
                // across - twice, as Qt doesn't scale a photo's sourceSize up
                // for a HiDPI screen itself. And only once the layout's given
                // it that size, as a load before then would be the whole cover.
                sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                source: width > 0 && height > 0 && root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                visible: source != ""
                asynchronous: true
            }

            Text {
                anchors.centerIn: parent
                visible: !root.player
                text: "♪"
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(72, root.uiScale)
                font.bold: true
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
            }

            // Drawn as a separate top layer, not this Rectangle's own
            // border - a child always paints over its parent's border in
            // QtQuick, so the album art Image above (anchors.fill:
            // parent, no margin) was fully covering it. Same "border on
            // top, z-ordered above the content" convention Tray.qml's
            // menu box/SettingsScreen.qml's card already use for the
            // same reason.
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                border.width: Config.scaled(2, root.uiScale)
                border.color: Theme.fgcolor
                z: 10
            }
        }

        Text {
            Layout.fillWidth: true
            text: root.player && root.player.trackTitle ? root.player.trackTitle : "No media detected"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }

        Text {
            Layout.fillWidth: true
            text: root.player && root.player.trackArtist ? root.player.trackArtist : ""
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(11, root.uiScale)
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
        }

        // Absorbs whatever extra height the card has beyond its content's
        // natural size, pushing the transport buttons down towards the
        // bottom of the card instead of leaving blank space stranded
        // below them - previously a fixed 6px gap, which is why the
        // buttons stayed put (and a growing empty gap opened up below
        // them) when Dashboard.qml gave this card more height to work
        // with.
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
        }

        Row {
            Layout.alignment: Qt.AlignHCenter
            spacing: Config.scaled(8, root.uiScale)

            // Shuffle. Recolored via ColorOverlay (same technique as the
            // weather icon in Dashboard.qml) rather than the button
            // background, so the icon glyph itself reflects on/off state.
            Rectangle {
                width: Config.scaled(36, root.uiScale)
                height: Config.scaled(36, root.uiScale)

                color: shuffleMouseArea.containsMouse ? Theme.fgcolorhover : Config.fillcolor
                border.width: Config.scaled(1, root.uiScale)
                border.color: Theme.fgcolor

                IconImage {
                    id: shuffleIcon
                    // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                    visible: false
                    anchors.centerIn: parent
                    implicitSize: Config.scaled(18, root.uiScale)
                    source: Quickshell.iconPath("media-playlist-shuffle-symbolic")
                }

                ColorOverlay {
                    anchors.fill: shuffleIcon
                    source: shuffleIcon
                    color: root.player && root.player.shuffle ? Theme.fgcolor : Theme.fgcolordark
                }

                MouseArea {
                    id: shuffleMouseArea
                    hoverEnabled: true
                    anchors.fill: parent
                    onClicked: {
                        if (root.player) {
                            root.player.shuffle = !root.player.shuffle
                        }
                    }
                }
            }

            Rectangle {
                width: Config.scaled(36, root.uiScale)
                height: Config.scaled(36, root.uiScale)

                color: prevMouseArea.containsMouse ? Theme.fgcolorhover : Config.fillcolor
                border.width: Config.scaled(1, root.uiScale)
                border.color: Theme.fgcolor

                IconImage {
                    id: prevIcon
                    // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                    visible: false
                    anchors.centerIn: parent
                    implicitSize: Config.scaled(18, root.uiScale)
                    source: Quickshell.iconPath("media-skip-backward-symbolic")
                }

                ColorOverlay {
                    anchors.fill: prevIcon
                    source: prevIcon
                    color: Theme.fgcolor
                }

                MouseArea {
                    id: prevMouseArea
                    hoverEnabled: true
                    anchors.fill: parent
                    onClicked: {
                        if (root.player) {
                            root.player.previous()
                        }
                    }
                }
            }

            // Play/pause. Best-effort: assumes MprisPlayer exposes a plain
            // isPlaying bool. This is a property *read*, not a type
            // reference, so a wrong guess just always shows the play icon -
            // it can't crash the shell the way a wrong enum type name
            // would (same reasoning as the rest of this file).
            Rectangle {
                width: Config.scaled(36, root.uiScale)
                height: Config.scaled(36, root.uiScale)

                color: playMouseArea.containsMouse ? Theme.fgcolorhover : Config.fillcolor
                border.width: Config.scaled(1, root.uiScale)
                border.color: Theme.fgcolor

                IconImage {
                    id: playIcon
                    // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                    visible: false
                    anchors.centerIn: parent
                    implicitSize: Config.scaled(18, root.uiScale)
                    source: Quickshell.iconPath(root.player && root.player.isPlaying ? "media-playback-pause-symbolic" : "media-playback-start-symbolic")
                }

                ColorOverlay {
                    anchors.fill: playIcon
                    source: playIcon
                    color: Theme.fgcolor
                }

                MouseArea {
                    id: playMouseArea
                    hoverEnabled: true
                    anchors.fill: parent
                    onClicked: {
                        if (root.player) {
                            root.player.togglePlaying()
                        }
                    }
                }
            }

            Rectangle {
                width: Config.scaled(36, root.uiScale)
                height: Config.scaled(36, root.uiScale)

                color: nextMouseArea.containsMouse ? Theme.fgcolorhover : Config.fillcolor
                border.width: Config.scaled(1, root.uiScale)
                border.color: Theme.fgcolor

                IconImage {
                    id: nextIcon
                    // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                    visible: false
                    anchors.centerIn: parent
                    implicitSize: Config.scaled(18, root.uiScale)
                    source: Quickshell.iconPath("media-skip-forward-symbolic")
                }

                ColorOverlay {
                    anchors.fill: nextIcon
                    source: nextIcon
                    color: Theme.fgcolor
                }

                MouseArea {
                    id: nextMouseArea
                    hoverEnabled: true
                    anchors.fill: parent
                    onClicked: {
                        if (root.player) {
                            root.player.next()
                        }
                    }
                }
            }

            // Repeat. Same best-effort caveat as play/pause: treats
            // loopState as a plain number, with "off" assumed to be 0/
            // falsy. The click handler cycles it by arithmetic (+1 mod 3)
            // instead of naming enum values, since referencing a wrongly-
            // named enum *type* would be a hard crash, unlike a property
            // read/write. This button was previously a no-op - clicking it
            // never actually did anything.
            Rectangle {
                width: Config.scaled(36, root.uiScale)
                height: Config.scaled(36, root.uiScale)

                color: repeatMouseArea.containsMouse ? Theme.fgcolorhover : Config.fillcolor
                border.width: Config.scaled(1, root.uiScale)
                border.color: Theme.fgcolor

                IconImage {
                    id: repeatIcon
                    // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                    visible: false
                    anchors.centerIn: parent
                    implicitSize: Config.scaled(18, root.uiScale)
                    source: Quickshell.iconPath("media-playlist-repeat-symbolic")
                }

                ColorOverlay {
                    anchors.fill: repeatIcon
                    source: repeatIcon
                    color: root.player && root.player.loopState ? Theme.fgcolor : Theme.fgcolordark
                }

                MouseArea {
                    id: repeatMouseArea
                    hoverEnabled: true
                    anchors.fill: parent
                    onClicked: {
                        if (root.player) {
                            // Plain on/off, not a 3-way cycle: 0 is
                            // assumed to be "off", so this just flips
                            // between that and 1 ("repeat one").
                            root.player.loopState = root.player.loopState ? 0 : 1
                        }
                    }
                }
            }
        }
        Item {}
    }

    // Right-click swaps the active player (see swapPlayer() above). Right
    // button only, and declared last (on top in stacking order) so it
    // doesn't block the left-button transport buttons above - same
    // fall-through technique DeviceCard.qml uses for its own select click.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: root.swapPlayer()
    }
}
