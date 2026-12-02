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
    return toplevels.filter(t => same(t.workspace, workspace))
}

// The same workspace: the same one, or numbered alike (Quickshell can hold two
// objects for one workspace for a moment).
function same(a, b) {
    if (!a || !b) return false
    return a === b || (a.id >= 1 && a.id === b.id)
}

// The monitors showing a window in real fullscreen - not maximized - on a
// workspace on view there: `clients` is `hyprctl clients -j`, `monitors`
// [{ id, name, shown }] with `shown` the ids of the workspaces on view on it
// (its active one, and a special one open over it).
function fullscreenMonitors(clients, monitors) {
    const names = []
    for (const client of clients || []) {
        if (!client || client.mapped === false || client.hidden === true) continue
        // Hyprland's fullscreen modes are bits: 1 maximized, 2 fullscreen.
        if (((Number(client.fullscreen) || 0) & 2) === 0) continue
        const workspace = client.workspace ? client.workspace.id : undefined
        const monitor = (monitors || []).find(m => m.id === client.monitor)
        if (!monitor || (monitor.shown || []).indexOf(workspace) < 0) continue
        if (names.indexOf(monitor.name) < 0) names.push(monitor.name)
    }
    return names
}

// The ids of the workspaces on view on a monitor, from Quickshell's
// HyprlandMonitor: its active one, and the special one open over it (as of
// the last time Quickshell asked Hyprland about the monitors).
function shownWorkspaces(monitor) {
    const ids = []
    if (monitor && monitor.activeWorkspace) ids.push(monitor.activeWorkspace.id)
    const special = monitor && monitor.lastIpcObject ? monitor.lastIpcObject.specialWorkspace : null
    if (special && special.id) ids.push(special.id)
    return ids
}
