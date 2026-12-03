/*
 * The GTK 3 side of the live accent color: a GTK module (gtk-modules in
 * ~/.config/gtk-3.0/settings.ini) that recolors purpura's GTK 3 colors in
 * every running GTK 3 app as the shell's highlight color changes, and fades
 * them along with it.
 *
 * The colors are the @define-color lines of ~/.config/gtk-3.0/colors.css and
 * gtk.css, as purpura.sh installed them. This takes those, moves every
 * highlight shade in them from the color they're in to the current one
 * (purpura_recolor - the same move purpura.sh makes when it installs a color)
 * and lays the result over the installed ones, a style provider above the
 * user's own CSS. The current color comes from purpura-themed, which sends it
 * about 30 times a second while it fades; the installed files are reread
 * whenever they change (purpura.sh --recolor-live rewrites them a few seconds
 * after the last change of color).
 *
 * Like KDE's colorreload-gtk-module, which reloads colors.css when it
 * changes, this sits above it, so the two can be listed together.
 */

/* Loaded into every GTK 3 app - Steam's and other bundled runtimes' too,
 * whose GLib can be years older than the one this is built against, and a
 * symbol missing from it stops the app from starting at all. So nothing
 * newer than GLib 2.32 (the oldest Steam runtime's), not even what newer
 * headers turn a call into: without this, g_string_free(s, FALSE) becomes
 * GLib 2.76's g_string_free_and_steal(). */
#define GLIB_VERSION_MIN_REQUIRED GLIB_VERSION_2_32
#define GLIB_VERSION_MAX_ALLOWED GLIB_VERSION_2_32

#include <gio/gio.h>
#include <gtk/gtk.h>
#include <string.h>

#include "purpura-recolor.h"

#define BUS_NAME "org.freedesktop.impl.portal.desktop.purpura"
#define OBJECT_PATH "/org/freedesktop/portal/desktop"
#define INTERFACE "org.freedesktop.impl.portal.Settings"
#define NAMESPACE "org.freedesktop.appearance"
#define KEY "accent-color"

/* Above the user's gtk.css (GTK_STYLE_PROVIDER_PRIORITY_USER) and KDE's
 * colorreload module (USER + 1). */
#define PRIORITY (GTK_STYLE_PROVIDER_PRIORITY_USER + 2)

static GDBusConnection *bus;
static GtkCssProvider *provider;
static GFileMonitor *folder_monitor;
static GRegex *hex_color;

/* The installed definitions, and the highlight they're written in. */
static char *installed_css;
static PurpuraRgb installed_color;
static bool have_installed;

/* The color now - unset until purpura-themed has answered. */
static PurpuraRgb current_color;
static bool have_current;

static guint reread_source;

/* ---------------- the installed colors ---------------- */

static char *gtk3_file(const char *name)
{
    return g_build_filename(g_get_user_config_dir(), "gtk-3.0", name, NULL);
}

/* Every @define-color line of a file, and the color a line named `key`
 * gives, if any. */
static void collect_definitions(const char *path, GString *out, const char *key, PurpuraRgb *found, bool *have)
{
    g_autofree char *text = NULL;
    if (!g_file_get_contents(path, &text, NULL, NULL)) return;
    g_auto(GStrv) lines = g_strsplit(text, "\n", -1);
    for (char **line = lines; *line; line++) {
        const char *p = *line;
        while (*p == ' ' || *p == '\t') p++;
        if (!g_str_has_prefix(p, "@define-color")) continue;
        g_string_append(out, p);
        g_string_append_c(out, '\n');
        if (key && !*have) {
            const char *name = p + strlen("@define-color");
            while (*name == ' ' || *name == '\t') name++;
            const size_t n = strlen(key);
            if (strncmp(name, key, n) == 0 && (name[n] == ' ' || name[n] == '\t')) {
                const char *hash = strchr(name + n, '#');
                if (hash && purpura_parse_hex(hash, found)) *have = true;
            }
        }
    }
}

static void read_installed(void)
{
    g_autofree char *colors = gtk3_file("colors.css");
    g_autofree char *gtk = gtk3_file("gtk.css");
    GString *css = g_string_new(NULL);
    bool have = false;
    PurpuraRgb color = { 0, 0, 0 };

    /* The highlight they're in: the selection color, which purpura's scheme
     * sets to the highlight itself - or gtk.css's accent_color. */
    collect_definitions(colors, css, "theme_selected_bg_color_breeze", &color, &have);
    collect_definitions(gtk, css, "accent_color", &color, &have);

    g_free(installed_css);
    installed_css = g_string_free(css, FALSE);
    installed_color = color;
    have_installed = have && purpura_can_recolor_from(color);
}

/* ---------------- recoloring ---------------- */

static gboolean replace_color(const GMatchInfo *match, GString *out, gpointer data)
{
    (void)data;
    g_autofree char *whole = g_match_info_fetch(match, 0);
    PurpuraRgb color;
    if (!purpura_parse_hex(whole, &color)) {
        g_string_append(out, whole);
        return FALSE;
    }
    const PurpuraRgb moved = purpura_recolor(color, installed_color, current_color);
    g_string_append_printf(out, "#%02x%02x%02x%s", moved.r, moved.g, moved.b, whole + 7);
    return FALSE;
}

static void apply(void)
{
    GdkScreen *screen = gdk_screen_get_default();
    g_autoptr(GError) error = NULL;
    if (!screen || !have_current || !have_installed || !installed_css) return;

    /* Nothing to lay over while the files are already in the color. */
    if (purpura_rgb_equal(current_color, installed_color)) {
        if (provider) {
            gtk_style_context_remove_provider_for_screen(screen, GTK_STYLE_PROVIDER(provider));
            /* Not g_clear_object(): GLib 2.34's (see the top). */
            g_object_unref(provider);
            provider = NULL;
        }
        return;
    }

    g_autofree char *css = g_regex_replace_eval(hex_color, installed_css, -1, 0, 0, replace_color, NULL, &error);
    if (!css) {
        g_warning("purpura-gtk3-module: %s", error->message);
        return;
    }
    if (!provider) {
        provider = gtk_css_provider_new();
        gtk_style_context_add_provider_for_screen(screen, GTK_STYLE_PROVIDER(provider), PRIORITY);
    }
    if (!gtk_css_provider_load_from_data(provider, css, -1, &error))
        g_warning("purpura-gtk3-module: %s", error->message);
}

/* ---------------- the color ---------------- */

static void take_color(GVariant *value)
{
    double r, g, b;
    if (!g_variant_is_of_type(value, G_VARIANT_TYPE("(ddd)"))) return;
    g_variant_get(value, "(ddd)", &r, &g, &b);
    const PurpuraRgb color = purpura_to_int(purpura_rgbf(r, g, b));
    if (have_current && purpura_rgb_equal(color, current_color)) return;
    current_color = color;
    have_current = true;
    apply();
}

static void on_setting_changed(GDBusConnection *connection, const char *sender, const char *path,
                               const char *interface, const char *signal, GVariant *parameters, gpointer data)
{
    (void)connection, (void)sender, (void)path, (void)interface, (void)signal, (void)data;
    const char *ns, *key;
    g_autoptr(GVariant) value = NULL;
    if (!g_variant_is_of_type(parameters, G_VARIANT_TYPE("(ssv)"))) return;
    g_variant_get(parameters, "(&s&sv)", &ns, &key, &value);
    if (strcmp(ns, NAMESPACE) == 0 && strcmp(key, KEY) == 0) take_color(value);
}

static void on_read(GObject *source, GAsyncResult *result, gpointer data)
{
    (void)data;
    g_autoptr(GError) error = NULL;
    g_autoptr(GVariant) reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    g_autoptr(GVariant) value = NULL;
    /* No purpura-themed: the installed colors stay as they are. */
    if (!reply) return;
    g_variant_get(reply, "(v)", &value);
    if (!have_current) take_color(value);
}

/* ---------------- the installed files changing ---------------- */

static gboolean reread(gpointer data)
{
    (void)data;
    reread_source = 0;
    read_installed();
    apply();
    return G_SOURCE_REMOVE;
}

static void on_folder_changed(GFileMonitor *monitor, GFile *file, GFile *other, GFileMonitorEvent event, gpointer data)
{
    (void)monitor, (void)event, (void)data;
    g_autofree char *name = g_file_get_basename(file);
    g_autofree char *other_name = other ? g_file_get_basename(other) : NULL;
    if (g_strcmp0(name, "colors.css") != 0 && g_strcmp0(name, "gtk.css") != 0 &&
        g_strcmp0(other_name, "colors.css") != 0 && g_strcmp0(other_name, "gtk.css") != 0)
        return;
    if (reread_source) g_source_remove(reread_source);
    reread_source = g_timeout_add(100, reread, NULL);
}

G_MODULE_EXPORT void gtk_module_init(gint *argc, gchar ***argv)
{
    (void)argc, (void)argv;
    g_autoptr(GError) error = NULL;

    hex_color = g_regex_new("#[0-9a-fA-F]{6}(?![0-9a-fA-F])", G_REGEX_OPTIMIZE, 0, NULL);
    read_installed();

    g_autofree char *folder_path = g_build_filename(g_get_user_config_dir(), "gtk-3.0", NULL);
    g_autoptr(GFile) folder = g_file_new_for_path(folder_path);
    folder_monitor = g_file_monitor_directory(folder, G_FILE_MONITOR_WATCH_MOVES, NULL, NULL);
    if (folder_monitor) g_signal_connect(folder_monitor, "changed", G_CALLBACK(on_folder_changed), NULL);

    bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &error);
    if (!bus) return;
    g_dbus_connection_signal_subscribe(bus, BUS_NAME, INTERFACE, "SettingChanged", OBJECT_PATH, NAMESPACE,
                                       G_DBUS_SIGNAL_FLAGS_NONE, on_setting_changed, NULL, NULL);
    /* Starts purpura-themed if it isn't running yet. */
    g_dbus_connection_call(bus, BUS_NAME, OBJECT_PATH, INTERFACE, "Read", g_variant_new("(ss)", NAMESPACE, KEY),
                           G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NONE, 2000, NULL, on_read, NULL);
}
