# PT952G on OpenWrt mainline (realtek/rtl960x)

This directory contains everything needed to add Youhua **PT952G** (board `PT936G REV1.0`) to the
**realtek/rtl960x** subtarget of OpenWrt main. It is applied on top of a clean upstream checkout by
`.github/workflows/build.yml`.

## Why rtl960x and not econet

The device boots a `RTL9607C/RTL9603C PRELOADER Bismarck3.5` and U-Boot reports `Board:RTL9603C`.
`/proc/cpuinfo` shows a MIPS interAptiv with two VPEs at 950 MHz / 500 MHz, which is exactly the
RTL9603C configuration (950 + 500). It is **not** an EN7526FU/TcBoot machine, so the `econet`
target files kept elsewhere in this repo do not apply to this hardware.

## Files

| File | Purpose |
|---|---|
| `rtl9603_yhtc_pt952g.dts` | device tree: 256 MB RAM, 256 MB SPI-NAND partition layout, 4× GE switch ports, both PCIe slots |
| `device.mk` | `Device/yhtc_pt952g` block appended to `target/linux/realtek/image/rtl960x.mk` |
| `config.seed` | minimal `.config` selecting `realtek/rtl960x` + this device |

## Partition map (from stock `/proc/mtd`, 128K erase)

| offset | size | name | note |
|---|---|---|---|
| 0x000000 | 0xC0000 | boot | U-Boot, read-only |
| 0x0C0000 | 0x20000 | u-boot-env | |
| 0x0E0000 | 0x20000 | u-boot-env2 | |
| 0x100000 | 0xB00000 | config | stock config |
| 0xC00000 | 0x800000 | k0 | stock kernel, read-only |
| 0x1400000 | 0x1780000 | r0 | stock rootfs, read-only |
| 0x2B80000 | 0x800000 | k1 | **OpenWrt kernel target** |
| 0x3380000 | 0x1780000 | r1 | **OpenWrt rootfs target** |
| 0x4B00000 | 0x3000000 | osgi | stock |
| 0x7B00000 | 0x8000000 | app | stock |

Bank A (`k0`/`r0`) stays untouched; only bank B is written once flashing is attempted.

## Current stage

Only initramfs booting is validated as a concept. The image is loaded over TFTP from U-Boot
(`tftpboot` + `bootm`), nothing is written to flash:

```
setenv ipaddr 192.168.1.3
setenv serverip 192.168.1.7
tftpboot 0x83000000 openwrt-...-initramfs-kernel.bin
bootm 0x83000000
```

U-Boot has `bootdelay=1`, so the autoboot prompt window is one second.