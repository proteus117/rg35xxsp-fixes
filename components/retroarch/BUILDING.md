# Rebuilding the frontend libraries

The prebuilt libraries correspond to the official MustardOS frontend at this
exact source revision:

```sh
git clone https://github.com/MustardOS/frontend.git
cd frontend
git checkout 9c949b5b0652cdddb2e7923bbadadaf32fae8871
git apply ../components/retroarch/patches/remove-retrofree.patch
```

Use the MustardOS AArch64 Buildroot toolchain and target libraries matching
build `bc38efa0`, then follow the upstream build system with device target
`ARM64_A53`. The relevant output files are:

```text
bin/lib/libmuxmod.so
bin/lib/libmuxcom.so
```

Only `module/muxtweakadv.c` and `module/ui/ui_muxshare.h` differ from the pinned
upstream source. The patch removes the obsolete RetroFree state handling and UI
entry.
