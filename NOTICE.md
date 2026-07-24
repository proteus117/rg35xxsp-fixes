# License and upstream notices

The modified firmware scripts and frontend libraries are derived from
MustardOS, which is distributed under GPLv3:

- https://github.com/MustardOS/internal
- https://github.com/MustardOS/frontend

## Frontend source

The frontend source base is commit
`9c949b5b0652cdddb2e7923bbadadaf32fae8871`. The complete source change is in
`components/retroarch/patches/remove-retrofree.patch`; source and build guidance
is in `components/retroarch/BUILDING.md`.

## Prebuilt frontend libraries

The prebuilt AArch64 frontend libraries correspond to the pinned source and
patch above. SHA-256 values and GNU build IDs are documented in
`components/retroarch/README.md`.

## Distribution scope

No stock firmware image, kernel, driver binary, ROM, user configuration,
credential, save, log, or device identifier is included.

Original and modified MustardOS-covered material remains under GPL-3.0-only.
The installation, restoration, and verification tools are also released under
GPL-3.0-only.
