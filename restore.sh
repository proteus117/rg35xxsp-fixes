#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
set -eu

fail() {
	printf 'ERROR: %s\n' "$*" >&2
	exit 1
}

usage() {
	printf 'Usage: restore.sh --root ROOTFS BACKUP_DIRECTORY\n'
}

ROOT=""
while [ "$#" -gt 0 ]; do
	case "$1" in
		--root)
			[ "$#" -ge 2 ] || fail "--root requires a path"
			ROOT=$2
			shift 2
			;;
		-h | --help)
			usage
			exit 0
			;;
		*) break ;;
	esac
done

[ "$(id -u)" -eq 0 ] || fail "run this restore tool as root"
[ -n "$ROOT" ] || fail "--root is required"
[ "$#" -eq 1 ] || fail "one backup directory is required"
[ -d "$ROOT" ] || fail "ROOTFS directory does not exist: $ROOT"
[ -d "$1" ] || fail "backup directory does not exist: $1"

ROOT=$(CDPATH= cd "$ROOT" && pwd -P)
BACKUP=$(CDPATH= cd "$1" && pwd -P)
ORIGINAL="$BACKUP/original"
CREATED="$BACKUP/created-paths.txt"
TOUCHED="$BACKUP/touched-paths.txt"
METADATA="$BACKUP/install-metadata.txt"

[ -d "$ORIGINAL" ] || fail "backup has no original tree"
[ -f "$CREATED" ] || fail "backup has no created-path manifest"
[ -f "$TOUCHED" ] || fail "backup has no touched-path manifest"
[ -f "$METADATA" ] || fail "backup has no metadata"
grep -Fqx "board=rg35xx-sp" "$METADATA" ||
	fail "backup is not for the RG35XXSP"
grep -Fqx "build=bc38efa0" "$METADATA" ||
	fail "backup is not for the supported build"

target_path() {
	REL=$1
	case "$REL" in
		"" | /* | *".."*) fail "unsafe backup path: $REL" ;;
	esac
	printf '%s/%s\n' "${ROOT%/}" "$REL"
}

while IFS= read -r REL || [ -n "$REL" ]; do
	[ -n "$REL" ] || continue
	DEST=$(target_path "$REL")
	if [ -d "$DEST" ] && [ ! -L "$DEST" ]; then
		fail "refusing to remove unexpected created directory: $REL"
	fi
	rm -f "$DEST"
done <"$CREATED"

# Remove replaced files and symlinks before copying their originals back. This
# avoids following an installed symlink when the backup contains a regular file.
while IFS= read -r REL || [ -n "$REL" ]; do
	[ -n "$REL" ] || continue
	DEST=$(target_path "$REL")
	SOURCE="$ORIGINAL/$REL"
	if [ -e "$SOURCE" ] || [ -L "$SOURCE" ]; then
		if [ -d "$DEST" ] && [ ! -L "$DEST" ]; then
			[ -d "$SOURCE" ] ||
				fail "restore type mismatch for directory: $REL"
		else
			rm -f "$DEST"
		fi
	fi
done <"$TOUCHED"

cp -a "$ORIGINAL/." "$ROOT/"
sync
printf 'Restored backup: %s\n' "$BACKUP"
printf 'Remount the ROOTFS read-only before disconnecting the card.\n'
