#!/bin/sh

. /opt/muos/script/var/func.sh

FACTORY_RESET=$(GET_VAR "config" "boot/factory_reset")
BOARD_NAME=$(GET_VAR "device" "board/name")

SCN_PATH="/sys/class/net"
RESOLV_CONF="/etc/resolv.conf"

HAS_NETWORK=$(GET_VAR "device" "board/network")
NET_IFACE=$(GET_VAR "device" "network/iface")
NET_NAME=$(GET_VAR "device" "network/name")
DNS_ADDR=$(GET_VAR "config" "network/dns")

NET_COMPAT=$(GET_VAR "config" "settings/network/compat")
MAX_WAIT=$(GET_VAR "config" "settings/network/wait_timer")
MAX_RETRY=$(GET_VAR "config" "settings/network/mod_retry")

# Ensure network interface is never blank at the start...
[ -n "$NET_IFACE" ] || NET_IFACE=$(GET_VAR "device" "network/iface_active")
[ -n "$NET_IFACE" ] || NET_IFACE="wlan0"

FORCE_SDIO_AWAKE() {
	# Keep SDIO from dozing while we bring Wi-Fi up
	for P in /sys/bus/sdio/devices/*/power/control; do
		[ -f "$P" ] || continue
		echo on >"$P"
	done
}

DISABLE_RTL_POWER_SAVE() {
	[ "$NET_NAME" = "8821cs" ] || return 0

	# The vendor driver defaults to IPS_NORMAL and PS_MODE_MAX.  Apply
	# the stable values again after probe in case the module was loaded
	# before userspace processed the modprobe configuration.
	for PARAM in rtw_power_mgnt rtw_ips_mode rtw_low_power; do
		PARAM_PATH="/sys/module/$NET_NAME/parameters/$PARAM"
		[ -w "$PARAM_PATH" ] || continue
		printf "0\n" >"$PARAM_PATH"
	done
}

WAIT_FOR_SDIO() {
	I=0
	while [ "$I" -lt "${MAX_WAIT:-5}" ]; do
		[ -d "/sys/bus/mmc/devices/mmc2:0001" ] && return 0

		I=$((I + 1))
		sleep 1
	done

	return 1
}

WAIT_FOR_IFACE() {
	W_IFACE=$1

	I=0
	while [ "$I" -lt "${MAX_WAIT:-5}" ]; do
		# Honour explicit iface if it exists
		if [ -n "$W_IFACE" ] && [ -d "$SCN_PATH/$W_IFACE" ]; then
			printf "%s" "$W_IFACE"
			return 0
		fi

		case "$W_IFACE" in
			eth*)
				for N in "$SCN_PATH"/eth*; do
					[ -d "$N" ] || continue
					printf "%s" "${N##*/}"
					return 0
				done
				;;
			*)
				# A missing Wi-Fi interface must not silently fall back to
				# an unrelated Ethernet or USB-gadget interface.
				if [ -d "$SCN_PATH/wlan0" ]; then
					printf "%s" "wlan0"
					return 0
				fi

				for N in "$SCN_PATH"/wlan*; do
					[ -d "$N" ] || continue
					printf "%s" "${N##*/}"
					return 0
				done
				;;
		esac

		I=$((I + 1))
		sleep 1
	done

	return 1
}

LOAD_NETWORK() {
	[ "$HAS_NETWORK" -eq 0 ] && return 0

	# Reset a stale RG module only when it failed to create a wireless
	# interface.  Reloading a healthy module breaks reconnects and also
	# disrupts Bluetooth on H700 devices that share the same chipset.
	if grep -qw "^$NET_NAME" /proc/modules; then
		case "$BOARD_NAME" in
			rg*)
				HAS_WLAN_IFACE=0
				for N in "$SCN_PATH"/wlan*; do
					[ -d "$N" ] || continue
					HAS_WLAN_IFACE=1
					break
				done

				if [ "$HAS_WLAN_IFACE" -eq 0 ]; then
					LOG_WARN "$0" 0 "NETWORK" "Resetting network module with no wireless interface"
					modprobe -qr "$NET_NAME" || return 1
					sleep 1
				fi
				;;
		esac
	fi

	FORCE_SDIO_AWAKE

	case "$BOARD_NAME" in
		rg*)
			if ! grep -qw "^$NET_NAME" /proc/modules; then
				modprobe -q "$NET_NAME" || return 1
			fi
			;;
		mgx* | tui*)
			# Can't "force" the module to load on TrimUI devices because otherwise it gets cranky
			modprobe -q "$NET_NAME" || return 1
			;;
		rk*)
			# For USB WiFi adapters using 'wext' extensions, ensure cfg80211
			# is loaded first if it exists (might be built-in or not needed)
			modprobe -q cfg80211
			;;
	esac

	# On certain devices we have to actually wait for the SDIO controller
	# to finish initialising because, that's right, the Wi-Fi chip is
	# controlled by the fucking SDIO controller... so wait for `mmc2` after
	# we modprobe the network module!
	if [ "$NET_COMPAT" -eq 1 ]; then
		case "$BOARD_NAME" in
			rg*) WAIT_FOR_SDIO || return 1 ;;
		esac
	fi
	FORCE_SDIO_AWAKE

	if NET_IFACE_TMP=$(WAIT_FOR_IFACE "$NET_IFACE"); then
		NET_IFACE="$NET_IFACE_TMP"
	else
		LOG_ERROR "$0" 0 "NETWORK" "No network interface appeared after loading the module"
		return 1
	fi

	SET_VAR "device" "network/iface_active" "$NET_IFACE"
	DISABLE_RTL_POWER_SAVE

	# Bring the interface up and disable Wi-Fi powersave if phy80211 present
	ip link set "$NET_IFACE" up || return 1
	[ -L "$SCN_PATH/$NET_IFACE/phy80211" ] && iw dev "$NET_IFACE" set power_save off

	# resolv.conf is a symlink into /tmp.  Seed an empty target without
	# replacing that symlink, then let the DHCP client update it.
	if [ -n "$DNS_ADDR" ] && [ ! -s "$RESOLV_CONF" ]; then
		printf "nameserver %s\n" "$DNS_ADDR" >"$RESOLV_CONF"
	fi

	return 0
}

UNLOAD_NETWORK() {
	[ "$HAS_NETWORK" -eq 0 ] && return 0

	[ -n "$NET_IFACE" ] && [ -d "$SCN_PATH/$NET_IFACE" ] && {
		iw dev "$NET_IFACE" disconnect
		ip link set "$NET_IFACE" down
	}

	# Keep the shared wireless/Bluetooth module resident on H700 systems.
	case "$BOARD_NAME" in
		rg*) ;;
		*)
			if grep -qw "^$NET_NAME" /proc/modules; then
				modprobe -qr "$NET_NAME"
				sleep 1
			fi
			;;
	esac

	case "$BOARD_NAME" in
		mgx* | tui*)
			# Remove the stupid leftover xradio modules
			modprobe -qr "xradio_mac"
			;;
	esac

	return 0
}

RELOAD_NETWORK() {
	[ "$HAS_NETWORK" -eq 0 ] && return 0

	# We reload the driver a couple of times because sometimes the
	# RTL really wants to sleep.  It's okay to bully the hardware!
	I=0
	while [ "$I" -lt "${MAX_RETRY:-1}" ]; do
		UNLOAD_NETWORK
		sleep 1

		LOAD_NETWORK && return 0

		I=$((I + 1))
	done

	sleep 1
	return 1
}

if [ "$FACTORY_RESET" -eq 0 ]; then
	case "$1" in
		load) [ "$HAS_NETWORK" -eq 1 ] && LOAD_NETWORK ;;
		unload) [ "$HAS_NETWORK" -eq 1 ] && UNLOAD_NETWORK ;;
		reload) [ "$HAS_NETWORK" -eq 1 ] && RELOAD_NETWORK ;;
		*) echo "Usage: $0 {load|unload|reload}" >&2 && exit 1 ;;
	esac
fi
