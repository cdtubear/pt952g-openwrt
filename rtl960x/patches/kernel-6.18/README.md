# kernel-6.18 —— USB2（SWAP_IO_SPACE）这批改动

2026-12-14 第 11/12 版验证通过。目标是在 PT952G（RTL9607C rev A）上让片内
USB2 控制器工作，同时不破坏已跑通的 4 个 LAN 口。

## 关键结论

这颗 SoC 的 USB2 控制器**只接受字节交换的 MMIO 访问**：

- `HcPeriodicStart`(0x20240) 只吃高半字
- `PORTSC`(0x21244) / `CONFIGFLAG`(0x21240) 任何小端写法都写不进
- 先写 `0x20234=0x2edf` 再 rebind，驱动读回变成 `27382edf`

所以启用 `CONFIG_SWAP_IO_SPACE`，通用 `ehci-platform` / `ohci-platform` 直接可用
（与 OpenWrt PR #25705 同路）。代价是全局翻转，所有 `readl/writel` 摸 SoC 寄存器的
驱动都要改 `__raw_*` 或用 `REGMAP_ENDIAN_BIG` 抵消。

## 两个补丁（内核核心文件，走 `patches-6.18/`）

| 补丁 | 作用 |
|---|---|
| `827-mips-rtl960x-enable-swap-io-space.patch` | `arch/mips/Kconfig` 的 `MACH_REALTEK_RTL` 加 `select SWAP_IO_SPACE` |
| `828-reset-simple-use-raw-accessors.patch` | `drivers/reset/reset-simple.c` 的 `readl/writel` → `__raw_*` |
| `830-mtd-nand-ecc-realtek-regmap-big-endian.patch` | `drivers/mtd/nand/ecc-realtek.c` 的 regmap 加 `REGMAP_ENDIAN_BIG`（不修则 `spi-nand probe -145` → 挂不上根文件系统 → panic） |

## 六个 files 覆盖层（走 `files-6.18/`，prepare 时覆盖进内核树）

| 文件 | 改动 |
|---|---|
| `drivers/clk/realtek/clk-rtl83xx.c` | 末尾追加 USB2 PHY 上电回放（2.5 s delayed work、36 条 `u2phy_data`、`/proc/usbpoke`、`rtl960x_usb_phy_wait` 的 completion 通知） |
| `drivers/usb/host/ehci-platform.c` | probe 里等 PHY 就绪（`weak` 引用，最长 8 s） |
| `drivers/usb/host/ohci-platform.c` | 同上 |
| `drivers/net/ethernet/realtek/rtl960x_gmac.c` | 两个 `regmap_config` 加 `.val_format_endian = REGMAP_ENDIAN_BIG` |
| `drivers/net/dsa/rtl960x/rtl960x_dsa.c` | 不再用 `syscon_node_to_regmap()`，改 `devm_regmap_init_mmio()` + 自建 `REGMAP_ENDIAN_BIG` 配置 |
| `drivers/spi/spi-realtek-rtl-snand.c` | 控制器 regmap 加 `REGMAP_ENDIAN_BIG`（没有补丁改它，所以可以走 files 覆盖；`ecc-realtek.c` 被补丁 022 改过，只能做成补丁 830） |

## 部署

```bash
cp 827-*.patch 828-*.patch  /srv/openwrt/target/linux/realtek/patches-6.18/
rsync -a files-6.18/        /srv/openwrt/target/linux/realtek/files-6.18/
cd /srv/openwrt && make target/linux/prepare V=s && make -j14
```

827 应用时会报 `Hunk #1 succeeded at ... with fuzz 1`，属正常（上下文受其他 Realtek 补丁影响）。

## 验证基线

产物 `uImage` 3 794 950 字节，crc32 `3dcfc97c`，md5 `e80ff09175ebe874d64b54bf60958520`。
设备实跑日志见仓库 `docs/pt952g-usb-progress.md` 第八节。