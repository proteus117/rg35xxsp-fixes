#!/bin/sh

. /opt/muos/script/var/func.sh

IFCE="$(GET_VAR "device" "network/iface_active")"
[ -n "$IFCE" ] || IFCE="$(GET_VAR "device" "network/iface")"

NET_SCAN="/tmp/net_scan"
rm -f "$NET_SCAN"

HEX_ESCAPE() {
	while IFS= read -r line; do
		printf "%b\n" "$line"
	done
}

case "$(GET_VAR "device" "board/name")" in
	rg* | rk* | tui*)
		if ! /opt/muos/script/device/network.sh load; then
			LOG_ERROR "$0" 0 "SSID-SCAN" "Network module did not produce an interface"
			printf "[!]" >"$NET_SCAN"
			exit 1
		fi
		;;
	*) ;;
esac

IFCE="$(GET_VAR "device" "network/iface_active")"
[ -n "$IFCE" ] || IFCE="$(GET_VAR "device" "network/iface")"

WAS_CONNECTED=0
if ip -4 -o addr show dev "$IFCE" 2>/dev/null | grep -q . ||
	iw dev "$IFCE" link 2>/dev/null | grep -q "SSID:"; then
	WAS_CONNECTED=1
fi

LOG_INFO "$0" 0 "SSID-SCAN" "$(printf "Setting '%s' device up" "$IFCE")"
if ! ip link set dev "$IFCE" up; then
	LOG_ERROR "$0" 0 "SSID-SCAN" "$(printf "Failed to bring interface up: %s" "$IFCE")"
	printf "[!]" >"$NET_SCAN"
	exit 1
fi

LOG_INFO "$0" 0 "SSID-SCAN" "Scanning for networks..."
SCAN_DATA=""
case "$(GET_VAR "device" "network/type")" in
	wext) SCAN_DATA=$(timeout 15 iwlist "$IFCE" scan 2>/dev/null) ;;
	nl80211) SCAN_DATA=$(timeout 15 iw dev "$IFCE" scan 2>/dev/null) ;;
	*) SCAN_DATA="" ;;
esac

: >"$NET_SCAN"
if [ -z "$SCAN_DATA" ]; then
	[ "$WAS_CONNECTED" -eq 0 ] && /opt/muos/script/system/network.sh disconnect
	printf "[!]" >"$NET_SCAN"
	exit 1
fi

printf '%s\n' "$SCAN_DATA" |
	grep -E 'ESSID:|SSID:' |
	sed -e 's/^[[:space:]]*ESSID:"//' -e 's/^[[:space:]]*SSID: //' -e 's/"$//' |
	grep -v '^$' |
	grep -v '^\\x00' |
	sort -u |
	HEX_ESCAPE >>"$NET_SCAN"

if [ "$WAS_CONNECTED" -eq 0 ]; then
	/opt/muos/script/system/network.sh disconnect
else
	LOG_INFO "$0" 0 "SSID-SCAN" "Preserving the active connection after scanning"
	iw dev "$IFCE" set power_save off 2>/dev/null
fi

[ ! -s "$NET_SCAN" ] && printf "[!]" >"$NET_SCAN"
