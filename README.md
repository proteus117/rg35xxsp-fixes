# RG35XXSP MustardOS Stability Fixes

Reliable Wi-Fi after boot and resume, plus persistent RetroArch configuration
for the Anbernic RG35XXSP.

## Supported firmware

Target configuration:

- board: `rg35xx-sp`
- version: `2601.0_JACARANDA`
- build: `bc38efa0`

The installer exits without making changes on other boards or builds.

## Installation

Back up the microSD card and mount its ROOTFS partition read-write. Replace
`/path/to/ROOTFS` below with that mount point.

```sh
git clone https://github.com/proteus117/rg35xxsp-fixes.git
cd rg35xxsp-fixes
./verify.sh
sudo ./install.sh --root /path/to/ROOTFS
sudo umount /path/to/ROOTFS
```

Installation creates a timestamped backup under
`/opt/muos/backup/rg35xxsp-fixes`. Unmount any other partitions from the same
card before removing it.

### Restore a backup

```sh
sudo ./restore.sh --root /path/to/ROOTFS \
  /path/to/ROOTFS/opt/muos/backup/rg35xxsp-fixes/BACKUP_NAME
```

## Wi-Fi and networking

- disable unstable RTL8821CS IPS, power-management, and low-power modes;
- wait for the SDIO device and wireless interface before connecting;
- keep the shared Wi-Fi/Bluetooth module resident during normal suspend;
- recover the driver only when it fails to create a wireless interface;
- preserve a healthy local link when public ICMP probes are filtered;
- preserve active connections during scans and across suspend/resume;
- improve WPA validation, association, DHCP, resolver, and retry handling.

Installation enables compatibility mode, a 30-second device wait, three module
and connection attempts, connect-on-boot, connect-on-wake, link monitoring, and
the `1.1.1.1` DNS fallback.

## RetroArch persistence and boot

- enable `config_save_on_exit`;
- preserve the main configuration instead of deleting or rewriting it;
- launch with the explicit persistent configuration path;
- apply launch-specific options as temporary overrides;
- keep RetroAchievements settings in the main configuration;
- remove destructive per-system GBA configuration overlays;
- correct the boot-time binary existence check;
- remove the obsolete RetroFree setting and frontend entry.

## Optional security hardening

Unused OpenSSH, SFTPGo/FileBrowser, Tailscale, ttyd, and Syncthing payloads can
be moved out of their active paths:

```sh
sudo ./install.sh --root /path/to/ROOTFS --with-security-hardening
```

Removed payloads remain in the timestamped backup.

## Safety and privacy

- saved Wi-Fi and RetroAchievements credentials are preserved in place;
- runtime configuration files are never packaged or printed;
- payload hashes, shell syntax, and AArch64 frontend binaries are checked by
  `verify.sh`;
- firmware images, ROMs, saves, logs, device identifiers, experimental changes,
  and work for other handhelds are excluded.

## Documentation

- [Network details](components/network/README.md)
- [RetroArch details](components/retroarch/README.md)
- [Optional security hardening](components/security/README.md)
- [Release scope](docs/SCOPE.md)
- [Source and license notices](NOTICE.md)

## License

GPL-3.0-only. See [LICENSE](LICENSE).

Unofficial community project; not affiliated with or endorsed by MustardOS or
Anbernic.
