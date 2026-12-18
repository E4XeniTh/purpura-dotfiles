import QtQuick
import Quickshell
import Quickshell.Io
import "ConnectionsLogic.js" as Logic

// Bluetooth pairing for Settings > Connections (NetworkSettings.qml), through
// helpers/bt_agent: BlueZ's pairing agent, run while the tab's open.
//
// Quickshell's own pair() only manages a device that asks nothing - most
// mice and headsets. Anything that wants a code checked (a phone's six digits,
// a keyboard you type them on, an old headset's PIN) needs an agent to ask,
// and a bare Hyprland session has none. bt_agent is one: it pairs, trusts and
// connects a device, and hands every question BlueZ has along the way - and
// those of a phone pairing with this computer - to here, where the details
// panel (ConnectionDetails.qml) asks them.
//
// Not built (make -C ~/.config/quickshell/helpers bt_agent), it's `unavailable`
// and the page falls back to Quickshell's pair().
Item {
    id: agent

    // Runs while true.
    property bool active: false

    // Registered with BlueZ: pairing goes through here.
    property bool ready: false

    // Started and stopped again without getting ready: not built.
    property int failedStarts: 0
    readonly property bool unavailable: agent.active && !agent.ready && agent.failedStarts > 0 && !agentProcess.running

    // Pairings under way or gone wrong, by address (upper case): { stage,
    // message } - stage "pairing", "connecting" (paired, connecting now),
    // "failed" (not paired) or "connectFailed" (paired, didn't connect).
    property var pairings: ({})
    // Questions waiting on an answer, oldest first: { id, type, device,
    // address, name, passkey, uuid } - type confirm, authorize, service, pin
    // or passkey (bt_agent.c).
    property var requests: []
    // Codes to type on a device: { type (pin/passkey), device, address, name,
    // code, entered }.
    property var displays: []
    // Pairings given up from here: their failure isn't one to show.
    property var cancelled: ({})

    // Pairing something - device discovery pauses meanwhile (NetworkSettings.qml):
    // some adapters can't do both at once.
    readonly property bool busy: Object.keys(agent.pairings).some(a => agent.pairings[a].stage === "pairing")

    signal paired(string address)

    function key(address) {
        return String(address || "").toUpperCase()
    }

    function stageOf(address) {
        const p = agent.pairings[agent.key(address)]
        return p ? p.stage : ""
    }

    function messageOf(address) {
        const p = agent.pairings[agent.key(address)]
        return p ? p.message : ""
    }

    function setPairing(address, value) {
        const next = Object.assign({}, agent.pairings)
        if (value) next[agent.key(address)] = value
        else delete next[agent.key(address)]
        agent.pairings = next
    }

    function send(line) {
        if (!agentProcess.running) return false
        agentProcess.write(line + "\n")
        return true
    }

    // Pairs, trusts and connects; false when it isn't ready to.
    function pair(adapterId, address) {
        if (!agent.ready) return false
        agent.setPairing(address, { stage: "pairing", message: "" })
        return agent.send("pair " + adapterId + " " + address)
    }

    function cancel(adapterId, address) {
        const given = Object.assign({}, agent.cancelled)
        given[agent.key(address)] = true
        agent.cancelled = given
        agent.send("cancel " + adapterId + " " + address)
        agent.dropFor(address)
    }

    // A question or code's device is BlueZ's /org/bluez/<adapter>/dev_...
    function cancelFor(item) {
        const adapterId = String(item.device || "").split("/")[3] || ""
        if (adapterId.length > 0) agent.cancel(adapterId, item.address)
    }

    function uncancel(address) {
        if (!agent.cancelled[agent.key(address)]) return
        const given = Object.assign({}, agent.cancelled)
        delete given[agent.key(address)]
        agent.cancelled = given
    }

    function answer(request, value) {
        agent.send("reply " + request.id + " " + value)
        agent.requests = agent.requests.filter(r => r.id !== request.id)
    }

    function reject(request) {
        agent.send("reject " + request.id)
        agent.requests = agent.requests.filter(r => r.id !== request.id)
    }

    function forget(address) {
        agent.setPairing(address, null)
    }

    function dropFor(address) {
        const k = agent.key(address)
        agent.requests = agent.requests.filter(r => agent.key(r.address) !== k)
        agent.displays = agent.displays.filter(d => agent.key(d.address) !== k)
    }

    function reset() {
        agent.ready = false
        agent.requests = []
        agent.displays = []
        // What was under way is lost with it.
        const next = {}
        for (const a in agent.pairings) {
            const p = agent.pairings[a]
            next[a] = p.stage === "pairing" ? { stage: "failed", message: "the pairing helper stopped" } : p
        }
        agent.pairings = next
    }

    function handle(line) {
        let e
        try {
            e = JSON.parse(line)
        } catch (error) {
            return
        }
        switch (e.event) {
        case "ready":
            agent.ready = true
            agent.failedStarts = 0
            break
        case "gone":
            agent.reset()
            break
        case "request":
            agent.requests = agent.requests.concat([e])
            break
        case "display":
            // One code a device: a keyboard's count of digits typed updates it.
            agent.displays = agent.displays.filter(d => agent.key(d.address) !== agent.key(e.address)).concat([e])
            break
        case "cancel":
            agent.requests = []
            agent.displays = []
            break
        case "pairing":
            agent.setPairing(e.address, { stage: "pairing", message: "" })
            agent.uncancel(e.address)
            break
        case "paired":
            agent.dropFor(e.address)
            agent.setPairing(e.address, { stage: "connecting", message: "" })
            agent.paired(agent.key(e.address))
            break
        case "connected":
            agent.setPairing(e.address, null)
            break
        case "failed":
            agent.dropFor(e.address)
            if (agent.cancelled[agent.key(e.address)]) {
                agent.uncancel(e.address)
                agent.setPairing(e.address, null)
                break
            }
            agent.setPairing(e.address, {
                stage: e.stage === "connect" ? "connectFailed" : "failed",
                message: Logic.bluetoothError(e.error, e.message)
            })
            break
        }
    }

    Process {
        id: agentProcess

        command: [Quickshell.shellDir + "/helpers/bt_agent"]
        stdinEnabled: true

        stdout: SplitParser {
            onRead: (line) => agent.handle(line)
        }

        onRunningChanged: {
            if (agentProcess.running) return
            if (!agent.ready) agent.failedStarts++
            agent.reset()
        }
    }

    onActiveChanged: {
        if (agent.active) agent.failedStarts = 0
        agentProcess.running = agent.active
    }
    Component.onCompleted: agentProcess.running = agent.active

    // Started again should it stop while wanted - a couple of times, not
    // forever when it isn't built.
    Timer {
        interval: 3000
        repeat: true
        running: agent.active && !agentProcess.running && agent.failedStarts < 3
        onTriggered: agentProcess.running = true
    }
}
