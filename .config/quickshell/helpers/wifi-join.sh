#!/usr/bin/env bash
# Joining a Wi-Fi network from Settings > Connections (ConnectionDetails.qml),
# through NetworkManager's nmcli.
#
# A network NetworkManager doesn't know yet gets a profile of its own - its
# password in it, so it connects by itself from then on - and is connected on
# IFACE. One it knows (its password changed, say) has the password in its
# profile replaced. A new profile that then doesn't connect - the password
# was wrong - is deleted again, so a mistyped password doesn't leave a
# network behind as remembered.
#
# KIND is what the network's security asks for (ConnectionsLogic.js's
# wifiSecurityKind): open, owe, psk (WPA/WPA2, and WPA2/WPA3 networks), sae
# (WPA3 only) or wep. The password is the first line of stdin, kept off the
# command line (and out of `ps`) until nmcli itself is handed it.
#
# Prints "ok" once connected, or "error <what nmcli said>", and exits 0 or 1.
#
# usage: wifi-join.sh IFACE SSID KIND <<< PASSWORD
set -uo pipefail

if (($# != 3)); then
    printf 'usage: %s IFACE SSID KIND\n' "${0##*/}" >&2
    exit 64
fi
iface=$1 ssid=$2 kind=$3
password=""
case $kind in
    psk | sae | wep) IFS= read -r password || true ;;
esac

fail() {
    printf 'error %s\n' "$1"
    exit 1
}

# What nmcli said on a failure, on one line: its last "Error: ..." line -
# a "Hint: ..." can come after it - or else its last line.
last_error() {
    local error
    error=$(printf '%s\n' "$1" | grep '^Error:' | tail -n 1)
    [[ -n $error ]] || error=$(printf '%s\n' "$1" | sed '/^[[:space:]]*$/d' | tail -n 1)
    printf '%s' "$error"
}

case $kind in
    open) security=() ;;
    owe) security=(wifi-sec.key-mgmt owe) ;;
    psk)
        # WPA's own limits: 8 - 63 characters, or the key itself in 64 hex
        # digits.
        if ! [[ ${#password} -ge 8 && ${#password} -le 63 || $password =~ ^[0-9A-Fa-f]{64}$ ]]; then
            fail password-length
        fi
        security=(wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$password")
        ;;
    sae)
        [[ -n $password ]] || fail password-length
        security=(wifi-sec.key-mgmt sae wifi-sec.psk "$password")
        ;;
    wep)
        # The key itself (5 or 13 characters, 10 or 26 hex digits), or a
        # passphrase it's made from.
        if [[ ${#password} -eq 5 || ${#password} -eq 13 || $password =~ ^([0-9A-Fa-f]{10}|[0-9A-Fa-f]{26})$ ]]; then
            wep_type=key
        else
            wep_type=passphrase
        fi
        security=(wifi-sec.key-mgmt none wifi-sec.wep-key-type "$wep_type" wifi-sec.wep-key0 "$password")
        ;;
    *) fail "this kind of network ($kind) can't be joined from here" ;;
esac

# The profile NetworkManager already has for this SSID, if any - by the SSID
# it's for, not its name, which can be anything.
existing=""
while IFS=: read -r uuid type; do
    [[ $type == 802-11-wireless ]] || continue
    if [[ $(nmcli -e no -g 802-11-wireless.ssid connection show uuid "$uuid" 2>/dev/null) == "$ssid" ]]; then
        existing=$uuid
        break
    fi
done < <(nmcli -t -f UUID,TYPE connection show 2>/dev/null)

created=""
if [[ -n $existing ]]; then
    target=$existing
    if ((${#security[@]})); then
        out=$(nmcli connection modify uuid "$existing" "${security[@]}" 2>&1) || fail "$(last_error "$out")"
    fi
else
    out=$(nmcli connection add type wifi con-name "$ssid" ssid "$ssid" "${security[@]}" 2>&1) || fail "$(last_error "$out")"
    # "Connection 'Name' (uuid) successfully added."
    created=$(grep -Eo '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' <<<"$out" | tail -n 1)
    [[ -n $created ]] || fail "$(last_error "$out")"
    target=$created
fi
unset password security

if ! out=$(nmcli --wait 60 connection up uuid "$target" ifname "$iface" 2>&1); then
    if [[ -n $created ]]; then
        nmcli connection delete uuid "$created" >/dev/null 2>&1
    fi
    fail "$(last_error "$out")"
fi
printf 'ok\n'
