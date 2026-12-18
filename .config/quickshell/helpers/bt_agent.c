// bt_agent: Bluetooth pairing for Settings > Connections
// (components/settings/BluetoothAgent.qml).
//
// BlueZ only pairs a device that wants a code checked - a phone showing a
// six-digit number, a keyboard you type one on, an old headset's PIN - when
// something answers its questions: a pairing agent (org.bluez.Agent1). There's
// none in a bare Hyprland session, and Quickshell doesn't bring one, so a pair
// started from the shell simply failed. This is that agent. It registers itself
// with BlueZ (as the default one, so a phone pairing with this computer asks
// here too) and hands each question to the shell as a line of JSON on stdout,
// waiting for the answer on stdin. It also does the pairing itself - asked from
// the same D-Bus connection, BlueZ asks this agent rather than any other - and
// then trusts the device (so it can come back by itself) and connects it.
//
// stdin, a command a line:
//   pair ADAPTER ADDRESS     pair, trust and connect, e.g. pair hci0 AA:BB:...
//   cancel ADAPTER ADDRESS   give up a pairing under way
//   reply ID VALUE           answer question ID: yes/no, or the PIN/passkey
//   reject ID                turn question ID down
// stdout, an event a line - {"event": ...} with:
//   ready                    registered with BlueZ, questions come here now
//   gone                     BlueZ went away (until it's back: ready again)
//   request    id type device address name [passkey] [uuid]
//              type: confirm (does it show this passkey?), authorize (may it
//              pair?), service (may it use this profile?), pin, passkey
//   display    type (pin/passkey) device address name code [entered]
//   cancel                   BlueZ took back every question asked
//   paired / connected       address
//   failed     stage (pair/connect) address error message
//
// Quits when stdin closes - when the shell stops it - taking itself off
// BlueZ's agents again. GDBus, from GLib.
//
// usage: bt_agent
#include <ctype.h>
#include <errno.h>
#include <gio/gio.h>
#include <glib-unix.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define AGENT_PATH "/org/purpura/bluetooth_agent"
// Long enough for someone to read a code and type it on a keyboard: BlueZ
// gives up on its own before this.
#define PAIR_TIMEOUT_MS 120000
#define CONNECT_TIMEOUT_MS 60000

static const char agent_xml[] =
    "<node>"
    "  <interface name='org.bluez.Agent1'>"
    "    <method name='Release'/>"
    "    <method name='RequestPinCode'>"
    "      <arg type='o' direction='in'/><arg type='s' direction='out'/>"
    "    </method>"
    "    <method name='DisplayPinCode'>"
    "      <arg type='o' direction='in'/><arg type='s' direction='in'/>"
    "    </method>"
    "    <method name='RequestPasskey'>"
    "      <arg type='o' direction='in'/><arg type='u' direction='out'/>"
    "    </method>"
    "    <method name='DisplayPasskey'>"
    "      <arg type='o' direction='in'/><arg type='u' direction='in'/><arg type='q' direction='in'/>"
    "    </method>"
    "    <method name='RequestConfirmation'>"
    "      <arg type='o' direction='in'/><arg type='u' direction='in'/>"
    "    </method>"
    "    <method name='RequestAuthorization'>"
    "      <arg type='o' direction='in'/>"
    "    </method>"
    "    <method name='AuthorizeService'>"
    "      <arg type='o' direction='in'/><arg type='s' direction='in'/>"
    "    </method>"
    "    <method name='Cancel'/>"
    "  </interface>"
    "</node>";

static GDBusConnection *bus;
static GMainLoop *loop;
// BlueZ's unique name while it's there: only it may ask questions.
static char *bluez_owner;
static gboolean registered;

// A question waiting on the shell's answer.
struct request {
    guint id;
    char *type;
    char *device;
    GDBusMethodInvocation *invocation;
};

static GList *requests;
static guint next_id = 1;

// ---------------- output ----------------
static void json_string(GString *out, const char *s) {
    g_string_append_c(out, '"');
    for (const unsigned char *p = (const unsigned char *)(s ? s : ""); *p; p++) {
        if (*p == '"' || *p == '\\')
            g_string_append_printf(out, "\\%c", *p);
        else if (*p < 0x20)
            g_string_append_printf(out, "\\u%04x", *p);
        else
            g_string_append_c(out, (char)*p);
    }
    g_string_append_c(out, '"');
}

// One event: "key", "value" string pairs, then NULL. A key starting with '#'
// is a number, the value its text.
static void emit(const char *event, ...) {
    GString *out = g_string_new("{\"event\":");
    json_string(out, event);
    va_list args;
    va_start(args, event);
    const char *key;
    while ((key = va_arg(args, const char *)) != NULL) {
        const char *value = va_arg(args, const char *);
        gboolean number = key[0] == '#';
        g_string_append_c(out, ',');
        json_string(out, number ? key + 1 : key);
        g_string_append_c(out, ':');
        if (number)
            g_string_append(out, value);
        else
            json_string(out, value);
    }
    va_end(args);
    g_string_append(out, "}\n");
    fputs(out->str, stdout);
    fflush(stdout);
    g_string_free(out, TRUE);
}

// ---------------- devices ----------------
// "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF" -> "AA:BB:CC:DD:EE:FF".
static char *address_of(const char *path) {
    const char *dev = path ? strstr(path, "/dev_") : NULL;
    if (!dev)
        return g_strdup("");
    char *address = g_strdup(dev + 5);
    char *slash = strchr(address, '/');
    if (slash)
        *slash = '\0';
    for (char *p = address; *p; p++) {
        if (*p == '_')
            *p = ':';
    }
    return address;
}

// What the device's called - its alias, which BlueZ falls back to the
// address for.
static char *name_of(const char *path) {
    GVariant *result = g_dbus_connection_call_sync(
        bus, "org.bluez", path, "org.freedesktop.DBus.Properties", "Get",
        g_variant_new("(ss)", "org.bluez.Device1", "Alias"), G_VARIANT_TYPE("(v)"),
        G_DBUS_CALL_FLAGS_NONE, 2000, NULL, NULL);
    if (!result)
        return address_of(path);
    GVariant *value = NULL;
    g_variant_get(result, "(v)", &value);
    char *name = g_variant_is_of_type(value, G_VARIANT_TYPE_STRING) ? g_variant_dup_string(value, NULL) : address_of(path);
    g_variant_unref(value);
    g_variant_unref(result);
    return name;
}

// "hci0" and "AA:BB:CC:DD:EE:FF" (either case) -> BlueZ's object path, or NULL
// for anything that isn't one.
static char *device_path(const char *adapter, const char *address) {
    if (!adapter || !address || strncmp(adapter, "hci", 3) != 0 || !adapter[3])
        return NULL;
    for (const char *p = adapter + 3; *p; p++) {
        if (!isdigit((unsigned char)*p))
            return NULL;
    }
    if (strlen(address) != 17)
        return NULL;
    char dev[18];
    for (int i = 0; i < 17; i++) {
        char c = address[i];
        if (i % 3 == 2) {
            if (c != ':')
                return NULL;
            dev[i] = '_';
        } else {
            if (!isxdigit((unsigned char)c))
                return NULL;
            dev[i] = (char)toupper((unsigned char)c);
        }
    }
    dev[17] = '\0';
    return g_strdup_printf("/org/bluez/%s/dev_%s", adapter, dev);
}

// ---------------- questions ----------------
static void free_request(struct request *r) {
    g_free(r->type);
    g_free(r->device);
    g_free(r);
}

static void ask(GDBusMethodInvocation *invocation, const char *type, const char *device, const char *passkey, const char *uuid) {
    struct request *r = g_new0(struct request, 1);
    r->id = next_id++;
    r->type = g_strdup(type);
    r->device = g_strdup(device);
    r->invocation = invocation;
    requests = g_list_append(requests, r);

    char id[16];
    snprintf(id, sizeof id, "%u", r->id);
    char *address = address_of(device);
    char *name = name_of(device);
    if (passkey)
        emit("request", "#id", id, "type", type, "device", device, "address", address, "name", name, "passkey", passkey, NULL);
    else if (uuid)
        emit("request", "#id", id, "type", type, "device", device, "address", address, "name", name, "uuid", uuid, NULL);
    else
        emit("request", "#id", id, "type", type, "device", device, "address", address, "name", name, NULL);
    g_free(address);
    g_free(name);
}

static struct request *take_request(guint id) {
    for (GList *l = requests; l; l = l->next) {
        struct request *r = l->data;
        if (r->id == id) {
            requests = g_list_delete_link(requests, l);
            return r;
        }
    }
    return NULL;
}

static void refuse(struct request *r, const char *error, const char *message) {
    g_dbus_method_invocation_return_dbus_error(r->invocation, error, message);
    free_request(r);
}

// Every question still open turned down - BlueZ cancelled them, or went away.
static void refuse_all(const char *device) {
    for (GList *l = requests; l;) {
        GList *next = l->next;
        struct request *r = l->data;
        if (!device || g_strcmp0(r->device, device) == 0) {
            requests = g_list_delete_link(requests, l);
            refuse(r, "org.bluez.Error.Canceled", "Canceled");
        }
        l = next;
    }
}

static void answer(guint id, const char *value) {
    struct request *r = take_request(id);
    if (!r)
        return;
    if (!value) {
        refuse(r, "org.bluez.Error.Rejected", "Rejected");
        return;
    }
    if (strcmp(r->type, "pin") == 0) {
        // BlueZ takes 1 - 16 characters.
        size_t length = strlen(value);
        if (length == 0 || length > 16) {
            refuse(r, "org.bluez.Error.Rejected", "Bad PIN");
            return;
        }
        g_dbus_method_invocation_return_value(r->invocation, g_variant_new("(s)", value));
    } else if (strcmp(r->type, "passkey") == 0) {
        char *end = NULL;
        errno = 0;
        unsigned long passkey = strtoul(value, &end, 10);
        if (errno || !end || end == value || *end || passkey > 999999) {
            refuse(r, "org.bluez.Error.Rejected", "Bad passkey");
            return;
        }
        g_dbus_method_invocation_return_value(r->invocation, g_variant_new("(u)", (guint32)passkey));
    } else if (strcmp(value, "yes") == 0) {
        g_dbus_method_invocation_return_value(r->invocation, NULL);
    } else {
        refuse(r, "org.bluez.Error.Rejected", "Rejected");
        return;
    }
    free_request(r);
}

static void agent_method(GDBusConnection *connection, const char *sender, const char *path, const char *interface,
                         const char *method, GVariant *parameters, GDBusMethodInvocation *invocation, gpointer data) {
    (void)connection;
    (void)path;
    (void)interface;
    (void)data;
    // Only BlueZ itself asks.
    if (!bluez_owner || g_strcmp0(sender, bluez_owner) != 0) {
        g_dbus_method_invocation_return_dbus_error(invocation, "org.bluez.Error.Rejected", "Not BlueZ");
        return;
    }

    if (strcmp(method, "Release") == 0) {
        registered = FALSE;
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method, "Cancel") == 0) {
        refuse_all(NULL);
        emit("cancel", NULL);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else if (strcmp(method, "RequestPinCode") == 0 || strcmp(method, "RequestPasskey") == 0
               || strcmp(method, "RequestAuthorization") == 0) {
        const char *device;
        g_variant_get(parameters, "(&o)", &device);
        ask(invocation, strcmp(method, "RequestPinCode") == 0 ? "pin" : strcmp(method, "RequestPasskey") == 0 ? "passkey" : "authorize",
            device, NULL, NULL);
    } else if (strcmp(method, "RequestConfirmation") == 0) {
        const char *device;
        guint32 passkey;
        g_variant_get(parameters, "(&ou)", &device, &passkey);
        char code[8];
        snprintf(code, sizeof code, "%06u", passkey);
        ask(invocation, "confirm", device, code, NULL);
    } else if (strcmp(method, "AuthorizeService") == 0) {
        const char *device, *uuid;
        g_variant_get(parameters, "(&o&s)", &device, &uuid);
        ask(invocation, "service", device, NULL, uuid);
    } else if (strcmp(method, "DisplayPinCode") == 0 || strcmp(method, "DisplayPasskey") == 0) {
        // Nothing to answer: the code's typed on the device.
        const char *device;
        char code[20], entered[8] = "0";
        gboolean pin = strcmp(method, "DisplayPinCode") == 0;
        if (pin) {
            const char *pin;
            g_variant_get(parameters, "(&o&s)", &device, &pin);
            g_strlcpy(code, pin, sizeof code);
        } else {
            guint32 passkey;
            guint16 typed;
            g_variant_get(parameters, "(&ouq)", &device, &passkey, &typed);
            snprintf(code, sizeof code, "%06u", passkey);
            snprintf(entered, sizeof entered, "%u", typed);
        }
        char *address = address_of(device);
        char *name = name_of(device);
        emit("display", "type", pin ? "pin" : "passkey", "device", device,
             "address", address, "name", name, "code", code, "#entered", entered, NULL);
        g_free(address);
        g_free(name);
        g_dbus_method_invocation_return_value(invocation, NULL);
    } else {
        g_dbus_method_invocation_return_dbus_error(invocation, "org.freedesktop.DBus.Error.UnknownMethod", method);
    }
}

static const GDBusInterfaceVTable agent_vtable = { agent_method, NULL, NULL, { 0 } };

// ---------------- registering with BlueZ ----------------
static void on_default_agent(GObject *source, GAsyncResult *result, gpointer data) {
    (void)data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply)
        g_variant_unref(reply);
    // Not the default only costs questions from pairings started elsewhere.
    if (error) {
        fprintf(stderr, "bt_agent: couldn't become the default agent: %s\n", error->message);
        g_error_free(error);
    }
    emit("ready", NULL);
}

static void on_registered(GObject *source, GAsyncResult *result, gpointer data) {
    (void)data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply)
        g_variant_unref(reply);
    if (error) {
        char *remote = g_dbus_error_get_remote_error(error);
        gboolean already = g_strcmp0(remote, "org.bluez.Error.AlreadyExists") == 0;
        g_free(remote);
        if (!already) {
            fprintf(stderr, "bt_agent: couldn't register with BlueZ: %s\n", error->message);
            g_error_free(error);
            return;
        }
        g_error_free(error);
    }
    registered = TRUE;
    // KeyboardDisplay: a code can be both shown and typed here, so BlueZ picks
    // whatever the device on the other end can do too.
    g_dbus_connection_call(bus, "org.bluez", "/org/bluez", "org.bluez.AgentManager1", "RequestDefaultAgent",
                           g_variant_new("(o)", AGENT_PATH), NULL, G_DBUS_CALL_FLAGS_NONE, 5000, NULL,
                           on_default_agent, NULL);
}

static void bluez_appeared(GDBusConnection *connection, const char *name, const char *owner, gpointer data) {
    (void)connection;
    (void)name;
    (void)data;
    g_free(bluez_owner);
    bluez_owner = g_strdup(owner);
    g_dbus_connection_call(bus, "org.bluez", "/org/bluez", "org.bluez.AgentManager1", "RegisterAgent",
                           g_variant_new("(os)", AGENT_PATH, "KeyboardDisplay"), NULL, G_DBUS_CALL_FLAGS_NONE,
                           5000, NULL, on_registered, NULL);
}

static void bluez_vanished(GDBusConnection *connection, const char *name, gpointer data) {
    (void)connection;
    (void)name;
    (void)data;
    gboolean was = bluez_owner != NULL;
    g_free(bluez_owner);
    bluez_owner = NULL;
    registered = FALSE;
    refuse_all(NULL);
    if (was)
        emit("gone", NULL);
}

// ---------------- pairing ----------------
struct job {
    char *path;
    char *address;
};

static void free_job(struct job *j) {
    g_free(j->path);
    g_free(j->address);
    g_free(j);
}

static void fail(const char *stage, struct job *j, GError *error) {
    char *remote = g_dbus_error_get_remote_error(error);
    g_dbus_error_strip_remote_error(error);
    emit("failed", "stage", stage, "address", j->address, "error", remote ? remote : "", "message", error->message, NULL);
    g_free(remote);
}

static void on_connected(GObject *source, GAsyncResult *result, gpointer data) {
    struct job *j = data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply) {
        g_variant_unref(reply);
        emit("connected", "address", j->address, NULL);
    } else {
        fail("connect", j, error);
        g_error_free(error);
    }
    free_job(j);
}

static void on_paired(GObject *source, GAsyncResult *result, gpointer data) {
    struct job *j = data;
    GError *error = NULL;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    if (reply)
        g_variant_unref(reply);
    if (error) {
        char *remote = g_dbus_error_get_remote_error(error);
        gboolean already = g_strcmp0(remote, "org.bluez.Error.AlreadyExists") == 0;
        g_free(remote);
        if (!already) {
            fail("pair", j, error);
            g_error_free(error);
            refuse_all(j->path);
            free_job(j);
            return;
        }
        g_error_free(error);
    }
    emit("paired", "address", j->address, NULL);

    // Trusted, so it can connect again by itself without asking.
    g_dbus_connection_call(bus, "org.bluez", j->path, "org.freedesktop.DBus.Properties", "Set",
                           g_variant_new("(ssv)", "org.bluez.Device1", "Trusted", g_variant_new_boolean(TRUE)),
                           NULL, G_DBUS_CALL_FLAGS_NONE, 5000, NULL, NULL, NULL);
    g_dbus_connection_call(bus, "org.bluez", j->path, "org.bluez.Device1", "Connect", NULL, NULL,
                           G_DBUS_CALL_FLAGS_NONE, CONNECT_TIMEOUT_MS, NULL, on_connected, j);
}

static void pair(const char *adapter, const char *address) {
    char *path = device_path(adapter, address);
    if (!path) {
        emit("failed", "stage", "pair", "address", address ? address : "", "error", "org.bluez.Error.InvalidArguments",
             "message", "Not a Bluetooth address", NULL);
        return;
    }
    struct job *j = g_new0(struct job, 1);
    j->path = path;
    j->address = address_of(path);
    emit("pairing", "address", j->address, NULL);
    g_dbus_connection_call(bus, "org.bluez", j->path, "org.bluez.Device1", "Pair", NULL, NULL,
                           G_DBUS_CALL_FLAGS_NONE, PAIR_TIMEOUT_MS, NULL, on_paired, j);
}

static void cancel(const char *adapter, const char *address) {
    char *path = device_path(adapter, address);
    if (!path)
        return;
    refuse_all(path);
    g_dbus_connection_call(bus, "org.bluez", path, "org.bluez.Device1", "CancelPairing", NULL, NULL,
                           G_DBUS_CALL_FLAGS_NONE, 5000, NULL, NULL, NULL);
    g_free(path);
}

// ---------------- stdin ----------------
static void command(char *line) {
    char *rest = strchr(line, ' ');
    if (rest)
        *rest++ = '\0';
    if (strcmp(line, "pair") == 0 || strcmp(line, "cancel") == 0) {
        char *address = rest ? strchr(rest, ' ') : NULL;
        if (!address)
            return;
        *address++ = '\0';
        if (strcmp(line, "pair") == 0)
            pair(rest, address);
        else
            cancel(rest, address);
    } else if (strcmp(line, "reply") == 0 || strcmp(line, "reject") == 0) {
        if (!rest)
            return;
        // The PIN is the rest of the line, spaces and all.
        char *value = strchr(rest, ' ');
        if (value)
            *value++ = '\0';
        guint id = (guint)strtoul(rest, NULL, 10);
        answer(id, strcmp(line, "reply") == 0 ? (value ? value : "") : NULL);
    }
}

static GString *pending_input;

static gboolean on_stdin(gint fd, GIOCondition condition, gpointer data) {
    (void)condition;
    (void)data;
    char buffer[1024];
    ssize_t n = read(fd, buffer, sizeof buffer);
    if (n < 0 && (errno == EINTR || errno == EAGAIN))
        return G_SOURCE_CONTINUE;
    if (n <= 0) {
        g_main_loop_quit(loop);
        return G_SOURCE_REMOVE;
    }
    g_string_append_len(pending_input, buffer, n);
    char *newline;
    while ((newline = memchr(pending_input->str, '\n', pending_input->len)) != NULL) {
        size_t length = (size_t)(newline - pending_input->str);
        char *line = g_strndup(pending_input->str, length);
        g_string_erase(pending_input, 0, (gssize)length + 1);
        g_strchomp(line);
        command(line);
        g_free(line);
    }
    return G_SOURCE_CONTINUE;
}

static gboolean on_signal(gpointer data) {
    (void)data;
    g_main_loop_quit(loop);
    return G_SOURCE_REMOVE;
}

int main(void) {
    GError *error = NULL;
    bus = g_bus_get_sync(G_BUS_TYPE_SYSTEM, NULL, &error);
    if (!bus) {
        fprintf(stderr, "bt_agent: no system bus: %s\n", error->message);
        return 1;
    }

    GDBusNodeInfo *info = g_dbus_node_info_new_for_xml(agent_xml, &error);
    if (!info || !g_dbus_connection_register_object(bus, AGENT_PATH, info->interfaces[0], &agent_vtable, NULL, NULL, &error)) {
        fprintf(stderr, "bt_agent: couldn't set up the agent: %s\n", error ? error->message : "?");
        return 1;
    }

    loop = g_main_loop_new(NULL, FALSE);
    pending_input = g_string_new(NULL);
    g_unix_fd_add(STDIN_FILENO, G_IO_IN | G_IO_HUP | G_IO_ERR, on_stdin, NULL);
    g_unix_signal_add(SIGTERM, on_signal, NULL);
    g_unix_signal_add(SIGINT, on_signal, NULL);
    g_unix_signal_add(SIGHUP, on_signal, NULL);
    guint watch = g_bus_watch_name_on_connection(bus, "org.bluez", G_BUS_NAME_WATCHER_FLAGS_NONE, bluez_appeared,
                                                 bluez_vanished, NULL, NULL);

    g_main_loop_run(loop);

    g_bus_unwatch_name(watch);
    refuse_all(NULL);
    if (registered) {
        GVariant *reply = g_dbus_connection_call_sync(bus, "org.bluez", "/org/bluez", "org.bluez.AgentManager1",
                                                      "UnregisterAgent", g_variant_new("(o)", AGENT_PATH), NULL,
                                                      G_DBUS_CALL_FLAGS_NONE, 2000, NULL, NULL);
        if (reply)
            g_variant_unref(reply);
    }
    g_dbus_connection_flush_sync(bus, NULL, NULL);
    g_dbus_node_info_unref(info);
    return 0;
}
