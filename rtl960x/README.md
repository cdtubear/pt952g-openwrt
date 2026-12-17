# PT952G on OpenWrt mainline (realtek/rtl960x)

> **Status (2026-12-17 11:10)**: This tree is the authoritative source for the build tree patches. `config.seed` now pins USB host (kmod-usb2/core/ohci) + ext4 (kmod-fs-ext4/e2fsprogs); `apply_all.sh` pins USB_SUPPORT/PHY config; `files/lib/preinit/79_pt952g_ext4_overlay` formats mtd8 as ext4. Device is currently down (ext4-v2 sysupgrade hang), awaiting power-cycle. See root `README.md` / `docs/PROGRESS-变更文档同步记录.md` for current state. GPON/OMCI/VoIP are out of scope by user decision.

This directory contains everything needed to add Youhua **PT952G** (board `PT936G REV1.0`) to the
**realtek/rtl960x** subtarget of OpenWrt main. It is applied on top of a clean upstream checkout by
`.github/workflows/build.yml`.

> Project status and outstanding issues: see the repository `README.md` and
> `docs/pt952g-usb-progress.md`. Short version: the system runs from NAND bank B with an ext4
> overlay and LuCI, the 4 LAN ports are configured as DSA, **USB host still fails HCRESET** and the
> **LAN data path does not pass frames yet**.

## Why rtl960x and not econet

The device boots a `RTL9607C/RTL9603C PRELOADER Bismarck3.5` and U-Boot reports `Board:RTL9603C`
(that is the family name printed by this silicon; the SoC is **RTL9607C**, subtype 08, rev A).
`/proc/cpuinfo` shows a MIPS interAptiv with `VPE topology {2,2}` at 950 MHz. It is **not** an
EN7526FU/TcBoot machine, so the `econet` target files kept elsewhere in this repo do not apply to
this hardware.

## Files

| File | Purpose |
|---|---|
| `rtl9603_yhtc_pt952g.dts` | device tree: 256 MB RAM, 256 MB SPI-NAND partition layout, 4× GE switch ports, USB EHCI/OHCI, reset button (**current working copy**, 3.6 KB — the 2.1 KB version that sat here earlier was stale) |
| `device.mk` | `Device/yhtc_pt952g` block appended to `target/linux/realtek/image/rtl960x.mk` |
| `config.seed` | minimal `.config` selecting `realtek/rtl960x` + this device |
| `patches/rtl960x_dsa.patch` | 4-port DSA bring-up: `PHYADDRMAX` 3→4, GPHYs out of power-down, forced CPU-port ability |
| `patches/config-6.18` | target kernel config as actually in use (EXT4/JBD2/MBCACHE/CRC16 for the ext4 overlay) |
| `patches/100-mtd-identify-ext4.patch` | goes to `package/system/fstools/patches/` so `rootfs_data` is detected as ext4 |

Build environment (WSL2 distro, apt deps, toolchain, the five traps) is documented in
`docs/pt952g-build-env.md`. The source tree at `/srv/openwrt` is a **local-only git repo with no
remote**; the files above are the ones that must be re-applied to a fresh upstream checkout.

## Partition map (from stock `/proc/mtd`, 128K erase)

| offset | size | name | note |
|---|---|---|---|
| 0x000000 | 0xC0000 | boot | U-Boot, read-only |
| 0x0C0000 | 0x20000 | u-boot-env | |
| 0x0E0000 | 0x20000 | u-boot-env2 | |
| 0x100000 | 0xB00000 | config | stock config |
| 0xC00000 | 0x800000 | k0 | stock kernel, never written |
| 0x1400000 | 0x1780000 | r0 | stock rootfs, never written |
| 0x2B80000 | 0x800000 | k1 | **OpenWrt kernel** |
| 0x3380000 | 0x1780000 | r1 | **OpenWrt rootfs** |
| 0x4B00000 | 0x3000000 | osgi | stock |
| 0x7B00000 | 0x8000000 | app | stock |

Bank A (`k0`/`r0`) stays untouched; only bank B is written.

## Current stage

- Kernel and rootfs are **written to NAND bank B**; U-Boot boots from there by default.
- `/overlay` is **ext4** (19.2 MB). jffs2 always fails on this SPI-NAND with `error -77`, so the
  overlay needs the `fstools` ext4-identify patch plus a pre-formatted ext4 image written to
  `rootfs_data` (see `docs/pt952g-openwrt-install.md`).
- LuCI is installed: `http://192.168.5.1`, `root` / `pt952g123`.
- Reset button works (`gpio1` line 5, GPIO 549, active low).
- Flashing: **serial YMODEM through U-Boot `loady`** is the only reliable path right now.
  `tftpboot` cannot be used from U-Boot (the switch chip is not initialised there, so the LAN ports
  have no link), and LuCI `sysupgrade` waits on the LAN data-path bug.
- Cold boot only: `reboot -f` from OpenWrt leaves the SPL stuck, the board needs a power cycle.

## USB

Both controllers are described in the DTS (`usb@18020200` OHCI, `usb@18021200` EHCI). The vendor
power-up sequence replayed from the Realtek GPL drop gets the controllers to register their buses,
but `HCRESET` never completes (`can't setup: -145`); details, register dumps and the list of
addresses that lock up the bus are in `docs/pt952g-usb-progress.md`.