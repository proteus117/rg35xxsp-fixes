#!/bin/sh

. /opt/muos/script/var/func.sh

ADDR=$(GET_VAR "config" "network/address")
SUBN=$(GET_VAR "config" "network/subnet")
SSID=$(GET_VAR "config" "network/ssid")
PASS=$(GET_VAR "config" "network/pass")
GATE=$(GET_VAR "config" "network/gateway")
TYPE=$(GET_VAR "config" "network/type")
DDNS=$(GET_VAR "config" "network/dns") # The extra D is for dodecahedron!

DRIV=$(GET_VAR "device" "network/type")
IFCE="$(GET_VAR "device" "network/iface_active")"
[ -n "$IFCE" ] || IFCE="$(GET_VAR "device" "network/iface")"

DEV_HOST="$(GET_VAR "device" "network/hostname")"
SD1_HOST="$(GET_VAR "device" "storage/rom/mount")/MUOS/info/hostname"
SD2_HOST="$(GET_VAR "device" "storage/sdcard/mount")/MUOS/info/hostname"

DHCP_CONF="/etc/dhcpcd.conf"
RESOLV_CONF="/etc/resolv.conf"

RETRIES=$(GET_VAR "config" "settings/network/con_retry")
RETRY_DELAY="${RETRY_DELAY:-2}"

case "$RETRIES" in
	"" | *[!0-9]*) RETRIES=3 ;;
	0) RETRIES=1 ;;
esac

STATUS_FILE="$MUOS_RUN_DIR/network.status"

# Return codes for frontend UI updates
RC_OK=0
RC_FAIL=1
RC_INVALID_PASSWORD=2
RC_AP_NOT_FOUND=3
RC_AUTH_TIMEOUT=4
RC_DHCP_FAILED=5
RC_LINK_TIMEOUT=6
RC_WPA_START_FAILED=7

NET_STATUS() { printf "%s" "$1" >"$STATUS_FILE"; }
NET_STATUS_CLEAR() { rm -f "$STATUS_FILE"; }

FAIL_WITH() {
	NET_STATUS "$1"
	return "${2:-$RC_FAIL}"
}

RESTORE_HOSTNAME() {
	HOSTFILE=""
	[ -e "$DEV_HOST" ] && HOSTFILE="$DEV_HOST"
	[ -z "$HOSTFILE" ] && [ -e "$SD2_HOST" ] && HOSTFILE="$SD2_HOST"
	[ -z "$HOSTFILE" ] && [ -e "$SD1_HOST" ] && HOSTFILE="$SD1_HOST"

	[ -z "$HOSTFILE" ] && return 0

	HOSTNAME=$(cat "$HOSTFILE")
	hostname "$HOSTNAME"
	printf "%s" "$HOSTNAME" >"/etc/hostname"

	LOG_INFO "$0" 0 "NETWORK" "$(printf "Hostname restored to %s" "$HOSTNAME")"
}

CALCULATE_IAID() {
	MAC=$(cat /sys/class/net/"$IFCE"/address)
	O5=${MAC#*:*:*:*:}
	O5=${O5%%:*}
	O6=${MAC##*:}
	IAID=$(((0x$O5 << 8) | 0x$O6))

	sed -i '/^iaid/d' "$DHCP_CONF"
	printf 'iaid %s\n' "$IAID" >>"$DHCP_CONF"

	LOG_INFO "$0" 0 "NETWORK" "$(printf "Using IAID: %s" "$IAID")"
}

REFRESH_IFACE() {
	IFCE="$(GET_VAR "device" "network/iface_active")"
	[ -n "$IFCE" ] || IFCE="$(GET_VAR "device" "network/iface")"
	[ -n "$IFCE" ] || IFCE="wlan0"
}

WAIT_FOR_IFACE() {
	W_IFACE=$1
	TIMEOUT="${2:-5}"
	I=0

	while [ "$I" -lt "$TIMEOUT" ]; do
		[ -d "/sys/class/net/$W_IFACE" ] && return 0
		I=$((I + 1))
		sleep 1
	done

	return 1
}

WAIT_FOR_IFACE_READY() {
	W_IFACE=$1
	TIMEOUT="${2:-5}"
	I=0

	while [ "$I" -lt "$TIMEOUT" ]; do
		ip link set "$W_IFACE" up 2>/dev/null && return 0
		I=$((I + 1))
		sleep 1
	done

	return 1
}

# Exterminate!
DESTROY_DHCPCD() {
	if pidof dhcpcd udhcpc wpa_supplicant >/dev/null 2>&1; then
		killall -q dhcpcd udhcpc wpa_supplicant 2>/dev/null
		sleep 1
		killall -9 dhcpcd udhcpc wpa_supplicant 2>/dev/null
		sleep 1
	fi
}

WAIT_NETWORK_ASSOC() {
	[ "$IFCE" = "eth0" ] && return 0

	[ "$DRIV" = "wext" ] && iwconfig "$IFCE" retry off 2>/dev/null

	WAIT=20
	while [ "$WAIT" -gt 0 ]; do
		case "$DRIV" in
			wext)
				OUT=$(iwconfig "$IFCE" 2>/dev/null)
				case "$OUT" in
					*'ESSID:"'*)
						LOG_INFO "$0" 0 "NETWORK" "WiFi Associated!"
						return 0
						;;
				esac
				;;
			nl80211)
				if iw dev "$IFCE" link 2>/dev/null | grep -q "SSID:"; then
					LOG_INFO "$0" 0 "NETWORK" "WiFi Associated!"
					return 0
				fi
				;;
		esac

		if [ -n "$PASS" ] && ! WPA_RUNNING; then
			LOG_ERROR "$0" 0 "NETWORK" "wpa_supplicant exited before association completed"
			FAIL_WITH "AUTH_TIMEOUT" "$RC_AUTH_TIMEOUT"
			return $?
		fi

		LOG_WARN "$0" 0 "NETWORK" "$(printf "Waiting for WiFi Association... (%ds)" "$WAIT")"
		WAIT=$((WAIT - 1))
		sleep 1
	done

	LOG_ERROR "$0" 0 "NETWORK" "Association timeout"

	if [ -n "$PASS" ]; then
		FAIL_WITH "AUTH_TIMEOUT" "$RC_AUTH_TIMEOUT"
		return $?
	fi

	FAIL_WITH "FAILED" "$RC_FAIL"
	return $?
}

WAIT_CARRIER() {
	[ "$IFCE" = "eth0" ] && return 0

	I=0
	while [ "$I" -lt 5 ]; do
		[ "$(cat /sys/class/net/"$IFCE"/carrier 2>/dev/null)" = "1" ] && return 0
		I=$((I + 1))
		sleep 1
	done

	LOG_ERROR "$0" 0 "NETWORK" "Link carrier timeout"
	FAIL_WITH "LINK_TIMEOUT" "$RC_LINK_TIMEOUT"
	return $?
}

WPA_RUNNING() {
	pgrep -f "wpa_supplicant.*-i[[:space:]]*$IFCE" >/dev/null 2>&1 ||
		pgrep -f "wpa_supplicant.*$IFCE" >/dev/null 2>&1
}

WIFI_CONFIG() {
	[ "$IFCE" = "eth0" ] && return 0

	LOG_INFO "$0" 0 "NETWORK" "$(printf "Setting ESSID: %s" "$SSID")"
	if [ -n "$PASS" ]; then
		NET_STATUS "AUTHENTICATING"
		if ! /opt/muos/script/web/password.sh; then
			LOG_ERROR "$0" 0 "NETWORK" "Failed to create wpa_supplicant configuration"
			FAIL_WITH "INVALID_PASSWORD" "$RC_INVALID_PASSWORD"
			return $?
		fi

		case "$DRIV" in
			wext)
				LOG_INFO "$0" 0 "NETWORK" "Starting wpa_supplicant (wext)"
				if ! wpa_supplicant -B -i "$IFCE" -c "$WPA_CONFIG" -D wext 2>/dev/null; then
					LOG_ERROR "$0" 0 "NETWORK" "Failed to start wpa_supplicant (wext)"
					FAIL_WITH "WPA_START_FAILED" "$RC_WPA_START_FAILED"
					return $?
				fi
				;;
			nl80211)
				LOG_INFO "$0" 0 "NETWORK" "Starting wpa_supplicant (nl80211)"
				if ! wpa_supplicant -B -i "$IFCE" -c "$WPA_CONFIG" -D nl80211 2>/dev/null; then
					LOG_ERROR "$0" 0 "NETWORK" "Failed to start wpa_supplicant (nl80211)"
					FAIL_WITH "WPA_START_FAILED" "$RC_WPA_START_FAILED"
					return $?
				fi
				;;
			*)
				LOG_ERROR "$0" 0 "NETWORK" "$(printf "Unsupported WiFi driver type: %s" "$DRIV")"
				FAIL_WITH "WPA_START_FAILED" "$RC_WPA_START_FAILED"
				return $?
				;;
		esac
	else
		LOG_INFO "$0" 0 "NETWORK" "Connecting to open network"
		iwconfig "$IFCE" mode Managed 2>/dev/null
		iwconfig "$IFCE" essid -- "$SSID" 2>/dev/null
		iwconfig "$IFCE" key off 2>/dev/null
	fi

	NET_STATUS "ASSOCIATING"
	WAIT_NETWORK_ASSOC || return $?

	WAIT_CARRIER || return $?

	return 0
}

IP_DHCP() {
	NET_STATUS "WAITING_IP"

	if command -v dhcpcd >/dev/null 2>&1; then
		LOG_INFO "$0" 0 "NETWORK" "Starting dhcpcd"
		dhcpcd "$IFCE" >/dev/null 2>&1 &
	elif command -v udhcpc >/dev/null 2>&1; then
		LOG_WARN "$0" 0 "NETWORK" "dhcpcd unavailable; using udhcpc"
		udhcpc -i "$IFCE" -b -q >/dev/null 2>&1
	else
		LOG_ERROR "$0" 0 "NETWORK" "No DHCP client is available"
		FAIL_WITH "DHCP_FAILED" "$RC_DHCP_FAILED"
		return $?
	fi

	I=0
	while [ "$I" -lt 20 ]; do
		IP=$(ip -4 -o addr show dev "$IFCE" 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
		[ -n "$IP" ] && return 0

		# If we are using wpa_supplicant and it died or deauthed somehow
		# we'll just classify as invalid password/auth issue... So annoying!
			if [ "$IFCE" = "eth0" ] || WPA_RUNNING; then
				# still running, ok
				:
		else
			if [ -n "$PASS" ]; then
				LOG_ERROR "$0" 0 "NETWORK" "Authentication failed during DHCP (wpa_supplicant not running)"
				FAIL_WITH "INVALID_PASSWORD" "$RC_INVALID_PASSWORD"
				return $?
			fi
		fi

		I=$((I + 1))
		sleep 1
	done

	LOG_ERROR "$0" 0 "NETWORK" "DHCP failed"
	FAIL_WITH "DHCP_FAILED" "$RC_DHCP_FAILED"
	return $?
}

IP_STATIC() {
	NET_STATUS "WAITING_IP"

	ip addr flush dev "$IFCE" 2>/dev/null
	ip route del default dev "$IFCE" 2>/dev/null
	ip addr add "$ADDR"/"$SUBN" dev "$IFCE" 2>/dev/null
	ip route add default via "$GATE" dev "$IFCE" 2>/dev/null

	IP=$(ip -4 -o addr show dev "$IFCE" 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
	[ -n "$IP" ] || FAIL_WITH "FAILED" "$RC_FAIL"
}

VALIDATE_NETWORK() {
	NET_STATUS "VALIDATING"
	[ -n "$DDNS" ] && [ ! -s "$RESOLV_CONF" ] && printf "nameserver %s\n" "$DDNS" >"$RESOLV_CONF"

	for TGT in "$DDNS" 1.1.1.1 8.8.8.8; do
		[ -n "$TGT" ] || continue

		if ping -q -c1 -w2 "$TGT" >/dev/null 2>&1; then
			if [ -n "$GATE" ]; then
				if arping -c1 -w1 "$GATE" >/dev/null 2>&1; then
					LOG_INFO "$0" 0 "NETWORK" "Gateway reachable via ARP"
				else
					LOG_WARN "$0" 0 "NETWORK" "Gateway did not respond to ARP"
				fi
			fi

			SET_VAR "config" "network/address" "$IP"
			LOG_SUCCESS "$0" 0 "NETWORK" "$(printf "Network is now active (%s)" "$IP")"

			return 0
		fi
	done

	# Public ICMP is often filtered.  An associated interface with carrier
	# and a valid IPv4 lease is still a healthy local connection and should
	# not be torn down merely because an external host did not answer ping.
	if [ -n "$IP" ] &&
		[ "$(cat "/sys/class/net/$IFCE/carrier" 2>/dev/null)" = "1" ]; then
		SET_VAR "config" "network/address" "$IP"
		LOG_WARN "$0" 0 "NETWORK" "External ping validation failed; retaining the active local link"
		LOG_SUCCESS "$0" 0 "NETWORK" "$(printf "Network link is active (%s)" "$IP")"
		return 0
	fi

	LOG_ERROR "$0" 0 "NETWORK" "No active network connection"
	FAIL_WITH "FAILED" "$RC_FAIL"
	return $?
}

TRY_CONNECT() {
	[ -z "$SSID" ] && [ "$IFCE" != "eth0" ] && return 0

	rfkill unblock all 2>/dev/null

	RESTORE_HOSTNAME
	DESTROY_DHCPCD

	if [ ! -d "/sys/class/net/$IFCE" ]; then
		LOG_ERROR "$0" 0 "NETWORK" "$(printf "Network interface is missing: %s" "$IFCE")"
		FAIL_WITH "FAILED" "$RC_FAIL"
		return $?
	fi

	iw dev "$IFCE" disconnect 2>/dev/null
	ip addr flush dev "$IFCE" 2>/dev/null
	ip route del default dev "$IFCE" 2>/dev/null

	if ! CALCULATE_IAID; then
		LOG_ERROR "$0" 0 "NETWORK" "Failed to calculate the DHCP client identifier"
		FAIL_WITH "FAILED" "$RC_FAIL"
		return $?
	fi

	if ! ip link set dev "$IFCE" up 2>/dev/null; then
		LOG_ERROR "$0" 0 "NETWORK" "$(printf "Failed to bring interface up: %s" "$IFCE")"
		FAIL_WITH "FAILED" "$RC_FAIL"
		return $?
	fi

	iw dev "$IFCE" set power_save off 2>/dev/null
	sleep 1

	WIFI_CONFIG || return $?

	if [ "$TYPE" -eq 0 ]; then
		IP_DHCP || return $?
	else
		IP_STATIC || return $?
	fi

	sleep 1

	VALIDATE_NETWORK
}

case "$1" in
	disconnect)
		DESTROY_DHCPCD
		NET_STATUS_CLEAR

		iw dev "$IFCE" disconnect 2>/dev/null
		: >"$WPA_CONFIG" 2>/dev/null

		LOG_INFO "$0" 0 "NETWORK" "$(printf "Setting '%s' device down" "$IFCE")"
		ip addr flush dev "$IFCE" 2>/dev/null
		ip route del default dev "$IFCE" 2>/dev/null
		ip link set dev "$IFCE" down 2>/dev/null

		LOG_INFO "$0" 0 "NETWORK" "Stopping Network Services"
		/opt/muos/script/web/service.sh stopall &

		LOG_INFO "$0" 0 "NETWORK" "Stopping Keepalive Script"
		killall -9 keepalive.sh 2>/dev/null
		/opt/muos/script/device/network.sh unload
		;;

	connect)
		case "$(GET_VAR "device" "board/name")" in
			rg* | mgx* | rk* | tui*)
				if ! /opt/muos/script/device/network.sh load; then
					LOG_WARN "$0" 0 "NETWORK" "Initial network module load did not produce an interface"
				fi
				;;
			*) ;;
		esac
		REFRESH_IFACE

		NET_STATUS "ASSOCIATING"

		RETRY_CURR=0
		RELOAD_DONE=0
		while [ "$RETRY_CURR" -lt "$RETRIES" ]; do
			if ! WAIT_FOR_IFACE "$IFCE" 5 && [ "$RELOAD_DONE" -eq 0 ]; then
				LOG_WARN "$0" 0 "NETWORK" "Interface missing; attempting one network module reload"
				/opt/muos/script/device/network.sh reload
				REFRESH_IFACE
				RELOAD_DONE=1
			fi

			if WAIT_FOR_IFACE_READY "$IFCE" 5; then
				TRY_CONNECT
				RC=$?
			else
				LOG_ERROR "$0" 0 "NETWORK" "$(printf "Network interface is not ready: %s" "$IFCE")"
				FAIL_WITH "FAILED" "$RC_FAIL"
				RC=$?
			fi

			if [ "$RC" -eq "$RC_OK" ]; then
				LOG_SUCCESS "$0" 0 "NETWORK" "Network Connected Successfully"

				LOG_INFO "$0" 0 "NETWORK" "Starting Keepalive Script"
				killall -9 keepalive.sh 2>/dev/null
				/opt/muos/script/web/keepalive.sh &

				LOG_INFO "$0" 0 "NETWORK" "Starting Enabled Network Services"
				/opt/muos/script/web/service.sh &

				LOG_INFO "$0" 0 "NETWORK" "Restarting Chrony Service"
				/opt/muos/script/init/S00chrony restart

				LOG_INFO "$0" 0 "NETWORK" "Running Chrony Time Sync"
				chronyc burst 4/4
				sleep 2
				chronyc -a makestep

				NET_STATUS "CONNECTED"
				exit 0
			fi

			case "$RC" in
				"$RC_INVALID_PASSWORD")
					LOG_ERROR "$0" 0 "NETWORK" "Invalid WiFi password"
					NET_STATUS "INVALID_PASSWORD"
					sleep 2
					NET_STATUS_CLEAR
					exit 1
					;;
				"$RC_AP_NOT_FOUND")
					LOG_ERROR "$0" 0 "NETWORK" "Access point not found"
					NET_STATUS "AP_NOT_FOUND"
					sleep 2
					NET_STATUS_CLEAR
					exit 1
					;;
				"$RC_WPA_START_FAILED")
					LOG_ERROR "$0" 0 "NETWORK" "wpa_supplicant start failed"
					NET_STATUS "WPA_START_FAILED"
					sleep 2
					NET_STATUS_CLEAR
					exit 1
					;;
			esac

			RETRY_CURR=$((RETRY_CURR + 1))
			LOG_WARN "$0" 0 "NETWORK" "$(printf "Retrying Network Connection (%s/%s)" "$RETRY_CURR" "$RETRIES")"
			sleep "$RETRY_DELAY"
		done

		LOG_ERROR "$0" 0 "NETWORK" "All Connection Attempts Failed"
		NET_STATUS "FAILED"
		sleep 2
		NET_STATUS_CLEAR
		exit 1
		;;
esac
