#!/bin/sh

. /opt/muos/script/var/func.sh

IFCE="$(GET_VAR "device" "network/iface_active")"
[ -n "$IFCE" ] || IFCE="$(GET_VAR "device" "network/iface")"

# Keep all three vendor-driver idle modes disabled.  The modprobe policy
# handles initial probe; these writes also cover an already loaded module.
case "$(GET_VAR "device" "board/name")" in
	rg*)
		for PARAM in rtw_power_mgnt rtw_ips_mode rtw_low_power; do
			PARAM_PATH="/sys/module/8821cs/parameters/$PARAM"
			[ -w "$PARAM_PATH" ] && printf "0\n" >"$PARAM_PATH"
		done
		;;
	*) ;;
esac

FALLBACK_IP="8.8.8.8"
EXTERNAL_FAILURE_REPORTED=0

PROBE_EXTERNAL() {
	[ -n "$1" ] || return 1
	ping -q -c1 -s8 -w3 "$1" >/dev/null 2>&1
}

LINK_HEALTHY() {
	[ -n "$IFCE" ] || return 1
	[ -d "/sys/class/net/$IFCE" ] || return 1
	[ "$(cat "/sys/class/net/$IFCE/carrier" 2>/dev/null)" = "1" ] || return 1
	ip -4 -o addr show dev "$IFCE" 2>/dev/null | grep -q . || return 1

	case "$IFCE" in
		wlan*) iw dev "$IFCE" link 2>/dev/null | grep -q "SSID:" || return 1 ;;
	esac

	return 0
}

while :; do
	[ "$(GET_VAR "config" "settings/network/monitor")" = "1" ] || exit 0

	DNS_SERVER=$(awk '$1 == "nameserver" { print $2; exit }' /etc/resolv.conf 2>/dev/null)
	if PROBE_EXTERNAL "$DNS_SERVER" || PROBE_EXTERNAL "$FALLBACK_IP"; then
		EXTERNAL_FAILURE_REPORTED=0
	else
		if LINK_HEALTHY; then
			if [ "$EXTERNAL_FAILURE_REPORTED" -eq 0 ]; then
				printf "External connectivity probe failed; preserving the healthy local Wi-Fi link.\n"
				EXTERNAL_FAILURE_REPORTED=1
			fi
		else
			# Allow a transient roam or channel switch to settle before
			# destroying state and starting a full reconnect.
			sleep 5
			if ! LINK_HEALTHY; then
				printf "Wi-Fi link failure detected. Scheduling reconnect...\n"
				nohup sh -c 'sleep 4; /opt/muos/script/system/network.sh connect' \
					>/dev/null 2>&1 &

				printf "Disconnecting failed network...\n"
				/opt/muos/script/system/network.sh disconnect
				exit 0
			fi
		fi
	fi

	sleep 60
done
