import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../../Config.js" as Config
import "../../../wallpaper/WallpaperLogic.js" as Logic
import "../../common"

// A path to type or paste in: ~ is the home folder, and quotes round it or
// a file:// in front are taken off (Logic.expandPath). Enter checks it's
// there and of the right kind before handing it over (picked); what's
// wrong with it shows underneath instead. Escape puts back the one in use,
// and a blank one hands over "" - none.
ColumnLayout {
    id: root

    property real uiScale: 1.0
    // The path in use - shown with ~ for the home folder.
    property string value: ""
    property string placeholder: ""
    // What it has to be, "file" or "folder", and why the other won't do.
    property string kind: "file"
    property string wrongKindText: root.kind === "file" ? "That's a folder, not a file." : "That's a file, not a folder."
    // A file's name has to end in one of these, case aside - any, with none.
    property var suffixes: []
    property string wrongSuffixText: ""

    signal picked(string path)

    readonly property string home: Quickshell.env("HOME")
    readonly property string shown: Logic.tildePath(root.value, root.home)
    property string error: ""

    spacing: Config.scaled(4, root.uiScale)

    onShownChanged: root.reset()
    // Hidden, it gives up the keyboard - or Escape would never reach
    // Settings to close it.
    onVisibleChanged: {
        if (!root.visible) input.focus = false
    }

    function reset() {
        input.text = root.shown
        root.error = ""
    }

    function focusInput() {
        input.forceActiveFocus()
        input.selectAll()
    }

    function submit() {
        const path = Logic.expandPath(input.text, root.home)
        if (path === root.value) {
            root.reset()
            input.focus = false
        } else if (path === "") {
            root.error = ""
            input.focus = false
            root.picked("")
        } else {
            root.check(path)
        }
    }

    // ---------------- is it there ----------------
    // find prints what it is (f or d, links followed) and an r if it can be
    // read - and nothing, for nothing there. One look at a time: a path
    // asked about meanwhile waits for it.
    property string checking: ""
    property string queued: ""

    function check(path) {
        if (checker.running) {
            root.queued = path
            return
        }
        root.checking = path
        checker.command = ["find", "-L", path, "-maxdepth", "0", "-printf", "%y", "-readable", "-printf", "r"]
        checker.running = true
    }

    function judge(path, found) {
        // Typed over since.
        if (path !== Logic.expandPath(input.text, root.home)) return
        const type = found.charAt(0) === "f" ? "file" : found.charAt(0) === "d" ? "folder" : ""
        const name = path.toLowerCase()
        let why = ""
        // A link to nothing is "l" - nothing there either.
        if (found === "" || found.charAt(0) === "l") why = "There's nothing at " + Logic.tildePath(path, root.home) + "."
        else if (type === "") why = "That isn't a file or a folder."
        else if (found.indexOf("r") < 0) why = "You don't have permission to open that."
        else if (type !== root.kind) why = root.wrongKindText
        else if (type === "file" && root.suffixes.length > 0 && !root.suffixes.some(s => name.endsWith(s))) why = root.wrongSuffixText
        root.error = why
        if (why !== "") return
        input.focus = false
        root.picked(path)
    }

    Process {
        id: checker

        stdout: StdioCollector {
            onStreamFinished: {
                const found = text
                if (root.queued !== "") {
                    const next = root.queued
                    root.queued = ""
                    // Once this one's done with.
                    Qt.callLater(root.check, next)
                    return
                }
                root.judge(root.checking, found)
            }
        }
    }

    // ---------------- the box ----------------
    Rectangle {
        Layout.fillWidth: true
        Layout.maximumWidth: Config.scaled(420, root.uiScale)
        Layout.preferredHeight: Config.scaled(32, root.uiScale)
        color: Config.fillcolor
        border.width: Config.scaled(2, root.uiScale)
        border.color: input.activeFocus ? Theme.fgcolorlight : Theme.fgcolor

        TextInput {
            id: input

            anchors {
                fill: parent
                leftMargin: Config.scaled(8, root.uiScale)
                rightMargin: Config.scaled(8, root.uiScale)
            }
            verticalAlignment: TextInput.AlignVCenter
            text: root.shown
            color: Theme.fgcolor
            selectionColor: Theme.fgcolor
            selectedTextColor: "#000000"
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            selectByMouse: true
            clip: true

            onAccepted: root.submit()
            Keys.onEscapePressed: {
                root.reset()
                input.focus = false
            }
        }

        Text {
            anchors.fill: input
            verticalAlignment: Text.AlignVCenter
            visible: input.text === ""
            text: root.placeholder
            elide: Text.ElideRight
            color: Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
        }
    }

    SettingHint {
        visible: root.error !== ""
        uiScale: root.uiScale
        indented: false
        text: root.error
        color: Theme.fgcolor
    }
}
