#!/usr/bin/env bash
# Temporary: build purpura's Hyprland plugin on Arch and try it in Hyprland on vkms.
set -uo pipefail
cd /w
pacman -Syu --noconfirm --needed --noprogressbar base-devel hyprland pkgconf foot grim python-pillow ttf-dejavu mesa jq seatd >/dev/null || exit 1
pacman -Q hyprland gcc mesa

echo "---- hook target"
nm -D /usr/bin/Hyprland | grep 18CGLElementRenderer4draw | c++filt | grep -i border || exit 1

echo "---- build"
make -C .config/quickshell/helpers hypr-plugin || exit 1
cat .config/quickshell/helpers/hypr/hyprland-version

echo "---- run"
ls -la /dev/dri
chmod 666 /dev/dri/* 2>/dev/null
useradd -m tester
groupadd -f seat
usermod -aG seat,video tester
seatd -g seat > /tmp/seatd.log 2>&1 &
sleep 1
home=/home/tester
mkdir -p $home/.config/hypr $home/.config/quickshell/helpers
cp .config/hypr/purpura.lua .config/hypr/workspace.lua .config/hypr/purpura-live.lua $home/.config/hypr/
cp -r .config/quickshell/helpers/hypr $home/.config/quickshell/helpers/
cat > $home/.config/hypr/hyprland.lua <<'EOF'
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
hl.config({
    general = {
        gaps_in = 4, gaps_out = 20, border_size = 4,
        col = {
            active_border = { colors = { "rgba(9600faff)", "rgba(9f38ffee)" }, angle = 45 },
            inactive_border = "rgba(6e00b8aa)",
        },
    },
    decoration = { shadow = { enabled = false }, blur = { enabled = false } },
    animations = { enabled = false },
    misc = { force_default_wallpaper = 0, disable_hyprland_logo = true },
})
pcall(loadfile(os.getenv("HOME") .. "/.config/hypr/purpura.lua") or function() end, "SUPER")
hl.window_rule({ name = "fullscreenrule", match = { fullscreen_state_internal = 1 }, border_color = "rgb(B289EC)" })
EOF
chown -R tester: $home
mkdir -p /tmp/xdg && chown tester: /tmp/xdg && chmod 700 /tmp/xdg
as() { su tester -c "export LANG=C.UTF-8 XDG_RUNTIME_DIR=/tmp/xdg HYPRLAND_INSTANCE_SIGNATURE=\$(ls /tmp/xdg/hypr 2>/dev/null | head -1) WAYLAND_DISPLAY=wayland-1; $1"; }
timeout 120 su tester -c 'cd ~ && LANG=C.UTF-8 XDG_RUNTIME_DIR=/tmp/xdg LIBSEAT_BACKEND=seatd Hyprland > /tmp/hl.log 2>&1 &'
sleep 10
as 'hyprctl monitors -j' | jq -c '.[] | {name, width, height}'
as 'hyprctl plugin list'
as 'hyprctl dispatch "hl.dsp.exec_cmd(\"foot\")"'; sleep 3
as 'hyprctl dispatch "hl.dsp.exec_cmd(\"foot\")"'; sleep 3
as 'hyprctl dispatch "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"set\" })"'; sleep 2
as 'hyprctl clients -j' | jq -c '.[] | {class, at, size, fullscreen, focusHistoryID}'
as 'timeout 20 grim -o Virtual-1 /tmp/shot.png' || { echo "grim failed"; as 'timeout 20 grim /tmp/shot.png'; }
ls -la /tmp/shot.png
python3 - <<'EOF'
from PIL import Image
im = Image.open('/tmp/shot.png').convert('RGB')
w, h = im.size
print('shot', w, h)
def runs(points):
    out, last, n = [], None, 0
    for p in points:
        c = '%02x%02x%02x' % im.getpixel(p)
        if c == last: n += 1
        else:
            if last: out.append((last, n))
            last, n = c, 1
    out.append((last, n))
    return out
for y in (19, 20, 22, 23, 24, h - 22):
    print('row', y, runs([(x, y) for x in range(0, w)])[:40])
for x in (20, 22, w - 22):
    print('col', x, runs([(x, y) for y in range(0, h)])[:40])
EOF
echo "---- unmaximized, after a reload"
as 'hyprctl reload'; sleep 3
as 'hyprctl plugin list'
as 'hyprctl dispatch "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"set\" })"'; sleep 2
as 'timeout 20 grim -o Virtual-1 /tmp/shot3.png'
python3 -c "
from PIL import Image
im = Image.open('/tmp/shot3.png').convert('RGB')
print('after reload, row 21:', ['%02x%02x%02x' % im.getpixel((x, 21)) for x in range(20, 64, 4)])
"
as 'hyprctl dispatch "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"unset\" })"'; sleep 2
as 'hyprctl clients -j' | jq -c '.[] | {class, at, size, fullscreen, focusHistoryID}'
as 'timeout 20 grim -o Virtual-1 /tmp/shot2.png'
python3 - <<'PY'
from PIL import Image
im = Image.open('/tmp/shot2.png').convert('RGB')
w, h = im.size
def runs(points):
    out, last, n = [], None, 0
    for p in points:
        c = '%02x%02x%02x' % im.getpixel(p)
        if c == last: n += 1
        else:
            if last: out.append((last, n))
            last, n = c, 1
    out.append((last, n))
    return out
for y in (21, 400):
    print('row', y, runs([(x, y) for x in range(0, w)])[:30])
PY
echo "---- hl.log"
grep -iv "^\[\?DEBUG\|^DEBUG" /tmp/hl.log | tail -60
echo "---- plugin lines"
grep -i "purpura\|plugin\|hook" /tmp/hl.log | head -30
echo "---- seatd"
tail -5 /tmp/seatd.log
