#!/bin/sh

. /opt/muos/script/var/func.sh

FORCE_COPY=0
[ "$1" = "FORCE_COPY" ] && FORCE_COPY=1

RA_CONF="$MUOS_SHARE_DIR/info/config/retroarch.cfg"
RA_DEFAULT="$MUOS_SHARE_DIR/emulator/retroarch/retroarch.default.cfg"

if [ "$FORCE_COPY" -eq 1 ] || [ ! -f "$RA_CONF" ]; then
	cp -f "$RA_DEFAULT" "$RA_CONF"
fi

GLOBAL_SHADER="$MUOS_SHARE_DIR/info/config/global.glslp"

if [ "$FORCE_COPY" -eq 1 ] || [ ! -f "$GLOBAL_SHADER" ]; then
	cp -f "$DEVICE_CONTROL_DIR/global.glslp" "$GLOBAL_SHADER"
fi
