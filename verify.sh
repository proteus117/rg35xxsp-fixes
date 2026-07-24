#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
set -eu

fail() {
	printf 'ERROR: %s\n' "$*" >&2
	exit 1
}

REPO=$(CDPATH= cd "$(dirname "$0")" && pwd -P)
cd "$REPO"

sha256sum -c PAYLOAD_SHA256SUMS

find . -type f -name '*.sh' -not -path './.git/*' -exec sh -n {} \;

for LIB in components/retroarch/prebuilt/libmuxmod.so \
	components/retroarch/prebuilt/libmuxcom.so; do
	file "$LIB" | grep -Fq "ARM aarch64" ||
		fail "frontend library is not AArch64: $LIB"
done

find . -type f -not -name '*.so' -not -path './.git/*' -exec sh -c '
	for FILE do
		if LC_ALL=C grep -n "[^	 -~]" "$FILE" >/dev/null 2>&1; then
			printf "Non-ASCII text: %s\n" "$FILE" >&2
			exit 1
		fi
	done
' sh {} +

TOKEN_PREFIX=$(printf '%s%s' 'github_' 'pat_')
OTHER_DEVICE=$(printf 'R%sS' '36')
CHEEVOS_SECRET=$(printf '%s_%s' 'cheevos' 'password')

for NEEDLE in "$TOKEN_PREFIX" "$OTHER_DEVICE" "$CHEEVOS_SECRET"; do
	if grep -RInF --exclude='*.so' --exclude-dir='.git' "$NEEDLE" .; then
		fail "forbidden secret or cross-device marker found"
	fi
done

if find . -type f \( -name '*.img' -o -name '*.ko' -o -name 'retroarch.cfg' \) \
	-not -path './.git/*' | grep -q .; then
	fail "firmware image, kernel module, or private runtime config found"
fi

if grep -Eq '^iaid[[:space:]]+[0-9]+' components/network/dhcpcd.conf; then
	fail "device-specific DHCP IAID found"
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	git diff --check
fi

printf 'Repository validation passed.\n'
