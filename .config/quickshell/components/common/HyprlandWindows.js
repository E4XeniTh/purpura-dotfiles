.pragma library

// The windows on a workspace, by each window's own workspace - not by the workspace's
// own list of them (HyprlandWorkspace.toplevels), which Quickshell can leave a window
// in once it's moved off. A j/clients reply asked for before a window's moved and
// come back after (workspace.lua moving a fullscreen app to a workspace of its own the
// moment it opens, say) puts it back on the workspace it left: in that one's list,
// and as its workspace. Later replies set its workspace right again, but never take
// it out of that list. `toplevels` is Hyprland.toplevels.values.
function on(toplevels, workspace) {
    if (!workspace || !toplevels) return []
    return toplevels.filter(t => same(t.workspace, workspace) && !unseen(t.lastIpcObject))
}

// xembedsniproxy's window, holding X11 (Wine/Proton) apps' tray icons: Hyprland
// never draws it (hypr/purpura.lua's TRAY ICONS FROM X11 APPS), so to the shell it's
// no window - on no workspace, picked by nothing, no app. `client` is a toplevel's
// lastIpcObject or a `hyprctl clients -j` entry.
function unseen(client) {
    return !!client && (client.class === "xembedsniproxy" || client.initialClass === "xembedsniproxy")
}

// The same workspace: the same one, or numbered alike (Quickshell can hold two
// objects for one workspace for a moment).
function same(a, b) {
    if (!a || !b) return false
    return a === b || (a.id >= 1 && a.id === b.id)
}

// A workspace as both Hyprland's window list and Quickshell's monitors can
// name it: its number when it has one, else its name. Hyprland 0.57 gives a
// special or named workspace no number in its JSON (older ones gave a special
// workspace a negative one).
function workspaceKey(workspace) {
    if (!workspace) return null
    const id = Number(workspace.id)
    if (workspace.id !== undefined && workspace.id !== null && Number.isInteger(id) && id > 0) return id
    return workspace.name ? "name:" + workspace.name : null
}

// The monitors showing a window in real fullscreen - not maximized - on a
// workspace on view there: `clients` is `hyprctl clients -j`, `monitors`
// [{ id, name, shown }] with `shown` the workspaces on view on it
// (shownWorkspaces()).
function fullscreenMonitors(clients, monitors) {
    const names = []
    for (const client of clients || []) {
        if (!client || client.mapped === false || client.hidden === true) continue
        // Hyprland's fullscreen modes: 0 none, 1 maximized, 2 fullscreen (and,
        // from Hyprlands before 0.57, 3 for both).
        if (((Number(client.fullscreen) || 0) & 2) === 0) continue
        const workspace = workspaceKey(client.workspace)
        if (workspace === null) continue
        const monitor = (monitors || []).find(m => m.id === client.monitor)
        if (!monitor || (monitor.shown || []).indexOf(workspace) < 0) continue
        if (names.indexOf(monitor.name) < 0) names.push(monitor.name)
    }
    return names
}

// The workspaces on view on a monitor (workspaceKey()s), from Quickshell's
// HyprlandMonitor: its active one, and the special one open over it (as of
// the last time Quickshell asked Hyprland about the monitors).
function shownWorkspaces(monitor) {
    const keys = []
    const active = monitor ? workspaceKey(monitor.activeWorkspace) : null
    if (active !== null) keys.push(active)
    const special = monitor && monitor.lastIpcObject ? workspaceKey(monitor.lastIpcObject.specialWorkspace) : null
    if (special !== null && keys.indexOf(special) < 0) keys.push(special)
    return keys
}
