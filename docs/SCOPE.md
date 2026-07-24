# Release scope

## Supported target

- device: Anbernic RG35XXSP
- board: `rg35xx-sp`
- MustardOS version: `2601.0_JACARANDA`
- MustardOS build: `bc38efa0`

The installer rejects other boards and builds.

## Included

- RTL8821CS power-management policy.
- Seven networking scripts for boot, suspend/resume, scanning, authentication,
  health monitoring, association, and DHCP behavior.
- Non-secret DHCP, DNS, boot, wake, monitor, compatibility, wait, and retry
  settings.
- Five RetroArch control, launch, restore, configuration, and boot scripts.
- Configuration-save behavior and credential-safe RetroAchievements settings.
- Two AArch64 frontend libraries and the corresponding source patch.
- Removal rules for obsolete RetroArch configuration overlays.
- Optional removal rules for unused remote-administration payloads.
- Installation, backup, restoration, and validation tools.

## Deliberately excluded

- Experimental kernel and driver builds.
- Game-distribution and compatibility experiments.
- Whole-card images, partition images, stock archives, and toolchains.
- ROMs, BIOS files, saves, badges, logs, themes, caches, and crash dumps.
- Wi-Fi names and keys.
- RetroAchievements credentials.
- DHCP IAID, MAC addresses, card serials, and other device identifiers.
- Work for handhelds other than the RG35XXSP.

Runtime configuration files containing credentials are edited in place by named
key; they are never packaged or printed.
