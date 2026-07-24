# RetroArch persistence fixes

The shell payload under `overlay/` preserves the main configuration and passes
its path explicitly to RetroArch, preventing boot and launcher scripts from
replacing saved settings. File integrity is covered by `PAYLOAD_SHA256SUMS`.

The installer changes `config_save_on_exit` to `true` in both the default and
runtime configurations. It merges only the credential-free entries in
`achievement-settings.tsv`. Credential fields are never packaged or printed.

It also removes obsolete RetroFree, threaded sidecar, RetroAchievements
sidecar, theme-icon, and per-core GBA overlay files.

## Frontend artifacts

The installed frontend UI no longer exposes RetroFree:

| File | SHA-256 | GNU build ID |
| --- | --- | --- |
| `libmuxmod.so` | `3f2546c61148dfbcd6d6e24ea2af2b9abb0d0ef87ded74d601518a4ae07db019` | `3d2ad24803ea837779db06b896fe9dfbd0946e27` |
| `libmuxcom.so` | `49647d17499d38229ea0533adcf53f4587a7106663c0942d60f5fe7b1533cb6f` | `af1da9c3ea93d94d2efe117395c33afd706d7858` |

Both are 64-bit AArch64 shared objects. See `BUILDING.md` and
`patches/remove-retrofree.patch` for corresponding source.
