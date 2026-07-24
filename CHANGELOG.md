# Changelog

## Initial release - 2026-07-24

### Networking

- Stabilized RTL8821CS power behavior.
- Added SDIO and wireless-interface readiness checks.
- Improved association, DHCP, retry, and status handling.
- Preserved healthy local links when public ICMP probes fail.
- Preserved active connections during scans and suspend/resume cycles.
- Added credential-safe DHCP, DNS, boot, wake, monitor, compatibility, wait,
  and retry settings.

### RetroArch

- Preserved the main RetroArch configuration across launches and restarts.
- Enabled configuration saving on exit.
- Added explicit persistent configuration paths and temporary launch overrides.
- Corrected the boot-time RetroArch binary existence check.
- Removed destructive per-system overlays and the obsolete RetroFree option.
- Included credential-safe RetroAchievements presentation settings.

### Packaging and safety

- Added target validation, timestamped backups, and rollback support.
- Added the optional remote-admin hardening profile.
- Added exact payload hashes and corresponding frontend source provenance.
- Excluded firmware images, runtime data, credentials, identifiers, and
  experimental artifacts.
