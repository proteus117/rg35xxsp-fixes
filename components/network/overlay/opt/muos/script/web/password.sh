#!/bin/sh

. /opt/muos/script/var/func.sh

SSID="$(GET_VAR "config" "network/ssid")"
PASS="$(GET_VAR "config" "network/pass")"
HIDDEN="$(GET_VAR "config" "network/hidden")"

case "$HIDDEN" in
	1) ;;
	*) HIDDEN=0 ;;
esac

# wpa_passphrase does not escape quotes or backslashes in an SSID.
SSID_ESCAPED=$(printf "%s" "$SSID" | sed 's/\\/\\\\/g; s/"/\\"/g')

case ${#PASS} in
	64)
		case "$PASS" in
			*[!0-9a-fA-F]*)
				LOG_ERROR "$0" 0 "NETWORK" "A 64-character WPA key must be hexadecimal"
				exit 1
				;;
		esac

		printf "network={\n\tssid=\"%s\"\n\tscan_ssid=%s\n\tpsk=%s\n}\n" \
			"$SSID_ESCAPED" "$HIDDEN" "$PASS" >"$WPA_CONFIG"
		;;
	0)
		printf "network={\n\tssid=\"%s\"\n\tscan_ssid=%s\n\tkey_mgmt=NONE\n}\n" \
			"$SSID_ESCAPED" "$HIDDEN" >"$WPA_CONFIG"
		;;
	*)
		PSK=$(
			wpa_passphrase "$SSID" "$PASS" |
				sed -n '/^[ \t]*psk=/s/^[ \t]*psk=//p'
		)

		if [ "${#PSK}" -ne 64 ]; then
			LOG_ERROR "$0" 0 "NETWORK" "Failed to derive a WPA pre-shared key"
			exit 1
		fi

		printf "%s\n" "$PSK" >"/opt/muos/config/network/pass"
		printf "network={\n\tssid=\"%s\"\n\tscan_ssid=%s\n\tpsk=%s\n}\n" \
			"$SSID_ESCAPED" "$HIDDEN" "$PSK" >"$WPA_CONFIG"
		;;
esac
