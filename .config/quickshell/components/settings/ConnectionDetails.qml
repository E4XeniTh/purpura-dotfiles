import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.UPower
import "../../Config.js" as Config
import "../common"
import "controls"
import "ConnectionsLogic.js" as Logic

// The right half of Settings > Connections (NetworkSettings.qml): what's
// picked in the tree, what there is to know about it, and what can be done
// with it - the tree's own actions as buttons and a few more, plus, for Wi-Fi,
// a searchable list of the networks in range to join, and for a Bluetooth
// adapter, the devices nearby to pair.
//
// A new Wi-Fi network is joined through helpers/wifi-join.sh (nmcli), which
// gives it a profile with its password in it. Bluetooth pairs through
// helpers/bt_agent (BluetoothAgent.qml), and whatever a device asks on the
// way - a code to compare, one to type - is asked at the top of this panel,
// whichever box is picked.
//
// An interface's addresses, routes and DNS come from `ip -j` and nmcli every
// few seconds, and its traffic from /sys/class/net/<name>/statistics every
// second - only while it's picked and the tab is open.
Item {
    id: root

    property real uiScale: 1.0
    property bool active: false
    // NetworkSettings.qml: its actions, its names and what it knows of this
    // computer.
    property var page: null
    property var node: null

    readonly property string kind: root.node ? root.node.kind : ""
    readonly property var ref: root.node ? root.node.ref : null
    readonly property string nodeKey: root.node ? root.node.key : ""

    // The network interface it's about, for addresses and traffic.
    readonly property string iface: {
        switch (root.kind) {
        case "wifiDevice":
        case "wiredDevice":
            return root.ref ? root.ref.name : ""
        case "wifiNetwork":
        case "wiredNetwork":
            return root.ref && root.ref.connected && root.node.device ? root.node.device.name : ""
        case "ztNetwork":
            return root.node.systemName
        default:
            return ""
        }
    }
    readonly property var wifiDevice: root.kind === "wifiDevice" ? root.ref : root.kind === "wifiNetwork" ? root.node.device : null
    readonly property var adapter: root.kind === "btAdapter" ? root.ref : null
    readonly property bool anyBluetoothOn: Bluetooth.adapters.values.some(a => a.enabled)

    // ---------------- addresses, routes, the access point ----------------
    property var routes: []
    property var links: []
    property var link: null
    property var nm: ({ connection: "", gateway: "", dns: [] })
    property var accessPoints: []
    property real uptime: 0
    // Which node the details running now are for - a slow answer for one
    // that's no longer picked is dropped.
    property string detailsFor: ""

    readonly property bool wantsDetails: root.kind === "host" || root.iface.length > 0 || !!root.wifiDevice

    readonly property string detailsScript: [
        'echo @@route; ip -j route show default 2>/dev/null',
        'if [ -n "$1" ]; then',
        '  echo @@addr; ip -j addr show dev "$1" 2>/dev/null',
        '  echo @@nm; nmcli -t -f GENERAL.CONNECTION,IP4.GATEWAY,IP4.DNS,IP6.DNS device show "$1" 2>/dev/null',
        'elif [ -z "$2" ]; then',
        '  echo @@links; ip -j addr show 2>/dev/null',
        '  echo @@uptime; cut -d" " -f1 /proc/uptime',
        'fi',
        'if [ -n "$2" ]; then',
        '  echo @@wifi; nmcli -t -f IN-USE,BSSID,SSID,CHAN,FREQ,RATE,SIGNAL,SECURITY device wifi list ifname "$2" --rescan no 2>/dev/null',
        'fi'
    ].join("\n")

    function refreshDetails() {
        if (!root.active || !root.wantsDetails || detailsProcess.running) return
        root.detailsFor = root.nodeKey
        detailsProcess.command = ["sh", "-c", root.detailsScript, "sh", root.iface, root.wifiDevice ? root.wifiDevice.name : ""]
        detailsProcess.running = true
    }

    function clearDetails() {
        root.routes = []
        root.links = []
        root.link = null
        root.nm = { connection: "", gateway: "", dns: [] }
        root.accessPoints = []
    }

    Process {
        id: detailsProcess

        stdout: StdioCollector {
            onStreamFinished: {
                if (root.detailsFor !== root.nodeKey) {
                    Qt.callLater(root.refreshDetails)
                    return
                }
                const s = Logic.sections(text)
                root.routes = Logic.parseDefaultRoutes(s.route || "")
                root.link = s.addr !== undefined ? Logic.parseIpAddr(s.addr) : null
                root.links = s.links !== undefined ? Logic.parseIpLinks(s.links) : []
                root.nm = Logic.parseDeviceShow(s.nm || "")
                root.accessPoints = Logic.parseWifiList(s.wifi || "")
                if (s.uptime !== undefined) root.uptime = parseFloat(s.uptime) || 0
            }
        }
    }

    Timer {
        interval: 5000
        repeat: true
        running: root.active && root.wantsDetails
        onTriggered: root.refreshDetails()
    }

    // ---------------- traffic ----------------
    property var lastSample: null
    property real rxRate: 0
    property real txRate: 0
    property real rxTotal: 0
    property real txTotal: 0
    property var rxHistory: []
    property var txHistory: []
    property string trafficFor: ""
    readonly property int historyLength: 60

    function resetTraffic() {
        root.lastSample = null
        root.rxRate = 0
        root.txRate = 0
        root.rxTotal = 0
        root.txTotal = 0
        root.rxHistory = []
        root.txHistory = []
    }

    Process {
        id: trafficProcess

        stdout: StdioCollector {
            onStreamFinished: {
                if (root.trafficFor !== root.iface) return
                const parts = text.trim().split(/\s+/)
                const sample = { rx: Number(parts[0]), tx: Number(parts[1]), at: Date.now() }
                if (parts.length < 2 || !isFinite(sample.rx) || !isFinite(sample.tx)) return
                if (root.lastSample) {
                    const rate = Logic.rates(root.lastSample, sample)
                    root.rxRate = rate.rx
                    root.txRate = rate.tx
                    root.rxHistory = Logic.pushHistory(root.rxHistory, rate.rx, root.historyLength)
                    root.txHistory = Logic.pushHistory(root.txHistory, rate.tx, root.historyLength)
                }
                root.lastSample = sample
                root.rxTotal = sample.rx
                root.txTotal = sample.tx
            }
        }
    }

    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.active && root.iface.length > 0
        onTriggered: {
            if (trafficProcess.running) return
            root.trafficFor = root.iface
            const base = "/sys/class/net/" + root.iface + "/statistics/"
            trafficProcess.command = ["cat", base + "rx_bytes", base + "tx_bytes"]
            trafficProcess.running = true
        }
    }

    onNodeKeyChanged: {
        root.clearDetails()
        root.resetTraffic()
        searchField.text = ""
        root.search = ""
        root.joining = null
        root.joinError = ""
        root.refreshDetails()
    }
    onIfaceChanged: {
        root.resetTraffic()
        root.refreshDetails()
    }
    onActiveChanged: {
        if (root.active) root.refreshDetails()
    }

    // ---------------- facts ----------------
    readonly property var kindLabels: ({
        host: "This computer",
        solaarHub: "Solaar",
        solaar: "Logitech device",
        wifiDevice: "Wi-Fi device",
        wifiNetwork: "Wi-Fi network",
        wiredDevice: "Ethernet device",
        wiredNetwork: "Wired connection",
        btAdapter: "Bluetooth adapter",
        btDevice: "Bluetooth device",
        ztService: "ZeroTier",
        ztNetwork: "ZeroTier network"
    })

    function yesNo(value) {
        return value ? "yes" : "no"
    }

    // The access point an SSID is on: the one in use, or else its strongest.
    function accessPointFor(ssid) {
        const matches = root.accessPoints.filter(a => a.ssid === ssid)
        return matches.find(a => a.inUse) || matches.sort((a, b) => b.signal - a.signal)[0] || null
    }

    function addAccessPoint(add, ssid) {
        const ap = root.accessPointFor(ssid)
        if (!ap) return
        const band = Logic.band(ap.frequency)
        add("Band", band + (ap.channel ? (band ? " · " : "") + "channel " + ap.channel : ""))
        add("Bitrate", ap.rate)
        add("Access point", ap.bssid)
    }

    function addAddressing(add) {
        if (root.link) {
            add("IPv4", root.link.ipv4)
            add("IPv6", root.link.ipv6)
        }
        const route = root.routes.find(r => r.dev === root.iface)
        add("Gateway", root.nm.gateway || (route ? route.gateway : ""))
        add("DNS", root.nm.dns)
        add("Profile", root.nm.connection)
    }

    readonly property var facts: {
        const out = []
        const add = (label, value) => {
            if (value === undefined || value === null) return
            const text = Array.isArray(value) ? value.join(", ") : String(value)
            if (text.length > 0) out.push({ label: label, value: text })
        }
        const r = root.ref
        if (!root.page) return out
        switch (root.kind) {
        case "host": {
            add("User", root.page.userName)
            add("Hostname", root.page.hostName)
            add("Kernel", root.page.kernel)
            add("Up for", root.uptime > 0 ? Logic.formatDuration(root.uptime) : "")
            if (Networking.connectivity !== undefined && typeof NetworkConnectivity !== "undefined")
                add("Internet", NetworkConnectivity.toString(Networking.connectivity))
            const route = root.routes[0]
            if (route) add("Default route", route.dev + (route.gateway ? " via " + route.gateway : ""))
            for (const l of root.links) add(l.name, l.ipv4.concat(l.ipv6))
            const b = root.page.laptopBattery
            if (b) {
                add("Battery", root.page.percent(b.percentage) + " · " + UPowerDeviceState.toString(b.state).toLowerCase())
                if (b.timeToEmpty > 0) add("Time left", Logic.formatDuration(b.timeToEmpty))
                if (b.timeToFull > 0) add("Until full", Logic.formatDuration(b.timeToFull))
                if (b.changeRate > 0) add("Power", b.changeRate.toFixed(1) + " W")
                if (b.healthSupported) add("Battery health", Math.round(b.healthPercentage) + "%")
            }
            break
        }
        case "solaarHub": {
            const devices = root.page.solaarDevices
            add("Devices", String(devices.length))
            const receivers = []
            for (const d of devices) {
                if (d.receiver && receivers.indexOf(d.receiver) === -1) receivers.push(d.receiver)
            }
            add("Receivers", receivers)
            const low = devices.filter(d => d.percentage >= 0 && Logic.batteryLow(d.percentage, d.charging))
            add("Low battery", low.map(d => root.page.names.name("solaar:" + d.name, d.name)))
            break
        }
        case "solaar":
            add("Battery", root.page.percent(r.percentage) + (r.status ? " · " + r.status : ""))
            add("Kind", r.kind)
            add("Connected through", r.receiver || "Bluetooth or USB")
            add("Codename", r.codename)
            add("Serial", r.serial)
            add("Firmware", r.firmware)
            add("Protocol", r.protocol)
            add("Report rate", r.reportRate)
            add("Wireless PID", r.wpid)
            break
        case "wifiDevice": {
            add("Interface", r.name)
            add("MAC", root.link ? root.link.mac : r.address)
            add("Radio", Networking.wifiHardwareEnabled === false ? "switched off" : Networking.wifiEnabled === false ? "off" : "on")
            const current = r.networks.values.find(n => n.connected)
            if (current) {
                add("Network", root.page.names.name("wifi:" + current.name, current.name))
                add("Signal", root.page.percent(current.signalStrength))
                add("Security", WifiSecurityType.toString(current.security))
                root.addAccessPoint(add, current.name)
            }
            root.addAddressing(add)
            break
        }
        case "wifiNetwork":
            add("SSID", r.name)
            add("State", r.connected ? "connected" : r.known ? "remembered" : "in range")
            add("Signal", r.signalStrength > 0 ? root.page.percent(r.signalStrength) : "out of range")
            add("Security", WifiSecurityType.toString(r.security))
            root.addAccessPoint(add, r.name)
            if (r.connected) root.addAddressing(add)
            break
        case "wiredDevice":
            add("Interface", r.name)
            add("MAC", root.link ? root.link.mac : r.address)
            if (r.hasLink !== undefined) add("Cable", r.hasLink ? "plugged in" : "unplugged")
            if (r.linkSpeed > 0) add("Speed", r.linkSpeed + " Mbit/s")
            add("Enabled", root.yesNo(r.nmManaged !== false))
            root.addAddressing(add)
            break
        case "wiredNetwork":
            add("Profile", r.name)
            add("State", r.connected ? "connected" : "disconnected")
            add("Interface", root.node.device ? root.node.device.name : "")
            if (r.connected) root.addAddressing(add)
            break
        case "btAdapter":
            add("Adapter", r.adapterId)
            add("State", BluetoothAdapterState.toString(r.state))
            add("Discoverable", root.yesNo(r.discoverable))
            add("Pairable", root.yesNo(r.pairable))
            add("Paired devices", String(r.devices.values.filter(d => d.paired).length))
            add("Connected", String(r.devices.values.filter(d => d.connected).length))
            break
        case "btDevice":
            add("Address", r.address)
            if (r.deviceName.length > 0 && r.deviceName !== root.node.systemName) add("Calls itself", r.deviceName)
            add("Type", Logic.bluetoothKind(r.icon))
            add("State", r.connected ? "connected" : r.paired ? "remembered" : "nearby")
            add("Paired", root.yesNo(r.paired))
            add("Bonded", root.yesNo(r.bonded))
            add("Trusted", root.yesNo(r.trusted))
            if (r.blocked) add("Blocked", "yes")
            if (root.node.battery >= 0) add("Battery", root.page.percent(root.node.battery) + (root.node.charging ? " · charging" : ""))
            // Just paired from here (helpers/bt_agent).
            if (root.agent && !r.connected) {
                const stage = root.agent.stageOf(r.address)
                if (stage === "connecting") add("Just paired", "connecting…")
                else if (stage === "connectFailed") add("Just paired", "but couldn't connect: " + root.agent.messageOf(r.address))
            }
            add("Adapter", r.adapter ? r.adapter.name : "")
            break
        case "ztService":
            add("Service", root.page.zerotierService.installed
                ? (root.page.zerotierService.active ? "running" : "stopped")
                : "not installed as a service")
            add("Networks", String(root.page.zerotierInterfaces.length))
            break
        case "ztNetwork":
            add("Interface", root.node.systemName)
            if (root.link) {
                add("MAC", root.link.mac)
                add("MTU", root.link.mtu > 0 ? String(root.link.mtu) : "")
                add("State", root.link.state)
                add("IPv4", root.link.ipv4)
                add("IPv6", root.link.ipv6)
            }
            break
        }
        return out
    }

    // ---------------- actions ----------------
    readonly property var actions: {
        const out = []
        const add = (label, action, extra) => out.push(Object.assign({ label: label, action: action, lit: false, danger: false }, extra || {}))
        const n = root.node
        const r = root.ref
        if (!n || !root.page) return out
        switch (root.kind) {
        case "host":
            if (Networking.wifiEnabled !== undefined && Networking.devices.values.some(d => d.type === DeviceType.Wifi))
                add(Networking.wifiEnabled ? "Turn Wi-Fi off" : "Turn Wi-Fi on", "wifiRadio", { lit: Networking.wifiEnabled })
            if (Bluetooth.adapters.values.length > 0)
                add(root.anyBluetoothOn ? "Turn Bluetooth off" : "Turn Bluetooth on", "bluetoothPower", { lit: root.anyBluetoothOn })
            break
        case "solaarHub":
        case "solaar":
            add("Refresh", "solaarRefresh")
            add("Open Solaar", "solaarOpen")
            break
        case "wifiDevice":
        case "wiredDevice":
        case "btAdapter":
        case "ztService":
            if (root.kind !== "ztService" || root.page.zerotierService.installed)
                add(n.state === "off" ? "Enable" : "Disable", n.state === "off" ? "enable" : "disable")
            if (root.kind === "btAdapter" && r.enabled)
                add(r.discoverable ? "Stop being discoverable" : "Make discoverable", "discoverable", { lit: r.discoverable })
            break
        case "wifiNetwork":
        case "wiredNetwork":
        case "btDevice": {
            const connected = n.state === "connected" || n.state === "saved"
            if (n.state !== "busy") add(connected ? "Disconnect" : "Connect", connected ? "disconnect" : "connect")
            if (root.kind === "btDevice") add(r.trusted ? "Stop trusting" : "Trust", "trust", { lit: r.trusted })
            if (root.kind === "wifiNetwork" && r.known) add("Forget", "forget", { danger: true })
            if (root.kind === "btDevice" && r.paired) add("Forget", "forget", { danger: true })
            break
        }
        }
        if (root.page.canRename(n)) {
            add("Rename", "rename")
            if (n.name !== n.systemName) add("Use system name", "resetName")
        }
        return out
    }

    function run(action) {
        const n = root.node
        if (!n) return
        switch (action) {
        case "rename":
            root.page.startRename(n.key)
            break
        case "resetName":
            root.page.names.rename(n.aliasKey, "", n.systemName)
            break
        case "wifiRadio":
            Networking.wifiEnabled = !Networking.wifiEnabled
            break
        case "bluetoothPower": {
            const on = !root.anyBluetoothOn
            for (const a of Bluetooth.adapters.values) a.enabled = on
            break
        }
        case "solaarRefresh":
            root.page.refreshSolaar()
            break
        case "solaarOpen":
            Quickshell.execDetached(["solaar"])
            break
        case "discoverable":
            root.ref.discoverable = !root.ref.discoverable
            break
        case "trust":
            root.ref.trusted = !root.ref.trusted
            break
        case "connect":
            if (root.kind === "wifiNetwork") root.join(root.ref)
            else {
                if (root.kind === "btDevice" && root.agent) root.agent.forget(root.ref.address)
                root.page.perform(n, action)
            }
            break
        default:
            root.page.perform(n, action)
        }
    }

    // ---------------- Wi-Fi: networks in range ----------------
    property string search: ""
    // The network waiting on a password, and why the last attempt failed.
    property var joining: null
    property string joinError: ""

    readonly property bool wifiListShown: !!root.wifiDevice && Networking.wifiEnabled !== false && root.wifiDevice.nmManaged !== false

    readonly property var networkList: {
        if (!root.wifiListShown || !root.page) return []
        const query = root.search.trim().toLowerCase()
        const names = root.page.names
        // A hidden network has no name to join it by.
        return Logic.sortNetworks(root.wifiDevice.networks.values
            .filter(n => n.name.length > 0)
            .filter(n => query.length === 0 || n.name.toLowerCase().includes(query)
                || names.name("wifi:" + n.name, n.name).toLowerCase().includes(query))
            .map(n => ({ net: n, name: n.name, connected: n.connected, signal: n.signalStrength || 0 })))
            .map(e => e.net)
    }

    // What joining it takes (ConnectionsLogic.js's wifiSecurityKind): open,
    // owe, psk, sae, wep or enterprise - from nmcli's list of what's in range,
    // or Quickshell's own name for its security while that's not caught up.
    function securityKind(net) {
        const ap = root.accessPointFor(net.name)
        return ap ? Logic.wifiSecurityKind(ap.security) : Logic.wifiSecurityKindFromName(WifiSecurityType.toString(net.security))
    }

    function needsPassword(net) {
        return Logic.wifiNeedsPassword(root.securityKind(net))
    }

    // A network it knows just connects (and asks for its password again if
    // that's turned down - see onConnectionFailed). A new one is joined
    // through helpers/wifi-join.sh, its password asked for first when it has
    // one. Enterprise networks want a username or certificate as well: that's
    // left to nmtui.
    function join(net) {
        root.joinError = ""
        if (net.known) {
            root.joining = null
            net.connect()
            return
        }
        const kind = root.securityKind(net)
        if (kind === "enterprise") {
            root.joining = null
            root.joinError = root.page.names.name("wifi:" + net.name, net.name)
                + " is a WPA Enterprise network, which needs a username or certificate - set it up with nmtui (or nm-connection-editor) once, and it joins from here after that."
        } else if (Logic.wifiNeedsPassword(kind)) {
            root.joining = net
        } else {
            root.joinWith(net, "")
        }
    }

    // The network helpers/wifi-join.sh is joining, and when it last finished.
    property string joinBusy: ""
    property real joinEndedAt: 0

    function joinWith(net, password) {
        if (joinProcess.running || !root.wifiDevice) return
        const kind = root.securityKind(net)
        root.joinError = ""
        root.joining = null
        root.joinBusy = net.name
        joinProcess.ssid = net.name
        joinProcess.displayName = root.page.names.name("wifi:" + net.name, net.name)
        joinProcess.command = ["bash", Quickshell.shellDir + "/helpers/wifi-join.sh", root.wifiDevice.name, net.name, kind]
        joinProcess.running = true
        // The password on stdin, not the command line.
        if (Logic.wifiNeedsPassword(kind)) joinProcess.write(password + "\n")
    }

    Process {
        id: joinProcess

        property string ssid: ""
        property string displayName: ""

        stdinEnabled: true

        stdout: StdioCollector {
            onStreamFinished: {
                root.joinEndedAt = Date.now()
                const result = Logic.wifiJoinResult(text, joinProcess.displayName)
                if (result.ok) return
                root.joinError = result.message
                // A wrong password: asked for again.
                if (result.askAgain && root.wifiDevice)
                    root.joining = root.wifiDevice.networks.values.find(n => n.name === joinProcess.ssid) || null
            }
        }

        onRunningChanged: {
            if (!joinProcess.running) root.joinBusy = ""
        }
    }

    // ---------------- Bluetooth: devices nearby ----------------
    readonly property var nearbyDevices: !root.adapter || !root.adapter.enabled ? []
        : root.adapter.devices.values
            .filter(d => !d.paired && !d.connected)
            .slice()
            .sort((a, b) => (b.name.length > 0) - (a.name.length > 0) || (a.name || a.address).localeCompare(b.name || b.address))

    // helpers/bt_agent (BluetoothAgent.qml) pairs when it's running; until
    // then - or if it isn't built - Quickshell's own pair(), which manages
    // devices that ask for no code.
    readonly property var agent: root.page ? root.page.bluetoothAgent : null
    readonly property bool agentReady: !!root.agent && root.agent.ready

    function pairDevice(device) {
        if (root.agentReady) root.agent.pair(root.adapter.adapterId, device.address)
        else device.pair()
    }

    // The question at the top of the panel: the oldest waiting on an answer,
    // or else a code to type on the device.
    readonly property var pairingRequest: root.agent && root.agent.requests.length > 0 ? root.agent.requests[0] : null
    readonly property var pairingDisplay: !root.pairingRequest && root.agent && root.agent.displays.length > 0 ? root.agent.displays[0] : null
    readonly property var pairingItem: root.pairingRequest || root.pairingDisplay
    readonly property bool pairingWantsCode: !!root.pairingRequest && (root.pairingRequest.type === "pin" || root.pairingRequest.type === "passkey")

    function codeValid(text) {
        if (!root.pairingRequest) return false
        return root.pairingRequest.type === "passkey" ? /^[0-9]{1,6}$/.test(text) : text.length > 0 && text.length <= 16
    }

    function answerPairing(accept) {
        const r = root.pairingRequest
        if (!r) {
            if (root.pairingDisplay) root.agent.cancelFor(root.pairingDisplay)
            return
        }
        if (!accept) root.agent.reject(r)
        else if (root.pairingWantsCode) {
            if (!root.codeValid(pairingCode.text)) return
            root.agent.answer(r, pairingCode.text)
        } else root.agent.answer(r, "yes")
        pairingCode.text = ""
    }

    // ---------------- pieces ----------------
    // A bordered one-line text field.
    component Field: Rectangle {
        id: field

        property alias text: fieldInput.text
        property string placeholder: ""
        property bool secret: false

        signal accepted()

        function focusInput() {
            fieldInput.forceActiveFocus()
        }

        implicitHeight: Config.scaled(32, root.uiScale)
        color: Config.fillcolor
        border.width: Config.scaled(2, root.uiScale)
        border.color: fieldInput.activeFocus ? Theme.fgcolorlight : Theme.fgcolor

        TextInput {
            id: fieldInput

            anchors {
                fill: parent
                margins: Config.scaled(8, root.uiScale)
            }
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            echoMode: field.secret ? TextInput.Password : TextInput.Normal
            selectByMouse: true
            clip: true
            onAccepted: field.accepted()

            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: fieldInput.text.length === 0
                text: field.placeholder
                color: Theme.fgcolorhint
                font: fieldInput.font
            }
        }
    }

    // Four bars, lit by a 0 - 1 signal.
    component SignalBars: Item {
        id: bars

        property real strength: 0
        property color color: Theme.fgcolor

        implicitWidth: Config.scaled(18, root.uiScale)
        implicitHeight: Config.scaled(14, root.uiScale)

        Repeater {
            model: 4

            Rectangle {
                required property int index

                readonly property real barWidth: (bars.width - Config.scaled(2, root.uiScale) * 3) / 4

                x: index * (barWidth + Config.scaled(2, root.uiScale))
                y: bars.height - height
                width: barWidth
                height: bars.height * (index + 1) / 4
                color: index < Logic.signalBars(bars.strength) ? bars.color : Theme.fgcolordark
            }
        }
    }

    // ---------------- layout ----------------
    Flickable {
        id: scroller

        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: body

            width: scroller.width
            spacing: Config.scaled(10, root.uiScale)

            // ---------------- Bluetooth: what pairing asks ----------------
            // At the top whichever box is picked: a phone pairing with this
            // computer can ask at any moment.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: Config.scaled(8, root.uiScale)
                visible: !!root.pairingItem
                spacing: Config.scaled(8, root.uiScale)

                SectionHeader {
                    uiScale: root.uiScale
                    text: "Bluetooth pairing"
                }

                Text {
                    Layout.fillWidth: true
                    text: root.pairingItem ? Logic.bluetoothQuestion(root.pairingRequest ? "request" : "display", root.pairingItem) : ""
                    textFormat: Text.PlainText
                    color: Theme.fgcolor
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(13, root.uiScale)
                    wrapMode: Text.Wrap
                }

                // The code to compare, or to type on the device.
                Text {
                    readonly property string code: root.pairingRequest ? (root.pairingRequest.passkey || "")
                        : root.pairingDisplay ? root.pairingDisplay.code : ""

                    visible: code.length > 0
                    text: code.length === 6 ? code.slice(0, 3) + " " + code.slice(3) : code
                    textFormat: Text.PlainText
                    color: Theme.fgcolorlight
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(28, root.uiScale)
                    font.bold: true
                    font.letterSpacing: Config.scaled(2, root.uiScale)
                }

                Field {
                    id: pairingCode

                    Layout.fillWidth: true
                    visible: root.pairingWantsCode
                    placeholder: root.pairingRequest && root.pairingRequest.type === "passkey" ? "The 6-digit code it shows" : "PIN"
                    onAccepted: root.answerPairing(true)
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: Config.scaled(8, root.uiScale)

                    ActionButton {
                        visible: !!root.pairingRequest
                        uiScale: root.uiScale
                        lit: true
                        enabled: !root.pairingWantsCode || root.codeValid(pairingCode.text)
                        text: root.pairingRequest && (root.pairingRequest.type === "authorize" || root.pairingRequest.type === "service") ? "Allow" : "Pair"
                        onClicked: root.answerPairing(true)
                    }

                    ActionButton {
                        uiScale: root.uiScale
                        danger: !!root.pairingRequest && !root.pairingWantsCode
                        text: !root.pairingRequest ? "Cancel pairing" : root.pairingWantsCode ? "Cancel" : "Reject"
                        onClicked: root.answerPairing(false)
                    }
                }

                // A new question gets a clean field, focused when it wants a code.
                Connections {
                    target: root

                    function onPairingRequestChanged() {
                        pairingCode.text = ""
                        if (root.pairingWantsCode) pairingCode.focusInput()
                    }
                }
            }

            // ---------------- what it is ----------------
            RowLayout {
                Layout.fillWidth: true
                spacing: Config.scaled(10, root.uiScale)

                Text {
                    Layout.fillWidth: true
                    text: root.node ? root.node.name : ""
                    textFormat: Text.PlainText
                    color: Theme.fgcolorlight
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(20, root.uiScale)
                    font.bold: true
                    elide: Text.ElideRight
                }

                Tag {
                    uiScale: root.uiScale
                    label: root.kindLabels[root.kind] || ""
                }
            }

            Text {
                Layout.fillWidth: true
                visible: !!root.node && root.node.name !== root.node.systemName
                text: root.node ? "Renamed here from " + root.node.systemName : ""
                textFormat: Text.PlainText
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(12, root.uiScale)
                elide: Text.ElideRight
            }

            // ---------------- details ----------------
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: Config.scaled(4, root.uiScale)
                spacing: Config.scaled(4, root.uiScale)

                Repeater {
                    model: root.facts

                    delegate: RowLayout {
                        id: factRow

                        required property var modelData

                        Layout.fillWidth: true
                        spacing: Config.scaled(12, root.uiScale)

                        Text {
                            Layout.preferredWidth: Config.scaled(130, root.uiScale)
                            Layout.alignment: Qt.AlignTop
                            text: factRow.modelData.label
                            textFormat: Text.PlainText
                            color: Theme.fgcolorhint
                            font.family: Config.fontfamily
                            font.pixelSize: Config.scaled(13, root.uiScale)
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: factRow.modelData.value
                            textFormat: Text.PlainText
                            color: Theme.fgcolor
                            font.family: Config.fontfamily
                            font.pixelSize: Config.scaled(13, root.uiScale)
                            wrapMode: Text.WrapAnywhere
                        }
                    }
                }
            }

            // ---------------- what to do ----------------
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: Config.scaled(6, root.uiScale)
                spacing: Config.scaled(8, root.uiScale)

                Repeater {
                    model: root.actions

                    delegate: ActionButton {
                        required property var modelData

                        uiScale: root.uiScale
                        text: modelData.label
                        lit: modelData.lit
                        danger: modelData.danger
                        onClicked: root.run(modelData.action)
                    }
                }
            }

            // ---------------- Solaar: how often ----------------
            SectionHeader {
                visible: root.kind === "solaarHub" || root.kind === "solaar"
                uiScale: root.uiScale
                text: "Update every"
            }

            Flow {
                Layout.fillWidth: true
                visible: root.kind === "solaarHub" || root.kind === "solaar"
                spacing: Config.scaled(8, root.uiScale)

                Repeater {
                    model: root.page ? root.page.solaarIntervals : []

                    delegate: ActionButton {
                        required property int modelData

                        uiScale: root.uiScale
                        text: modelData + " s"
                        lit: root.page && root.page.solaarInterval === modelData
                        onClicked: root.page.setSolaarInterval(modelData)
                    }
                }
            }

            // ---------------- traffic ----------------
            SectionHeader {
                visible: root.iface.length > 0
                uiScale: root.uiScale
                text: "Traffic"
            }

            RowLayout {
                Layout.fillWidth: true
                visible: root.iface.length > 0
                spacing: Config.scaled(18, root.uiScale)

                Text {
                    text: "↓ " + Logic.formatRate(root.rxRate)
                    color: Theme.fgcolor
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(15, root.uiScale)
                    font.bold: true
                }

                Text {
                    text: "↑ " + Logic.formatRate(root.txRate)
                    color: Theme.fgcolorlight
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(15, root.uiScale)
                    font.bold: true
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: "since boot ↓ " + Logic.formatBytes(root.rxTotal) + "  ↑ " + Logic.formatBytes(root.txTotal)
                    color: Theme.fgcolorhint
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(12, root.uiScale)
                }
            }

            // The last minute: down in fgcolor, up in fgcolorlight, scaled to
            // the busiest second.
            Canvas {
                id: trafficGraph

                readonly property var rx: root.rxHistory
                readonly property var tx: root.txHistory

                Layout.fillWidth: true
                Layout.preferredHeight: Config.scaled(70, root.uiScale)
                visible: root.iface.length > 0

                // Repainted as the highlight color fades (Settings > General > Shell).
                readonly property color ink: Theme.fgcolor
                onInkChanged: requestPaint()

                onRxChanged: requestPaint()
                onTxChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    const line = Config.scaled(2, root.uiScale)
                    ctx.lineWidth = line
                    ctx.strokeStyle = Theme.fgcolordark
                    ctx.strokeRect(line / 2, line / 2, width - line, height - line)
                    const peak = Math.max(1024, Math.max.apply(null, trafficGraph.rx.concat(trafficGraph.tx, [0])))
                    const step = (width - line * 2) / (root.historyLength - 1)
                    const draw = (values, color) => {
                        if (values.length < 2) return
                        ctx.strokeStyle = color
                        ctx.beginPath()
                        const offset = root.historyLength - values.length
                        for (let i = 0; i < values.length; i++) {
                            const x = line + (offset + i) * step
                            const y = height - line * 2 - (height - line * 4) * values[i] / peak
                            if (i === 0) ctx.moveTo(x, y)
                            else ctx.lineTo(x, y)
                        }
                        ctx.stroke()
                    }
                    draw(trafficGraph.tx, Theme.fgcolorlight)
                    draw(trafficGraph.rx, Theme.fgcolor)
                }
            }

            // ---------------- Wi-Fi networks ----------------
            SectionHeader {
                visible: root.wifiListShown
                uiScale: root.uiScale
                text: "Networks"
            }

            Field {
                id: searchField

                Layout.fillWidth: true
                visible: root.wifiListShown
                placeholder: "Search networks"
                onTextChanged: root.search = searchField.text
            }

            Repeater {
                model: ScriptModel {
                    values: root.networkList
                }

                delegate: ColumnLayout {
                    id: networkRow

                    required property var modelData

                    readonly property var net: networkRow.modelData
                    readonly property bool asking: root.joining === networkRow.net
                    readonly property string displayName: root.page.names.name("wifi:" + networkRow.net.name, networkRow.net.name)

                    Layout.fillWidth: true
                    spacing: Config.scaled(6, root.uiScale)

                    Connections {
                        target: networkRow.net

                        function onConnectionFailed(reason) {
                            // helpers/wifi-join.sh says what went wrong with its own.
                            if (joinProcess.running || Date.now() - root.joinEndedAt < 3000) return
                            if (reason === ConnectionFailReason.NoSecrets && root.needsPassword(networkRow.net)) {
                                root.joining = networkRow.net
                                root.joinError = "Wrong or missing password for " + networkRow.displayName + "."
                            } else {
                                root.joinError = networkRow.displayName + ": " + ConnectionFailReason.toString(reason)
                            }
                        }
                    }

                    DashCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Config.scaled(40, root.uiScale)
                        uiScale: root.uiScale
                        color: rowMouse.containsMouse ? Theme.fgcolorhover : Config.fillcolor
                        border.color: networkRow.net.connected ? Theme.fgcolorlight : Theme.fgcolor

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            // Known ones are in the tree: show them there.
                            onClicked: {
                                if (networkRow.net.known || networkRow.net.connected)
                                    root.page.select("wifi:" + root.wifiDevice.name + ":" + networkRow.net.name)
                            }
                        }

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: Config.scaled(10, root.uiScale)
                                rightMargin: Config.scaled(6, root.uiScale)
                            }
                            spacing: Config.scaled(10, root.uiScale)

                            SignalBars {
                                strength: networkRow.net.signalStrength
                                color: networkRow.net.connected ? Theme.fgcolorlight : Theme.fgcolor
                            }

                            Text {
                                Layout.fillWidth: true
                                text: networkRow.displayName
                                textFormat: Text.PlainText
                                color: networkRow.net.connected ? Theme.fgcolorlight : Theme.fgcolor
                                font.family: Config.fontfamily
                                font.pixelSize: Config.scaled(13, root.uiScale)
                                font.bold: networkRow.net.connected
                                elide: Text.ElideRight
                            }

                            Text {
                                text: WifiSecurityType.toString(networkRow.net.security)
                                color: Theme.fgcolorhint
                                font.family: Config.fontfamily
                                font.pixelSize: Config.scaled(11, root.uiScale)
                            }

                            Tag {
                                visible: networkRow.net.connected || networkRow.net.known
                                uiScale: root.uiScale
                                label: networkRow.net.connected ? "Connected" : "Saved"
                            }

                            ActionButton {
                                readonly property bool busy: networkRow.net.stateChanging || root.joinBusy === networkRow.net.name

                                Layout.preferredHeight: Config.scaled(28, root.uiScale)
                                uiScale: root.uiScale
                                enabled: !busy && (networkRow.net.connected || !joinProcess.running)
                                text: busy ? "…" : networkRow.net.connected ? "Disconnect" : "Connect"
                                onClicked: {
                                    if (networkRow.net.connected) networkRow.net.disconnect()
                                    else root.join(networkRow.net)
                                }
                            }
                        }
                    }

                    // Asked for when joining a network that needs one.
                    RowLayout {
                        Layout.fillWidth: true
                        visible: networkRow.asking
                        spacing: Config.scaled(8, root.uiScale)

                        Field {
                            id: passwordField

                            Layout.fillWidth: true
                            secret: true
                            placeholder: "Password for " + networkRow.displayName
                            onAccepted: {
                                if (passwordField.text.length > 0) joinButton.clicked()
                            }
                        }

                        ActionButton {
                            id: joinButton
                            uiScale: root.uiScale
                            text: "Join"
                            lit: true
                            enabled: passwordField.text.length > 0 && !joinProcess.running
                            onClicked: {
                                root.joinWith(networkRow.net, passwordField.text)
                                passwordField.text = ""
                            }
                        }

                        ActionButton {
                            uiScale: root.uiScale
                            text: "Cancel"
                            onClicked: {
                                root.joining = null
                                passwordField.text = ""
                            }
                        }
                    }

                    onAskingChanged: {
                        if (networkRow.asking) passwordField.focusInput()
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: root.wifiListShown && root.networkList.length === 0
                text: root.search.length > 0 ? "No network matches." : "Looking for networks…"
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
            }

            Text {
                Layout.fillWidth: true
                visible: root.wifiListShown && root.joinError.length > 0
                text: root.joinError
                textFormat: Text.PlainText
                color: Config.fgcolorred
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
                wrapMode: Text.Wrap
            }

            // ---------------- Bluetooth: nearby ----------------
            SectionHeader {
                visible: !!root.adapter && root.adapter.enabled
                uiScale: root.uiScale
                text: "Nearby devices"
            }

            Repeater {
                model: ScriptModel {
                    values: root.nearbyDevices
                }

                delegate: ColumnLayout {
                    id: nearbyRow

                    required property var modelData

                    readonly property var device: nearbyRow.modelData
                    // helpers/bt_agent's pairing of it: "pairing", "failed"...
                    readonly property string stage: root.agent ? root.agent.stageOf(nearbyRow.device.address) : ""
                    readonly property bool pairing: nearbyRow.stage === "pairing" || nearbyRow.device.pairing

                    Layout.fillWidth: true
                    spacing: Config.scaled(4, root.uiScale)

                    // Paired through Quickshell's own pair() (no bt_agent):
                    // trusted, so it can reconnect by itself, and connected -
                    // it then shows up in the tree. bt_agent does both itself.
                    Connections {
                        target: nearbyRow.device
                        enabled: !root.agentReady

                        function onPairedChanged() {
                            if (!nearbyRow.device.paired) return
                            nearbyRow.device.trusted = true
                            nearbyRow.device.connect()
                        }
                    }

                    DashCard {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Config.scaled(40, root.uiScale)
                        uiScale: root.uiScale
                        border.color: nearbyRow.pairing ? Theme.fgcolorlight : Theme.fgcolor

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: Config.scaled(10, root.uiScale)
                                rightMargin: Config.scaled(6, root.uiScale)
                            }
                            spacing: Config.scaled(10, root.uiScale)

                            Text {
                                Layout.fillWidth: true
                                text: nearbyRow.device.name.length > 0 ? nearbyRow.device.name : nearbyRow.device.address
                                textFormat: Text.PlainText
                                color: Theme.fgcolor
                                font.family: Config.fontfamily
                                font.pixelSize: Config.scaled(13, root.uiScale)
                                elide: Text.ElideRight
                            }

                            Text {
                                text: Logic.bluetoothKind(nearbyRow.device.icon)
                                color: Theme.fgcolorhint
                                font.family: Config.fontfamily
                                font.pixelSize: Config.scaled(11, root.uiScale)
                            }

                            // Under way through bt_agent, it can be given up.
                            ActionButton {
                                Layout.preferredHeight: Config.scaled(28, root.uiScale)
                                uiScale: root.uiScale
                                enabled: !nearbyRow.pairing || nearbyRow.stage === "pairing"
                                text: nearbyRow.stage === "pairing" ? "Cancel" : nearbyRow.pairing ? "Pairing…" : "Pair"
                                onClicked: {
                                    if (nearbyRow.stage === "pairing") root.agent.cancel(root.adapter.adapterId, nearbyRow.device.address)
                                    else root.pairDevice(nearbyRow.device)
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: nearbyRow.stage === "pairing" || nearbyRow.stage === "failed"
                        text: nearbyRow.stage === "pairing"
                            ? "Pairing… answer on the device if it asks."
                            : "Couldn't pair: " + (root.agent ? root.agent.messageOf(nearbyRow.device.address) : "")
                        textFormat: Text.PlainText
                        color: nearbyRow.stage === "failed" ? Config.fgcolorred : Theme.fgcolorhint
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(12, root.uiScale)
                        wrapMode: Text.Wrap
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                visible: !!root.adapter && root.adapter.enabled && root.nearbyDevices.length === 0
                text: "Looking for devices… (they need to be in pairing mode)"
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
                wrapMode: Text.Wrap
            }

            // ---------------- notes ----------------
            Text {
                Layout.fillWidth: true
                Layout.topMargin: Config.scaled(8, root.uiScale)
                visible: text.length > 0
                text: root.kind === "ztService" || root.kind === "ztNetwork"
                    ? "Joining and leaving ZeroTier networks needs root: sudo zerotier-cli join <network id>. Stopping or starting the service asks for your password."
                    : root.kind === "btAdapter" && root.agent && root.agent.unavailable
                    ? "Devices that show or ask for a code (phones, keyboards) need purpura's pairing helper, which isn't built: make -C ~/.config/quickshell/helpers bt_agent. Until it is, only devices that ask nothing pair from here."
                    : root.kind === "btAdapter" && root.adapter.enabled && !root.adapter.discoverable
                    ? "Pairing a phone from the phone's side? Make this computer discoverable first."
                    : root.kind === "solaar" || root.kind === "solaarHub"
                    ? "Read from Solaar every " + (root.page ? root.page.solaarInterval : 15) + " seconds while this page is open. Solaar's own window has the devices' settings."
                    : ""
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(12, root.uiScale)
                wrapMode: Text.Wrap
            }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Config.scaled(8, root.uiScale)
            }
        }
    }
}
