# Network stability fixes

## Symptoms addressed

- Wi-Fi does not consistently connect during boot.
- Connections drop during idle periods.
- Resume does not reliably restore networking.
- Network scans interrupt an active connection.
- A failed public ping causes a healthy local link to be torn down.

## Causes

1. The vendor RTL8821CS driver entered unstable idle power states.
2. Boot and resume could proceed before the SDIO device exposed `wlan0`.
3. Normal disconnect/suspend paths repeatedly unloaded a module shared with
   Bluetooth.
4. The keepalive process destroyed a healthy associated link when public ICMP
   was blocked.
5. Scanning and resolver handling could disturb an already active connection.
6. Connection failures were flattened into misleading password failures.

## Files

`overlay/` mirrors the installation paths. File integrity is covered by
`PAYLOAD_SHA256SUMS`.

`dhcpcd.conf` contains the generic DHCP policy and intentionally omits the
device-derived IAID. The network script derives that value from the local
interface when it connects.

`settings.tsv` contains only non-secret networking values. SSID and password
paths are not included.
