#!/usr/bin/env python3
"""The lights of Logitech devices, for the shell (components/common/DeviceLights.qml).

Two things, through Solaar's own library (logitech_receiver):

- the theme: every light zone in the accent. Written to the device at once,
  then handed to Solaar, which saves it - so what Solaar repaints as a device
  wakes or reconnects is the accent too. A zone keeps its
  effect when that effect has a color (Breathe, say); one without (Cycle, Wave)
  becomes Static, and a disabled one stays off.
- META held: a keyboard with per-key lighting lights the keys that have a
  shortcut, and no other. A keyboard with no per-key lighting turns the lighter
  shade, and so does everything else that's lit (a mouse, a headset) - not a
  zone that's off, or a mouse that's gone to sleep. Only on the devices:
  Solaar's told nothing, and letting go puts back what it was.

The shell writes what it wants on stdin, whole, a JSON object a line:
    {"theme": "#rrggbb" or null, "held": bool, "shade": "#rrggbb",
     "keys": {"<xkb keycode>": "#rrggbb"}, "passing": bool}
("passing" for a theme that's only being looked at, which Solaar isn't to save)
and gets a line back with the lit devices, whenever they've been looked up:
    {"devices": [{"name": ..., "kind": ..., "perKey": bool}]}

Exits with 3 when there's no Solaar to use. Closing stdin (the shell going away)
or SIGTERM ends it, with the lights put back first.
"""

import json
import logging
import os
import signal
import subprocess
import sys
import threading
import time

ZONE_FEATURES = {
    # feature: (its LED Control setting, its zones' settings, write function, suffix)
    0x8070: ("led_control", "led_zone_", 0x30, b""),
    0x8071: ("rgb_control", "rgb_zone_", 0x10, b"\x01"),
}
PER_KEY = 0x8081
STATIC = 0x01
RESCAN_S = 60
# How far apart Solaar's asked again to save a color it hasn't: it writes its
# file some 5 seconds after being asked, and does nothing about a device it
# hasn't got round to. `solaar config`, which takes seconds, is only run for
# the first few.
MAX_TRIES = 3
RETRY_S = 30
# How long a device has to answer. Solaar's own 4 seconds would have META's
# lights wait on a headset that's been switched off.
ANSWER_S = 1

# Each key's lights in 0x8081, by xkb keycode (evdev's + 8). They're numbered by
# HID usage: the usage - 3, and - 120 from Left Ctrl's 0xE0 on.
_ROWS = {
    1: (38, 56, 54, 40, 26, 41, 42, 43, 31, 44, 45, 46, 58, 57, 32, 33, 24, 27, 39, 28, 30, 55, 25, 53, 29, 52),  # A-Z
    27: (10, 11, 12, 13, 14, 15, 16, 17, 18, 19),  # 1-0
    37: (36, 9, 22, 23, 65, 20, 21, 34, 35),  # Enter Esc Backspace Tab Space - = [ ]
    48: (47, 48, 49, 59, 60, 61, 66),  # ; ' ` , . / Caps
    55: (67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 95, 96),  # F1-F12
    67: (107, 78, 127, 118, 110, 112, 119, 115, 117, 114, 113, 116, 111),  # Print ... the arrows
    80: (77, 106, 63, 82, 86, 104, 87, 88, 89, 83, 84, 85, 79, 80, 81, 90, 91),  # the numpad
    97: (94, 135),  # the ISO key, Menu
    104: (37, 50, 64, 133, 105, 62, 108, 134),  # the modifiers
}
LIGHTS = {code: (first + i,) for first, codes in _ROWS.items() for i, code in enumerate(codes)}
# One key, whose usage is another on ISO boards than on ANSI ones.
LIGHTS[51] = (46, 47)


def rgb(text):
    return int(text.lstrip("#"), 16)


def switched_off(error):
    """Whether that's a headset's dongle, which is there and answers pings with
    the headset off, saying it can't pass anything on (Logitech's own error)."""
    return getattr(error, "error", None) == 0x05


def dimmed(color, percent):
    return int.from_bytes(bytes(c * percent // 100 for c in color.to_bytes(3, "big")), "big")


def log(*what):
    print("solaar-lights:", *what, file=sys.stderr, flush=True)


# ---------------- Solaar's saved settings ----------------


def config_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(base, "solaar", "config.yaml")


_read = (None, None)  # the file as it was (its time and size), and what was in it


def yaml_loader():
    """PyYAML's safe loader, which Solaar's own types are known to, on libyaml
    where there is one: some 10 times as fast."""
    import yaml

    fast = getattr(yaml, "CSafeLoader", None)
    if fast is None:
        return yaml.SafeLoader
    return type("Loader", (fast,), {
        "yaml_constructors": {**fast.yaml_constructors, **yaml.SafeLoader.yaml_constructors},
        "yaml_multi_constructors": {**fast.yaml_multi_constructors, **yaml.SafeLoader.yaml_multi_constructors},
    })


def saved_devices():
    """What Solaar has saved, a dict per device - read, never written, and only
    again once it's changed: it takes a while, with META waited on. None when it
    can't be read."""
    global _read
    import yaml

    for _ in range(3):
        try:
            with open(config_path()) as f:
                stat = os.fstat(f.fileno())
                now = (stat.st_ino, stat.st_mtime_ns, stat.st_size)
                if _read[0] != now:
                    devices = [d for d in (yaml.load(f, yaml_loader()) or []) if isinstance(d, dict)]
                    _read = (now, devices)
                return _read[1]
        except FileNotFoundError:
            return []
        except Exception:
            # Solaar rewrites it in place: caught halfway.
            time.sleep(0.1)
    return None


# ---------------- a device ----------------


class Lights:
    """A device's lights. `device` is logitech_receiver's."""

    def __init__(self, device, hidpp20):
        self.device = device
        self.hidpp20 = hidpp20
        self.name = device.name
        self.serial = device.serial or ""
        self.unit = device.unitId or ""
        self.kind = str(device.kind)
        self.feature = next((f for f in ZONE_FEATURES if self.has(f)), None)
        effects = device.led_effects if self.feature else None
        self.zones = effects.zones if effects else []
        self.readable = bool(effects and effects.readable)
        self.keys = self.read_keys() if self.has(PER_KEY) else []
        self.held = False
        self.painted = None  # the theme last written here
        self.asked = (None, 0, 0)  # the theme Solaar was asked to save, how often, when
        self.checked = 0  # when lost() was last asked

    def has(self, feature):
        return self.hidpp20.SupportedFeature(feature) in self.device.features

    def request(self, feature, function, data=b""):
        """Whether the device took it; one that's busy is asked again."""
        for wait in (0.03, 0.06, 0.09, 0):
            try:
                return self.device.feature_request(self.hidpp20.SupportedFeature(feature), function, data) is not None
            except Exception as e:
                if switched_off(e):
                    return False
                if "BUSY" not in str(getattr(e, "error", "")).upper() and getattr(e, "error", None) != 0x08:
                    raise
                time.sleep(wait)
        return False

    def read_keys(self):
        bits = b""
        for page in range(3):
            reply = self.device.feature_request(self.hidpp20.SupportedFeature(PER_KEY), 0x00, 0x00, page)
            if not reply:
                return []
            bits += reply[2:]
        return [i for i in range(1, min(255, len(bits) * 8)) if bits[i // 8] >> i % 8 & 1]

    def saved(self, configs):
        """Solaar's saved settings for this one."""
        for c in configs or []:
            if self.serial and self.serial == c.get("_serial"):
                return c
        for c in configs or []:
            if self.name == c.get("_NAME") and (not self.unit or c.get("_unitId") in (None, self.unit)):
                return c
        return {}

    def setting_name(self, zone):
        return ZONE_FEATURES[self.feature][1] + str(int(zone.location))

    def controlled(self, saved):
        """Whether Solaar has the lights, rather than the device itself."""
        return bool(saved.get(ZONE_FEATURES[self.feature][0]))

    def effect(self, zone, saved, theme=None):
        """What a zone shows: what's saved, in the theme's color if there's one.
        None for one that's off, or not known."""
        old = saved.get(self.setting_name(zone))
        if old is None and theme is None:
            return None
        ident = int(getattr(old, "ID", STATIC) or 0) if old is not None else STATIC
        if ident == 0:
            return None
        if theme is None:
            return old
        fields = dict(getattr(old, "__dict__", {}))
        params = self.hidpp20.LEDEffects.get(ident, (None, {}))[1]
        if not any(str(p) == "color" for p in params) or not any(e.ID == ident for e in zone.effects):
            fields = {}
            ident = STATIC
        fields.update(ID=ident, color=theme)
        return self.hidpp20.LEDEffectSetting(**fields)

    def write_zone(self, zone, effect):
        command = zone.to_command(effect)
        if command is None:
            return False
        _, _, function, suffix = ZONE_FEATURES[self.feature]
        return self.request(self.feature, function, command + suffix)

    def resting(self, saved):
        """How bright Solaar has it, in percent: less than 100 once it's been
        left alone for a while, by the Dim in its settings. None when it's
        asleep, or playing another effect until it's used again."""
        if self.feature != 0x8071 or self.kind == "keyboard":
            return 100  # a keyboard's in use: META's on it
        feature = self.hidpp20.SupportedFeature(self.feature)
        try:
            mode = self.device.feature_request(feature, 0x80, b"\x00\x00\x00") or b""
            control = self.device.feature_request(feature, 0x50, b"\x00\x00\x00") or b""
        except Exception:
            return 100  # one that can't say
        if mode[1:2] == b"\x03":
            return None
        # Solaar has it watch for being used again, rather than for being left.
        if control[1:3] != b"\x03\x02":
            return 100
        idle = saved.get("rgb_idle_effect")
        ident = int(getattr(idle, "ID", 0) or 0)
        if ident == 0 or saved.get("_sensitive", {}).get("rgb_idle_effect") == "ignore":
            return 100
        return int(getattr(idle, "intensity", 50) or 50) if ident == 0x80 else None

    def claim(self):
        if self.feature == 0x8070:
            self.request(self.feature, 0x80, b"\x01")

    def lost(self, theme):
        """Whether a headset's no longer in the theme, by the colors it says its
        zones have: gone back to its own, as it does when it's switched off and
        on. Solaar sees to that itself, but not for one it takes to be off,
        which it saves nothing for either (a G733 switched on after Solaar)."""
        self.checked = time.monotonic()
        if self.feature != 0x8070 or not self.readable:
            return False
        for zone in self.zones:
            try:
                now = self.device.feature_request(self.hidpp20.SupportedFeature(self.feature), 0xE0, zone.index)
            except Exception as e:
                if not switched_off(e):
                    raise
                now = None
            if not now:
                return False  # off
            effect = zone.effects[now[1]].ID if now[1] < len(zone.effects) else None
            params = self.hidpp20.LEDEffects.get(effect, (None, {}))[1]
            if any(str(p) == "color" for p in params) and int.from_bytes(now[2:5], "big") != theme:
                return True
        return False

    def write_zones(self, saved, theme):
        self.claim()
        ok = True
        for zone in self.zones:
            effect = self.effect(zone, saved, theme)
            if effect is not None:
                ok = self.write_zone(zone, effect) and ok
        return ok

    # The per-key lights, {light: color}: all of them, shown at once by the
    # last request. Given up on at the first one that doesn't get through.
    def write_keys(self, colors):
        by_color = {}
        for light in self.keys:
            by_color.setdefault(colors.get(light, 0), []).append(light)
        for color, lights in by_color.items():
            for i in range(0, len(lights), 13):
                if not self.request(PER_KEY, 0x60, color.to_bytes(3, "big") + bytes(lights[i : i + 13])):
                    return False
        return self.request(PER_KEY, 0x70, b"\x00")

    def hold(self, saved, theme, keys, shade, again):
        """In the shade - `again` for another one while META's still held, as
        colors are swapped through. False when it didn't answer."""
        lit = again and self.held
        if self.feature and not self.controlled(saved):
            return True
        if self.kind == "keyboard" and self.keys:
            self.held = True
            colors = {light: color for code, color in keys.items() for light in LIGHTS.get(code, ())}
            return self.write_keys(colors)
        zones = self.zones
        if self.kind != "keyboard":
            if not lit and not self.device.ping():
                return False
            zones = [z for z in zones if self.effect(z, saved, theme) is not None]
            if zones and not lit and self.resting(saved) is None:
                return True
        if not zones:
            return True
        self.held = True
        if not lit:
            self.claim()
        return all(self.write_zone(z, self.hidpp20.LEDEffectSetting(ID=STATIC, color=shade)) for z in zones)

    def release(self, saved, theme):
        """Back to what's saved (in the theme's color): the keys painted in
        Solaar too, and the rest in their zone's color."""
        if self.feature and not self.controlled(saved):
            self.held = False
            return True
        if self.kind != "keyboard" and not self.device.ping():
            return False
        bright = self.resting(saved)
        zone = self.zones[0] if self.zones else None
        effect = self.effect(zone, saved, theme) if zone else None
        static = zone is None or (effect is not None and int(effect.ID) == STATIC)
        base = int(getattr(effect, "color", 0) or 0) if effect is not None else 0
        own = {}
        painted = saved.get("per-key-lighting")
        if isinstance(painted, dict) and saved.get("_sensitive", {}).get("per-key-lighting") != "ignore":
            own = {int(k): int(v) for k, v in painted.items() if isinstance(v, int) and v >= 0}
        frame = {light: own.get(light, base) for light in self.keys}
        ok = True
        if self.keys:
            ok = self.write_keys(frame)
        # A zone's effect goes over the per-key lights.
        for z in self.zones:
            e = self.effect(z, saved, theme)
            if e is None:
                if self.kind != "keyboard":
                    continue  # left alone by hold()
                e = self.hidpp20.LEDEffectSetting(ID=0)
            elif bright not in (None, 100) and getattr(e, "color", None) is not None:
                e = self.hidpp20.LEDEffectSetting(ID=STATIC, color=dimmed(int(e.color), bright))
            ok = self.write_zone(z, e) and ok
        if own and static:
            ok = self.write_keys(frame) and ok
        self.held = not ok
        return ok


def lights_of(device):
    """A device's lights: None while it's off, False when it has none."""
    from logitech_receiver import hidpp20

    try:
        if not device.ping():
            return None
        if device.protocol < 2.0:
            return False
        lights = Lights(device, hidpp20)
        if lights.feature == 0x8070:
            # All the above may be known from before, and the ping its dongle's.
            device.feature_request(hidpp20.SupportedFeature(0x8070), 0x00)
        return lights if lights.zones or lights.keys else False
    except Exception as e:
        if switched_off(e):
            return None
        log("skipped a device:", repr(e))
        return False


def find_devices():
    """What's connected, and what's to be closed when done with it."""
    from logitech_receiver import base, device, receiver

    devices, opened = [], []
    for info in base.receivers_and_devices():
        try:
            if info.isDevice:
                # A Centurion headset's lights are another kind altogether.
                if getattr(info, "centurion", False):
                    continue
                d = device.create_device(base, info)
                if d is not None:
                    devices.append(d)
                    opened.append(d)
            else:
                r = receiver.create_receiver(base, info)
                if r:
                    opened.append(r)
                    devices.extend(r)
        except Exception as e:
            log("skipped", info.path, repr(e))
    return devices, opened


# ---------------- having Solaar save it ----------------


SOLAAR = "io.github.pwr_solaar.solaar"


def ask_running(ids, name, value):
    """Has the running Solaar change a setting, as `solaar config` has it do -
    but without that rewriting Solaar's whole config first, from a copy that's
    missing what Solaar hasn't got round to writing. False when it isn't
    running."""
    import yaml
    from gi.repository import Gio, GLib

    said = yaml.dump(["config", ids[0], name, value], width=float("inf")).encode() + b"\0"
    call = GLib.Variant("(oaaya{sv})", ("/org/gtk/Application/CommandLine", [said], {}))
    try:
        Gio.bus_get_sync(Gio.BusType.SESSION).call_sync(
            SOLAAR, "/" + SOLAAR.replace(".", "/"), "org.gtk.Application", "CommandLine",
            call, GLib.VariantType("(i)"), Gio.DBusCallFlags.NO_AUTO_START, 5000)
        return True
    except GLib.Error as e:
        if e.matches(Gio.dbus_error_quark(), Gio.DBusError.SERVICE_UNKNOWN) or e.matches(
                Gio.dbus_error_quark(), Gio.DBusError.NAME_HAS_NO_OWNER):
            return False
        raise


def run_config(ids, name, value):
    """The same with Solaar not running: `solaar config` saves it itself."""
    import yaml

    text = "true" if value is True else yaml.dump(value, width=float("inf")).strip()
    done = subprocess.run(["solaar", "config", ids[1], name, text], stdin=subprocess.DEVNULL,
                          stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, timeout=60)
    if done.returncode:
        log("solaar config", name, "failed:", done.stderr.strip()[-300:])


class Saver(threading.Thread):
    """Has Solaar save things, one at a time - `solaar config` takes seconds, so
    not where META is waited on. Only the last lot asked for counts."""

    def __init__(self):
        super().__init__(daemon=True)
        self.cond = threading.Condition()
        self.jobs = []

    # A job is (ids, setting, value, whether `solaar config` will do).
    def ask(self, jobs):
        with self.cond:
            self.jobs = jobs
            self.cond.notify()

    def run(self):
        while True:
            with self.cond:
                while not self.jobs:
                    self.cond.wait()
                job = self.jobs.pop(0)
            try:
                if not ask_running(*job[:3]) and job[3]:
                    run_config(*job[:3])
            except Exception as e:
                log("saving", job[1], "failed:", repr(e))


def save_jobs(lights, saved, theme):
    """What Solaar has to save for a device to be in the theme, as (ids, setting,
    value): nothing once it has. The ids are what the running Solaar knows it
    by, and what `solaar config` does."""
    if not lights.zones:
        return []
    ids = (lights.serial or lights.unit, lights.serial or lights.name)
    jobs = []
    for zone in lights.zones:
        name = lights.setting_name(zone)
        effect = lights.effect(zone, saved, theme)
        old = saved.get(name)
        if effect is None or (old is not None and old == effect):
            continue
        jobs.append((ids, name, effect))
    if not lights.controlled(saved):
        jobs.insert(0, (ids, ZONE_FEATURES[lights.feature][0], True))
    return jobs


# ---------------- the loop ----------------


class Main:
    def __init__(self, find, look, saver, saved=saved_devices, tell=None):
        self.find = find
        self.look = look
        self.saver = saver
        self.read_saved = saved
        self.tell = tell or (lambda lights: print(json.dumps({"devices": [
            {"name": l.name, "kind": l.kind, "perKey": bool(l.keys)} for l in lights
        ]}), flush=True))
        self.lights = []
        self.off = []
        self.silent = {}  # how often one of those hasn't said a thing, by id()
        self.rounds = 0
        self.opened = []
        self.nodes = None
        self.asked = 0
        self.held = False
        self.shown = None  # what was last lit with META held
        self.marker = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "purpura-lights-held")
        self.cond = threading.Condition()
        self.wanted = None
        self.ending = False

    # ---- from the other thread
    def want(self, state):
        with self.cond:
            self.wanted = state
            self.cond.notify()

    def end(self):
        with self.cond:
            self.ending = True
            self.cond.notify()

    # ---- here
    def each(self, what):
        for l in list(self.lights):
            try:
                what(l)
            except Exception as e:
                # Gone, most likely: looked for again.
                log(l.name + ":", repr(e))
                self.nodes = None

    def scan(self):
        """Looks everything up again when something's been plugged in or out, or
        has stopped answering; otherwise only asks those that were off, every
        minute, whether they're on now. One that keeps completely silent - the
        cable a headset charges by is a device too - takes ANSWER_S each time,
        with META's lights waiting: every 2nd minute, then every 4th, and so on
        up to an hour."""
        nodes = sorted(n for n in os.listdir("/dev") if n.startswith("hidraw"))
        now = time.monotonic()
        if nodes != self.nodes:
            old = self.lights
            for o in self.opened:
                try:
                    o.close()
                except Exception:
                    pass
            devices, self.opened = self.find()
            self.nodes = nodes
            self.lights, self.off = [], devices
            self.silent, self.rounds = {}, 0
        elif not self.off or now - self.asked < RESCAN_S:
            return
        else:
            old = []
        self.asked = now
        off, self.off = self.off, []
        self.rounds += 1
        for d in off:
            times = self.silent.get(id(d), 0)
            if times and self.rounds % min(2**times, 64):
                self.off.append(d)
                continue
            start = time.monotonic()
            lights = self.look(d)
            self.silent[id(d)] = times + 1 if lights is None and time.monotonic() - start >= ANSWER_S * 0.9 else 0
            if lights is None:
                self.off.append(d)
            elif lights:
                before = next((l for l in old if (l.name, l.unit) == (lights.name, lights.unit)), None)
                if before:
                    lights.painted, lights.asked, lights.held = before.painted, before.asked, before.held
                self.lights.append(lights)
        self.tell(self.lights)

    def follow(self, theme, save=True):
        configs = self.read_saved()
        if configs is None:
            return
        jobs = []

        def one(l):
            saved = l.saved(configs)
            todo = save_jobs(l, saved, theme)
            now = time.monotonic()
            if l.painted == theme and todo and now - l.checked >= RESCAN_S and l.lost(theme):
                l.painted = None
            if l.painted != theme:
                l.painted = theme
                if l.feature and l.controlled(saved):
                    l.write_zones(saved, theme)
            asked, tries, when = l.asked
            if asked != theme:
                tries, when = 0, -RETRY_S
            if todo and save and now - when >= RETRY_S:
                l.asked = (theme, tries + 1, now)
                jobs.extend((*job, tries < MAX_TRIES) for job in todo)

        self.each(one)
        if jobs:
            self.saver.ask(jobs)

    def set_held(self, held, state):
        configs = self.read_saved()
        theme = rgb(state["theme"]) if state and state.get("theme") else None
        # The one with META on it first.
        self.lights.sort(key=lambda l: l.kind != "keyboard")
        if held:
            open(self.marker, "w").close()
            keys = {int(k): rgb(v) for k, v in (state.get("keys") or {}).items()}
            shade = rgb(state.get("shade") or "#ffffff")

            def one(l):
                if l.kind != "keyboard" and self.wanted is not None:
                    return  # let go already
                if not l.hold(l.saved(configs), theme, keys, shade, self.held) and l.kind != "keyboard":
                    # Off: scan() asks whether it's on again.
                    self.lights.remove(l)
                    self.off.append(l.device)

            self.each(one)
            self.held, self.shown = True, (state.get("shade"), state.get("keys"))
            return
        self.each(lambda l: l.release(l.saved(configs), theme) if l.held else None)
        self.held = False
        try:
            os.unlink(self.marker)
        except OSError:
            pass

    def run(self):
        state = {}
        self.scan()
        if os.path.exists(self.marker):
            # The last one was gone before it could put them back.
            for l in self.lights:
                l.held = True
        first = True
        while True:
            with self.cond:
                if self.wanted is None and not self.ending:
                    self.cond.wait(RESCAN_S)
                new, self.wanted = self.wanted, None
                ending = self.ending
            if new is not None:
                state = new
            if ending:
                if self.held:
                    self.set_held(False, state)
                return
            held = bool(state.get("held"))
            left = first and new is not None and not held and any(l.held for l in self.lights)
            # Asked for otherwise while it's held: binds read late, a new color.
            other = held and (state.get("shade"), state.get("keys")) != self.shown
            if held != self.held or other or left:
                self.set_held(held, state)
            if new is not None:
                first = False
            if self.held:
                continue
            if self.wanted is None:
                self.scan()
            if state.get("theme") and self.wanted is None:
                self.follow(rgb(state["theme"]), not state.get("passing"))


def main():
    logging.disable(logging.CRITICAL)
    try:
        import yaml  # noqa: F401
        import logitech_receiver.base
        import logitech_receiver.hidpp20  # noqa: F401
        import solaar  # noqa: F401
    except Exception as e:
        log("no Solaar to use:", repr(e))
        return 3
    logitech_receiver.base._DEVICE_REQUEST_TIMEOUT = logitech_receiver.base._PING_TIMEOUT = ANSWER_S
    saver = Saver()
    saver.start()
    loop = Main(find_devices, lights_of, saver)
    # Never waits on the lock itself: the main thread may be holding it.
    signal.signal(signal.SIGTERM, lambda *_: threading.Thread(target=loop.end, daemon=True).start())

    def read():
        for line in sys.stdin:
            try:
                loop.want(json.loads(line))
            except ValueError:
                pass
        loop.end()

    threading.Thread(target=read, daemon=True).start()
    loop.run()
    return 0


if __name__ == "__main__":
    # Past the daemon threads, which may be in the middle of a read.
    code = main()
    sys.stdout.flush()
    os._exit(code)
