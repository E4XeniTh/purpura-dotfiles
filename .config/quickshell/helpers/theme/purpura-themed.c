/*
 * purpura-themed: the desktop's accent color, live - and whether its
 * notifications are muted.
 *
 * A Settings portal backend (org.freedesktop.impl.portal.Settings) that
 * gives two settings. One's org.freedesktop.appearance accent-color - the
 * standard place apps look for the desktop's accent color - kept on
 * the shell's highlight color: the one picked in Settings > General > Style
 * (themesettings.json, see components/common/Theme.qml), or with none
 * picked, the one purpura.sh installed (Config.js's fgcolor).
 *
 * When the color's changed, it doesn't jump: SettingChanged goes out about
 * 30 times a second while it fades there, mixed and eased exactly as the
 * shell's own fade (Theme.qml), over the same time (themesettings.json's
 * fadeMs). Who follows it:
 *   - GTK 4 (4.24 and later) reads accent-color through xdg-desktop-portal
 *     and hands it to CSS as @accent_color, which purpura's gtk-4.0/gtk.css
 *     builds its colors from;
 *   - the GTK 3 module and the purpura Qt platform theme (beside this file)
 *     listen to this service directly, and recolor the installed theme to it.
 *
 * The other's org.gnome.desktop.notifications show-banners, GNOME's own: off
 * while notifications are muted (notificationsettings.json, see
 * components/system/NotificationMute.qml). It's how an app that follows Do Not
 * Disturb knows to keep its notifications' sounds quiet.
 *
 * Started by D-Bus when something first asks for it (see the .service file
 * purpura.sh writes), and stays up for the session. xdg-desktop-portal only
 * asks it when ~/.config/xdg-desktop-portal/hyprland-portals.conf lists
 * "purpura" for org.freedesktop.impl.portal.Settings - purpura.sh sets that
 * up too.
 *
 * usage: purpura-themed            serve (what D-Bus runs)
 *        purpura-themed --print    print the color it would serve, and exit
 */
#include <gio/gio.h>
#include <stdio.h>
#include <string.h>

#include "purpura-recolor.h"

#define BUS_NAME "org.freedesktop.impl.portal.desktop.purpura"
#define OBJECT_PATH "/org/freedesktop/portal/desktop"
#define INTERFACE "org.freedesktop.impl.portal.Settings"
#define NAMESPACE "org.freedesktop.appearance"
#define KEY "accent-color"
#define NOTIFICATIONS_NAMESPACE "org.gnome.desktop.notifications"
#define NOTIFICATIONS_KEY "show-banners"

#define FRAME_MS 33
#define DEFAULT_FADE_MS 500
#define MAX_FADE_MS 5000

static const char introspection_xml[] =
    "<node>"
    "  <interface name='" INTERFACE "'>"
    "    <method name='ReadAll'>"
    "      <arg type='as' name='namespaces' direction='in'/>"
    "      <arg type='a{sa{sv}}' name='value' direction='out'/>"
    "    </method>"
    "    <method name='Read'>"
    "      <arg type='s' name='namespace' direction='in'/>"
    "      <arg type='s' name='key' direction='in'/>"
    "      <arg type='v' name='value' direction='out'/>"
    "    </method>"
    "    <signal name='SettingChanged'>"
    "      <arg type='s' name='namespace'/>"
    "      <arg type='s' name='key'/>"
    "      <arg type='v' name='value'/>"
    "    </signal>"
    "    <property name='version' type='u' access='read'/>"
    "  </interface>"
    "</node>";

static GMainLoop *loop;
static GDBusConnection *bus;

static char *quickshell_dir;
static char *settings_path;
static char *notifications_path;

/* What's being served now, and the fade it's part of. */
static PurpuraRgbF shown;
static PurpuraRgbF fade_from;
static PurpuraRgb fade_to;
static gint64 fade_start;
static int fade_ms = DEFAULT_FADE_MS;
static guint frame_source;
static guint reload_source;

static bool notifications_muted;

/* ---------------- where the color comes from ---------------- */

/* The string value of "key" in a flat JSON object, e.g. "#00c8ff" for
 * "primary" - themesettings.json is only ever that, written by Theme.qml
 * and purpura.sh. */
static bool json_string(const char *json, const char *key, char *out, size_t size)
{
    g_autofree char *quoted = g_strdup_printf("\"%s\"", key);
    const char *p = strstr(json, quoted);
    if (!p) return false;
    p += strlen(quoted);
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    if (*p++ != ':') return false;
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    if (*p++ != '"') return false;
    size_t n = 0;
    while (p[n] && p[n] != '"' && n + 1 < size) n++;
    if (p[n] != '"') return false;
    memcpy(out, p, n);
    out[n] = '\0';
    return true;
}

static bool json_number(const char *json, const char *key, long *out)
{
    g_autofree char *quoted = g_strdup_printf("\"%s\"", key);
    const char *p = strstr(json, quoted);
    char *end;
    if (!p) return false;
    p += strlen(quoted);
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    if (*p++ != ':') return false;
    long n = strtol(p, &end, 10);
    if (end == p) return false;
    *out = n;
    return true;
}

static bool json_true(const char *json, const char *key)
{
    g_autofree char *quoted = g_strdup_printf("\"%s\"", key);
    const char *p = strstr(json, quoted);
    if (!p) return false;
    p += strlen(quoted);
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    if (*p++ != ':') return false;
    while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') p++;
    return strncmp(p, "true", 4) == 0;
}

/* Config.js's `var fgcolor = "#rrggbb"`: the color purpura.sh installed. */
static bool installed_color(PurpuraRgb *out)
{
    g_autofree char *path = g_build_filename(quickshell_dir, "Config.js", NULL);
    g_autofree char *text = NULL;
    if (!g_file_get_contents(path, &text, NULL, NULL)) return false;
    for (char *line = text; line && *line;) {
        char *next = strchr(line, '\n');
        if (next) *next++ = '\0';
        const char *p = line;
        while (*p == ' ' || *p == '\t') p++;
        if (g_str_has_prefix(p, "var fgcolor")) {
            const char *hash = strchr(p, '#');
            if (hash && purpura_parse_hex(hash, out)) return true;
        }
        line = next;
    }
    return false;
}

/* The color to serve, and how long a change to it should take. */
static PurpuraRgb wanted_color(int *fade)
{
    PurpuraRgb color = { 0x96, 0x00, 0xfa };
    g_autofree char *text = NULL;
    char hex[16];
    long ms;
    bool found = false;

    *fade = DEFAULT_FADE_MS;
    if (g_file_get_contents(settings_path, &text, NULL, NULL)) {
        if (json_string(text, "primary", hex, sizeof hex) && strlen(hex) == 7)
            found = purpura_parse_hex(hex, &color);
        if (json_number(text, "fadeMs", &ms))
            *fade = ms < 0 ? 0 : ms > MAX_FADE_MS ? MAX_FADE_MS : (int)ms;
    }
    if (!found) installed_color(&color);
    return color;
}

/* Whether notifications are muted: with no file yet, they aren't. */
static bool wanted_muted(void)
{
    g_autofree char *text = NULL;
    return g_file_get_contents(notifications_path, &text, NULL, NULL) && json_true(text, "muted");
}

/* ---------------- serving it ---------------- */

static GVariant *color_variant(PurpuraRgbF c)
{
    return g_variant_new("(ddd)", c.r, c.g, c.b);
}

static GVariant *banners_variant(void)
{
    return g_variant_new_boolean(!notifications_muted);
}

static void emit_setting(const char *ns, const char *key, GVariant *value)
{
    g_autoptr(GError) error = NULL;
    g_autoptr(GVariant) change = g_variant_ref_sink(g_variant_new("(ssv)", ns, key, value));
    if (!bus) return;
    if (!g_dbus_connection_emit_signal(bus, NULL, OBJECT_PATH, INTERFACE, "SettingChanged", change, &error))
        g_warning("purpura-themed: couldn't send %s: %s", key, error->message);
}

static void emit_shown(void)
{
    emit_setting(NAMESPACE, KEY, color_variant(shown));
}

static gboolean next_frame(gpointer data)
{
    (void)data;
    const double t = fade_ms > 0 ? (double)(g_get_monotonic_time() - fade_start) / (fade_ms * 1000.0) : 1.0;
    if (t >= 1.0) {
        shown = purpura_to_float(fade_to);
        emit_shown();
        frame_source = 0;
        return G_SOURCE_REMOVE;
    }
    shown = purpura_mix_oklab(fade_from, purpura_to_float(fade_to), purpura_ease(t));
    emit_shown();
    return G_SOURCE_CONTINUE;
}

static void fade_towards(PurpuraRgb color, int ms)
{
    if (purpura_rgb_equal(color, fade_to)) return;
    fade_from = shown;
    fade_to = color;
    fade_ms = ms;
    fade_start = g_get_monotonic_time();
    if (!frame_source) {
        /* The first frame now, so the fade starts when the shell's does. */
        if (next_frame(NULL) == G_SOURCE_CONTINUE)
            frame_source = g_timeout_add(FRAME_MS, next_frame, NULL);
    }
}

static gboolean reload_settings(gpointer data)
{
    (void)data;
    int ms;
    const PurpuraRgb color = wanted_color(&ms);
    const bool muted = wanted_muted();
    reload_source = 0;
    fade_towards(color, ms);
    if (muted != notifications_muted) {
        notifications_muted = muted;
        emit_setting(NOTIFICATIONS_NAMESPACE, NOTIFICATIONS_KEY, banners_variant());
    }
    return G_SOURCE_REMOVE;
}

/* The folder's watched, not the file: an editor or a rename-over replaces
 * the file, which a watch on the file itself can lose track of. Read a beat
 * later, once a write's done. */
static void on_folder_changed(GFileMonitor *monitor, GFile *file, GFile *other, GFileMonitorEvent event, gpointer data)
{
    (void)monitor, (void)event, (void)data;
    static const char *const watched[] = { "themesettings.json", "Config.js", "notificationsettings.json", NULL };
    g_autofree char *name = g_file_get_basename(file);
    g_autofree char *other_name = other ? g_file_get_basename(other) : NULL;
    if (!g_strv_contains(watched, name) && !(other_name && g_strv_contains(watched, other_name))) return;
    if (reload_source) g_source_remove(reload_source);
    reload_source = g_timeout_add(40, reload_settings, NULL);
}

static bool namespace_matches(const char *pattern, const char *ns)
{
    const size_t n = strlen(pattern);
    if (n == 0) return true;
    if (pattern[n - 1] == '*') return strncmp(pattern, ns, n - 1) == 0;
    return strcmp(pattern, ns) == 0;
}

static void add_namespace(GVariantBuilder *all, const char *ns, const char *key, GVariant *value)
{
    GVariantBuilder keys;
    g_variant_builder_init(&keys, G_VARIANT_TYPE("a{sv}"));
    g_variant_builder_add(&keys, "{sv}", key, value);
    g_variant_builder_add(all, "{sa{sv}}", ns, &keys);
}

static void on_method_call(GDBusConnection *connection, const char *sender, const char *path, const char *interface,
                           const char *method, GVariant *parameters, GDBusMethodInvocation *invocation, gpointer data)
{
    (void)connection, (void)sender, (void)path, (void)interface, (void)data;

    if (strcmp(method, "Read") == 0) {
        const char *ns, *key;
        g_variant_get(parameters, "(&s&s)", &ns, &key);
        if (strcmp(ns, NAMESPACE) == 0 && strcmp(key, KEY) == 0)
            g_dbus_method_invocation_return_value(invocation, g_variant_new("(v)", color_variant(shown)));
        else if (strcmp(ns, NOTIFICATIONS_NAMESPACE) == 0 && strcmp(key, NOTIFICATIONS_KEY) == 0)
            g_dbus_method_invocation_return_value(invocation, g_variant_new("(v)", banners_variant()));
        else
            g_dbus_method_invocation_return_dbus_error(invocation, "org.freedesktop.portal.Error.NotFound",
                                                       "Requested setting not found");
        return;
    }

    if (strcmp(method, "ReadAll") == 0) {
        g_autoptr(GVariantIter) patterns = NULL;
        const char *pattern;
        bool color = false, notifications = false;
        GVariantBuilder all;

        g_variant_get(parameters, "(as)", &patterns);
        if (g_variant_iter_n_children(patterns) == 0) color = notifications = true;
        while (g_variant_iter_loop(patterns, "&s", &pattern)) {
            if (namespace_matches(pattern, NAMESPACE)) color = true;
            if (namespace_matches(pattern, NOTIFICATIONS_NAMESPACE)) notifications = true;
        }

        g_variant_builder_init(&all, G_VARIANT_TYPE("a{sa{sv}}"));
        if (color) add_namespace(&all, NAMESPACE, KEY, color_variant(shown));
        if (notifications) add_namespace(&all, NOTIFICATIONS_NAMESPACE, NOTIFICATIONS_KEY, banners_variant());
        g_dbus_method_invocation_return_value(invocation, g_variant_new("(a{sa{sv}})", &all));
        return;
    }

    g_dbus_method_invocation_return_dbus_error(invocation, "org.freedesktop.DBus.Error.UnknownMethod", method);
}

static GVariant *on_get_property(GDBusConnection *connection, const char *sender, const char *path,
                                 const char *interface, const char *property, GError **error, gpointer data)
{
    (void)connection, (void)sender, (void)path, (void)interface, (void)error, (void)data;
    if (strcmp(property, "version") == 0) return g_variant_new_uint32(2);
    return NULL;
}

static const GDBusInterfaceVTable vtable = { on_method_call, on_get_property, NULL, { 0 } };

static void on_bus_acquired(GDBusConnection *connection, const char *name, gpointer data)
{
    (void)name, (void)data;
    g_autoptr(GError) error = NULL;
    g_autoptr(GDBusNodeInfo) info = g_dbus_node_info_new_for_xml(introspection_xml, &error);
    bus = connection;
    if (!info || !g_dbus_connection_register_object(connection, OBJECT_PATH, info->interfaces[0], &vtable, NULL,
                                                    NULL, &error)) {
        g_printerr("purpura-themed: %s\n", error->message);
        g_main_loop_quit(loop);
    }
}

static void on_name_lost(GDBusConnection *connection, const char *name, gpointer data)
{
    (void)connection, (void)data;
    /* Another one is running already (or the bus went away). */
    g_printerr("purpura-themed: couldn't own %s - is another one running?\n", name);
    g_main_loop_quit(loop);
}

int main(int argc, char **argv)
{
    int ms;
    quickshell_dir = g_build_filename(g_get_home_dir(), ".config", "quickshell", NULL);
    settings_path = g_build_filename(quickshell_dir, "themesettings.json", NULL);
    notifications_path = g_build_filename(quickshell_dir, "notificationsettings.json", NULL);

    fade_to = wanted_color(&ms);
    fade_ms = ms;
    shown = purpura_to_float(fade_to);
    notifications_muted = wanted_muted();

    if (argc > 1 && strcmp(argv[1], "--print") == 0) {
        printf("#%02x%02x%02x\n", fade_to.r, fade_to.g, fade_to.b);
        return 0;
    }

    g_autoptr(GFile) folder = g_file_new_for_path(quickshell_dir);
    g_autoptr(GError) error = NULL;
    g_autoptr(GFileMonitor) monitor = g_file_monitor_directory(folder, G_FILE_MONITOR_WATCH_MOVES, NULL, &error);
    if (monitor)
        g_signal_connect(monitor, "changed", G_CALLBACK(on_folder_changed), NULL);
    else
        g_printerr("purpura-themed: can't watch %s (%s) - apps won't follow changes\n", quickshell_dir,
                   error->message);

    loop = g_main_loop_new(NULL, FALSE);
    const guint owner = g_bus_own_name(G_BUS_TYPE_SESSION, BUS_NAME, G_BUS_NAME_OWNER_FLAGS_DO_NOT_QUEUE,
                                       on_bus_acquired, NULL, on_name_lost, NULL, NULL);
    g_main_loop_run(loop);
    g_bus_unown_name(owner);
    return 1;
}
