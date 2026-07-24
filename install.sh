#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
set -eu

fail() {
	printf 'ERROR: %s\n' "$*" >&2
	exit 1
}

log() {
	printf '%s\n' "$*"
}

usage() {
	cat <<'EOF'
Usage: install.sh --root ROOTFS [--with-security-hardening]

Installs the verified RG35XXSP network and RetroArch fixes into an offline,
writable MustardOS ROOTFS. Remote-admin payloads are moved aside only when the
explicit security option is supplied.
EOF
}

ROOT=""
WITH_SECURITY=0

while [ "$#" -gt 0 ]; do
	case "$1" in
		--root)
			[ "$#" -ge 2 ] || fail "--root requires a path"
			ROOT=$2
			shift 2
			;;
		--with-security-hardening)
			WITH_SECURITY=1
			shift
			;;
		-h | --help)
			usage
			exit 0
			;;
		*)
			fail "unknown argument: $1"
			;;
	esac
done

[ "$(id -u)" -eq 0 ] || fail "run this installer as root"
[ -n "$ROOT" ] || fail "--root is required"
[ -d "$ROOT" ] || fail "ROOTFS directory does not exist: $ROOT"
ROOT=$(CDPATH= cd "$ROOT" && pwd -P)

SCRIPT_DIR=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
NETWORK_DIR="$SCRIPT_DIR/components/network"
RETRO_DIR="$SCRIPT_DIR/components/retroarch"
SECURITY_DIR="$SCRIPT_DIR/components/security"

target_path() {
	REL=$1
	case "$REL" in
		"" | /* | *".."*) fail "unsafe relative path: $REL" ;;
	esac
	printf '%s/%s\n' "${ROOT%/}" "$REL"
}

BOARD_FILE=$(target_path "opt/muos/device/config/board/name")
VERSION_FILE=$(target_path "opt/muos/config/system/version")
BUILD_FILE=$(target_path "opt/muos/config/system/build")

[ -f "$BOARD_FILE" ] || fail "missing MustardOS board identity"
[ "$(sed -n '1p' "$BOARD_FILE")" = "rg35xx-sp" ] ||
	fail "target is not an RG35XXSP"
[ -f "$VERSION_FILE" ] || fail "missing MustardOS version"
[ "$(sed -n '1p' "$VERSION_FILE")" = "2601.0_JACARANDA" ] ||
	fail "unsupported MustardOS version"
[ -f "$BUILD_FILE" ] || fail "missing MustardOS build"
[ "$(sed -n '1p' "$BUILD_FILE")" = "bc38efa0" ] ||
	fail "unsupported MustardOS build"

if [ "$WITH_SECURITY" -eq 1 ] && [ "$ROOT" = "/" ]; then
	fail "security hardening requires an offline mounted ROOTFS"
fi

WRITE_TEST=$(mktemp "$(target_path "opt/muos")/.rg35xxsp-fixes-write.XXXXXX") ||
	fail "ROOTFS is not writable; remount it read-write first"
rm -f "$WRITE_TEST"

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
BACKUP=$(target_path "opt/muos/backup/rg35xxsp-fixes/$STAMP-$$")
ORIGINAL="$BACKUP/original"
TOUCHED="$BACKUP/touched-paths.txt"
CREATED="$BACKUP/created-paths.txt"
mkdir -p "$ORIGINAL"
: >"$TOUCHED"
: >"$CREATED"

{
	printf 'board=rg35xx-sp\n'
	printf 'version=2601.0_JACARANDA\n'
	printf 'build=bc38efa0\n'
	printf 'security_hardening=%s\n' "$WITH_SECURITY"
} >"$BACKUP/install-metadata.txt"

mark_touched() {
	REL=$1
	grep -Fqx "$REL" "$TOUCHED" 2>/dev/null && return 1
	printf '%s\n' "$REL" >>"$TOUCHED"
	return 0
}

backup_once() {
	REL=$1
	mark_touched "$REL" || return 0
	SRC=$(target_path "$REL")

	if [ -e "$SRC" ] || [ -L "$SRC" ]; then
		DST="$ORIGINAL/$REL"
		mkdir -p "$(dirname "$DST")"
		cp -a "$SRC" "$DST"
	else
		printf '%s\n' "$REL" >>"$CREATED"
	fi
}

install_payload() {
	SOURCE=$1
	REL=$2
	MODE=$3
	OWNER=$4
	GROUP=$5

	[ -f "$SOURCE" ] || fail "missing repository payload: $SOURCE"
	DEST=$(target_path "$REL")
	[ ! -d "$DEST" ] || fail "target path is unexpectedly a directory: $REL"
	backup_once "$REL"
	mkdir -p "$(dirname "$DEST")"
	TEMP="${DEST}.rg35xxsp-new.$$"
	install -m "$MODE" "$SOURCE" "$TEMP"
	chown "$OWNER:$GROUP" "$TEMP"
	mv -f "$TEMP" "$DEST"
	log "Installed $REL"
}

write_setting() {
	REL=$1
	VALUE=$2
	DEST=$(target_path "opt/muos/config/$REL")
	backup_once "opt/muos/config/$REL"
	mkdir -p "$(dirname "$DEST")"
	TEMP="${DEST}.rg35xxsp-new.$$"
	printf '%s\n' "$VALUE" >"$TEMP"
	chmod 0755 "$TEMP"
	chown 1000:1000 "$TEMP"
	mv -f "$TEMP" "$DEST"
	log "Set non-secret network setting: $REL"
}

install_dhcpcd_policy() {
	REL="etc/dhcpcd.conf"
	DEST=$(target_path "$REL")
	IAID=""
	if [ -f "$DEST" ]; then
		IAID=$(sed -n 's/^iaid[[:space:]]\([0-9][0-9]*\)$/\1/p' "$DEST" | tail -n 1)
	fi

	backup_once "$REL"
	TEMP="${DEST}.rg35xxsp-new.$$"
	install -m 0644 "$NETWORK_DIR/dhcpcd.conf" "$TEMP"
	if [ -n "$IAID" ]; then
		printf 'iaid %s\n' "$IAID" >>"$TEMP"
	fi
	chown 1000:1000 "$TEMP"
	mv -f "$TEMP" "$DEST"
	log "Installed DHCP policy (device-derived IAID not distributed)"
}

ensure_resolver_link() {
	REL="etc/resolv.conf"
	DEST=$(target_path "$REL")
	if [ -L "$DEST" ] && [ "$(readlink "$DEST")" = "../tmp/resolv.conf" ]; then
		return 0
	fi
	[ ! -d "$DEST" ] || fail "resolver path is unexpectedly a directory"
	backup_once "$REL"
	rm -f "$DEST"
	ln -s "../tmp/resolv.conf" "$DEST"
	log "Restored runtime resolver symlink"
}

set_config_key() {
	REL=$1
	KEY=$2
	VALUE=$3
	MODE=$4
	OWNER=$5
	GROUP=$6
	DEST=$(target_path "$REL")

	[ -f "$DEST" ] || fail "missing RetroArch configuration: $REL"
	backup_once "$REL"
	TEMP="${DEST}.rg35xxsp-new.$$"
	awk -v key="$KEY" -v value="$VALUE" '
		BEGIN { found = 0 }
		$0 ~ "^[[:space:]]*" key "[[:space:]]*=" {
			if (!found) {
				printf "%s = \"%s\"\n", key, value
				found = 1
			}
			next
		}
		{ print }
		END {
			if (!found)
				printf "%s = \"%s\"\n", key, value
		}
	' "$DEST" >"$TEMP"
	chmod "$MODE" "$TEMP"
	chown "$OWNER:$GROUP" "$TEMP"
	mv -f "$TEMP" "$DEST"
	log "Set RetroArch key: $KEY"
}

remove_file() {
	REL=$1
	DEST=$(target_path "$REL")
	if [ ! -e "$DEST" ] && [ ! -L "$DEST" ]; then
		return 0
	fi
	[ ! -d "$DEST" ] || fail "refusing to remove unexpected directory: $REL"
	backup_once "$REL"
	rm -f "$DEST"
	log "Removed obsolete file: $REL"
}

remove_config_link() {
	REL=$1
	DEST=$(target_path "$REL")
	if [ -L "$DEST" ]; then
		backup_once "$REL"
		rm -f "$DEST"
		log "Removed obsolete configuration symlink: $REL"
	elif [ -e "$DEST" ]; then
		log "Preserved non-symlink runtime path: $REL"
	fi
}

move_security_path() {
	REL=$1
	SRC=$(target_path "$REL")
	if [ ! -e "$SRC" ] && [ ! -L "$SRC" ]; then
		log "Already absent: $REL"
		return 0
	fi
	mark_touched "$REL" || fail "duplicate security path: $REL"
	DST="$ORIGINAL/$REL"
	mkdir -p "$(dirname "$DST")"
	mv "$SRC" "$DST"
	log "Moved optional remote-admin payload to backup: $REL"
}

log "Installing verified RG35XXSP network payload..."
find "$NETWORK_DIR/overlay" -type f | while IFS= read -r SOURCE; do
	REL=${SOURCE#"$NETWORK_DIR/overlay/"}
	case "$REL" in
		etc/modprobe.d/*) MODE=0644 ;;
		*) MODE=0755 ;;
	esac
	install_payload "$SOURCE" "$REL" "$MODE" 1000 1000
done

install_dhcpcd_policy
ensure_resolver_link
while IFS='|' read -r REL VALUE || [ -n "$REL" ]; do
	case "$REL" in "" | \#*) continue ;; esac
	write_setting "$REL" "$VALUE"
done <"$NETWORK_DIR/settings.tsv"

log "Installing verified RG35XXSP RetroArch payload..."
find "$RETRO_DIR/overlay" -type f | while IFS= read -r SOURCE; do
	REL=${SOURCE#"$RETRO_DIR/overlay/"}
	install_payload "$SOURCE" "$REL" 0755 1000 1000
done
install_payload "$RETRO_DIR/prebuilt/libmuxmod.so" \
	"opt/muos/frontend/lib/libmuxmod.so" 0755 1000 1000
install_payload "$RETRO_DIR/prebuilt/libmuxcom.so" \
	"opt/muos/frontend/lib/libmuxcom.so" 0755 1000 1000

RA_DEFAULT="opt/muos/share/emulator/retroarch/retroarch.default.cfg"
RA_CONFIG="opt/muos/share/info/config/retroarch.cfg"
if [ ! -f "$(target_path "$RA_CONFIG")" ]; then
	backup_once "$RA_CONFIG"
	cp "$(target_path "$RA_DEFAULT")" "$(target_path "$RA_CONFIG")"
	chmod 0755 "$(target_path "$RA_CONFIG")"
	chown 0:0 "$(target_path "$RA_CONFIG")"
fi
set_config_key "$RA_DEFAULT" "config_save_on_exit" "true" 0755 1000 1000
set_config_key "$RA_CONFIG" "config_save_on_exit" "true" 0755 0 0

while IFS='|' read -r KEY VALUE || [ -n "$KEY" ]; do
	case "$KEY" in "" | \#*) continue ;; esac
	set_config_key "$RA_CONFIG" "$KEY" "$VALUE" 0755 0 0
done <"$RETRO_DIR/achievement-settings.tsv"

for REL in \
	"opt/muos/config/settings/advanced/retrofree" \
	"opt/muos/device/control/retroarch.threaded.cfg" \
	"opt/muos/share/info/config/retroarch.cheevos.cfg" \
	"opt/muos/share/theme/MustardOS/glyph/muxtweakadv/retrofree.png" \
	"opt/muos/share/theme/MustardOS/1024x768/glyph/muxtweakadv/retrofree.png" \
	"opt/muos/share/theme/MustardOS/1280x720/glyph/muxtweakadv/retrofree.png" \
	"opt/muos/device/control/ra-config/Beetle GBA.cfg" \
	"opt/muos/share/info/config/Beetle GBA/Beetle GBA.cfg" \
	"opt/muos/device/control/ra-config/VBA Next.cfg" \
	"opt/muos/share/info/config/VBA Next/VBA Next.cfg" \
	"opt/muos/device/control/ra-config/VBA-M.cfg" \
	"opt/muos/share/info/config/VBA-M/VBA-M.cfg" \
	"opt/muos/device/control/ra-config/gpSP.cfg" \
	"opt/muos/share/info/config/gpSP/gpSP.cfg" \
	"opt/muos/device/control/ra-config/mGBA.cfg" \
	"opt/muos/share/info/config/mGBA/mGBA.cfg"; do
	remove_file "$REL"
done

remove_config_link "root/.config/retroarch"
remove_config_link "opt/muos/share/emulator/retroarch/retroarch.cfg"

if [ "$WITH_SECURITY" -eq 1 ]; then
	log "Applying verified optional remote-admin removal..."
	while IFS= read -r REL || [ -n "$REL" ]; do
		case "$REL" in "" | \#*) continue ;; esac
		move_security_path "$REL"
	done <"$SECURITY_DIR/paths.txt"
fi

sync
log "Installation complete."
log "Backup: $BACKUP"
log "Remount the ROOTFS read-only before disconnecting the card."
