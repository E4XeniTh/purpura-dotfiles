CC ?= cc
CFLAGS ?= -O2 -Wall -Wextra

all: auth cava_bridge idle_inhibit theme

auth: auth.c
	$(CC) $(CFLAGS) -o auth auth.c -lpam

# libcava is LukashonakV/cava's fork (github.com/LukashonakV/cava) built
# as a shared library via its meson build - its pkgconfig module is
# named "libcava" (see that repo's meson.build: pkg.generate(...,
# filebase: 'libcava')), not "cava" or "cavacore".
cava_bridge: cava_bridge.c
	$(CC) $(CFLAGS) -o cava_bridge cava_bridge.c $$(pkg-config --cflags --libs libcava libpulse-simple)

# The D-Bus side of auto-lock/dim/suspend's "don't go idle" requests (see
# idle_inhibit.c) - sd-bus, from libsystemd (systemd-libs).
idle_inhibit: idle_inhibit.c
	$(CC) $(CFLAGS) -o idle_inhibit idle_inhibit.c $$(pkg-config --cflags --libs libsystemd)

# The live highlight color (see theme/): purpura-themed, which serves the
# shell's color to the desktop as its accent color, and what makes GTK 3 and Qt
# apps follow it. Each is used from where it's built - purpura.sh points
# D-Bus, gtk-3.0/settings.ini and QT_PLUGIN_PATH here.
theme: theme-daemon theme-gtk3 theme-qt

theme-daemon: theme/purpura-themed
theme/purpura-themed: theme/purpura-themed.c theme/purpura-recolor.h
	$(CC) $(CFLAGS) -o $@ theme/purpura-themed.c $$(pkg-config --cflags --libs gio-2.0) -lm

theme-gtk3: theme/libpurpura-gtk3-module.so
theme/libpurpura-gtk3-module.so: theme/purpura-gtk3-module.c theme/purpura-recolor.h
	$(CC) $(CFLAGS) -fPIC -shared -o $@ theme/purpura-gtk3-module.c $$(pkg-config --cflags --libs gtk+-3.0) -lm

# A Qt plugin, so CMake (it needs Qt's private headers, which Arch's qt6-base
# has). Lands in theme/qt/plugins/platformthemes, the layout QT_PLUGIN_PATH
# wants. Run every time: after a Qt update it has to be rebuilt, and CMake
# only redoes what changed. That goes by file times, though, and a Qt update
# needn't leave Qt's files any newer than the last build (pacman keeps the
# times they were packaged with) - so with another Qt than the one it was
# built for (theme/qt/CMakeLists.txt's qt-version), it's built from scratch.
theme-qt:
	cmake -S theme/qt -B theme/qt/build -DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_LIBRARY_OUTPUT_DIRECTORY=$(CURDIR)/theme/qt/plugins/platformthemes >/dev/null
	cmake --build theme/qt/build \
		$$(cmake -E compare_files theme/qt/build/qt-version theme/qt/plugins/qt-version || echo --clean-first)

# The Purpura wallpaper's recolor (../wallpaper/recolor.frag) and the
# avatar's Colorize edges (../wallpaper/edges.frag), as the .qsb Qt Quick
# loads - qsb is qt6-shadertools'. Without them the wallpaper makes do with
# Qt5Compat's HueSaturation, and the avatar's only colorized (see
# ../wallpaper/Recolored.qml). Not in `all`, so the helpers above still
# build without qsb.
QSB ?= $(firstword $(wildcard /usr/lib/qt6/bin/qsb) qsb)
wallpaper: ../wallpaper/recolor.frag.qsb ../wallpaper/edges.frag.qsb
../wallpaper/%.frag.qsb: ../wallpaper/%.frag
	$(QSB) --glsl "100 es,120,150" -o $@ $<

.PHONY: all clean theme theme-daemon theme-gtk3 theme-qt wallpaper
clean:
	rm -f auth cava_bridge idle_inhibit theme/purpura-themed theme/libpurpura-gtk3-module.so
	rm -f theme/qt/plugins/platformthemes/libpurpura.so theme/qt/plugins/qt-version
	rm -f ../wallpaper/recolor.frag.qsb ../wallpaper/edges.frag.qsb
