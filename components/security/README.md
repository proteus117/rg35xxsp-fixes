# Optional remote-admin removal

The hardening profile removes the remote administration payloads listed in
`paths.txt`. These optional services are not dependencies of boot, Wi-Fi, NTP,
RetroArch, RetroAchievements, native cloud sync, downloads, or ordinary
gameplay.

Because removal is a separate security choice, `install.sh` performs it only
with `--with-security-hardening`, only against an offline mounted ROOTFS, and
only for the exact listed paths. Existing files are moved into the installer's
timestamped backup rather than irreversibly erased.

Menu entries may remain inert in the frontend. A firmware update can restore
these payloads, so recheck after updating.
