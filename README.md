# PT952G（RTL9607C）OpenWrt 移植与运维

> ## 🔴 项目终止 / 设备已还原原厂（2026-12-16 01:35）
> **用户决定：放弃 OpenWrt 适配，设备全部还原原厂。** 原因是 OpenWrt 反复折腾后稳定性不佳（reboot 宕机、PCIe/WiFi 软重启掉链、反复断电刷机），用户对稳定性失去信心，最终要求回到稳定可靠的原厂固件。
>
> **还原执行结果（已验证成功）**：
> - 在原厂完好的 k0/r0（mtd4/mtd5，md5 从未改变）基础上，在线写回被 OpenWrt 改动的 4 个分区：env(mtd1)、env2(mtd2)、k1(mtd6)、r1(mtd7)，全部 md5 与原厂备份逐一一致。
> - 原厂 env 恢复：`sw_commit=0` + `sw_tryactive=2` → bootcmd 走 `boot_by_commit` 从 k0 启动，且不开 watchdog。
> - reboot 后串口确认：`Linux version 3.18.24 ... [luna SDK V3.1.0]` 原厂内核正常启动，br0（MAC `34:e7:1c:83:63:8c`）、VoIP、OSGi、inetd、login 全部就绪。
> - 原厂管理界面恢复：ping 192.168.1.1 = 1ms 零丢包，HTTP:80 返回 302（登录跳转），串口停在 `Password:`（原厂登录 `CUAdmin/CUAdmin`）。
> - 备份：`_backup/pt952g-stock-20261213/`（全量 11 分区 + boot）；当前 OpenWrt env 另存 `_deploy/mtd1_openwrt_backup.bin`。
>
> **本仓库以下内容全部成为历史归档，不再维护**：OpenWrt 6.18 移植、WiFi/LED 驱动、PCIe 修复、各种刷机脚本。下面的状态块保留作演进记录。
>
> ---
>
> ## ★ 历史状态（2026-12-15 21:20，已被上面终止决定取代）
> - **LAN 下游：✅ 已打通**（`ifstatus lan` up，`lan3` rx=3587 / tx=3110 双向有帧）。
> - **板载 WiFi：✅ PCIe 打通、wlan2 出现**（`link=0x11`、`PCI_ID=10ec:818b`、`rtl8192ee` 驱动加载、`wlan2` = phy#3）。AP 配置（SSID `PT952G-WiFi` / WPA2 / CN）已固化到 `uci-defaults/60_pt952g_wifi`。
> - **软重启掉链：⚠️ 未解决（尝试失败已回退）**。phy_init 回调会在软重启时挂死系统（21:42 实证），已回退；reboot 本身可用（补丁 835），但软重启后 WiFi 不恢复，需断电冷启动。
> - **LED：🟡 待落地**（`/sys/class/leds/` 为空）。已启用 `CONFIG_DEVMEM=y`，待恢复后读 `0x18023000` 引擎寄存器确定配置。
> - **稳定固件**：`_build/firmware/sysupgrade-stable.bin`（21:41，9.4 MB），含 WiFi AP 固化 + DEVMEM，不含挂死补丁。**设备当前因失败补丁卡死，需断电冷启动后重刷此固件**。
> - **刷机提速**：IP 通（1-2ms）时直接 SSH 传固件 + `sysupgrade -n`（秒级），无需串口 YMODEM。
> - 详见 [`docs/PT952G-WiFi适配方案.md`](docs/PT952G-WiFi适配方案.md)、[`docs/PT952G-LED驱动方案.md`](docs/PT952G-LED驱动方案.md)、[`docs/PROGRESS-变更文档同步记录.md`](docs/PROGRESS-变更文档同步记录.md)。
>
> ---
>
> **以下为 00:45 的历史状态（部分已被上面更新取代，保留作演进记录）**
> 系统底座可用：NAND 银行 B 启动 + ext4 overlay 持久化 + LuCI + 复位键；4 个 LAN 口 DSA 已配置。
> **USB 主机口已打通**：EHCI `USB 2.0 started, EHCI 1.00` + OHCI 均注册成功，两个 hub 各 `1 port detected`。
> 卡了很久的 `-145 / -79` 根因不是 PHY，而是**控制器只接受字节交换的 MMIO 访问** —— 启用 `CONFIG_SWAP_IO_SPACE=y` 后通用 `ehci/ohci-platform` 直接可用。
> ⚠️ SWAP 是全局翻转：除 `reset-simple`（补丁 828）外，GMAC、交换机、**SPI-NAND 与 ECC**（补丁 830 + files 覆盖）都必须改 `__raw_*` 或 `REGMAP_ENDIAN_BIG`。第 12 版漏了后者，`spi-nand probe ... error -145` 导致根文件系统挂不上、内核 panic（当时误判为"LAN 通了"，实际是别的机器应答 ping）。
> **新增（第 15 版，已实机验证）**：后一个坑是 **USB 中断号写错**。DTS 里原来是 `GIC_SHARED 41`，实际是 **17**（原厂虚拟号 33 按 +9 反推 hwirq 24，再减 7 条 local 线）。修好后 `/proc/interrupts` 显示 `MIPS GIC 24` 并有中断计数，U 盘描述符读取从 14 秒降到 170 毫秒，`can't set config #1, error -71` 消失。详情见 [`docs/pt952g-usb-progress.md`](docs/pt952g-usb-progress.md) 第八节与**第十节**。
> **第 16 版**：补 USB 网卡/串口/存储驱动 —— 注意只在 `rtl960x.mk` 写 `DEVICE_PACKAGES` 不够，包必须在 `.config` 里选中（`CONFIG_PACKAGE_kmod-usb-*`）才会被编进 rootfs。
>
> **第 29 版（已实机，当前设备上跑的就是它）**
> - 内核 `3798249 B / crc32 90e89742`，rootfs `3670020 B / crc32 0197fe86`，双镜像都写入并回读校验一致。
> - **USB 主机栈彻底可用**：`/lib/modules/6.18.67/` 下 50 个 `.ko`；`option / cdc_ether / cdc_ncm / rndis_host / cdc_acm / cdc_wdm / usbserial_generic` 全部注册成功，`mii` 已加载。
> - **4G 棒已能稳定工作**（第 30 版修好）：`19d2:0581 SZXF Mobile Boardband` → `rndis_host` 注册出 `eth1`。此前的"每 3~12 秒自复位"根因是**棒子要求枚举后约 3 秒内被 host `open()`**，否则它自己的固件复位；用 netifd 持一个 `proto dhcp` 的 `eth1` 接口即稳定，已固化进 `etc/uci-defaults/97-pt952g-wwan` + `etc/hotplug.d/usb/10-wwan`。实测可从棒子拿到 `192.168.10.100/24`（网关 `192.168.10.1` 通），公网不通是因为该棒子自身没有数据服务。详见第九、9.1 节。
> - **LAN 数据面仍然不通**：链路层 100M/Full 正常，但交换机端口**双向零帧**，已排除插错口/VLAN/帧长/MAC 能力/STP/dnsmasq，详见第十节。
> - 刷机方式升级为 `_deploy/flash3.ps1` 一次串口会话顺序烧**内核 + rootfs**（旧流程只烧内核，这是此前"加了 kmod 却不生效"的总根因）。
>
> **第 30 版（已实机验证，当前设备跑的就是它，2026-12-15 03:31）**
> - rootfs `3 670 020 B / crc32 ea2fd8e0`，写入后回读 CRC 一致；内核未变 `90e89742`。
> - **USB 上网棒开箱即用**：冷启动后 `dmesg` 里 `USB disconnect` 计数为 **0**，`eth1` 自动拿到 `192.168.10.100/24`（棒子网关 `192.168.10.1`，RTT 0.9 ms）。公网未通是因为该棒子自身没有数据服务，不是链路问题。
> - **刷机提速**：U-Boot 控制台实测只支持 115200（921600/460800/230400 全部无响应）；`flash4.ps1` 改为只擦/只回读"写入长度对齐 128 KB"的范围，单次 rootfs 从 **18 分 40 秒**降到约 **13 分钟**。详见第 12.1 节。
>
> **第 31 版（进行中，未产出镜像，2026-12-15）**
> - 方向：第 13 节已用原厂固件证明 **LAN 硬件没问题**，因此本轮只做驱动侧取证，不再动硬件接线。
> - 取证结果：`/proc/usbpoke` 读交换机寄存器 `0x3000114`（即 `WRAP_GPHY_MISC`，基址 `0x1b000000` + `0x114`）= **`00000000`**，确认 `PHY_PATCH_DONE = BIT(0)` 这一位**从未被置起**，与驱动源码里"定义了但全驱动没有任何一处去写它"完全一致。
> - 尝试用 `echo "w 3000114 1" > /proc/usbpoke` 把它置位做验证时**踩了自己挖的坑**：同一次会话里 `r` 命令的参数被传成"从该偏移一路往后读"，驱动 `pr_info` 把寄存器整片 dump 打进串口，115200 下每秒只能吐几百字节，**shell 卡在这次 `write()` 里，Ctrl-C 也打不断**，控制台彻底不可用 —— 本轮就此停下，等断电冷启动恢复。（`r` 的正确用法是 `r <偏移> <个数>`，省略个数即为 1 条，见第 14 节。）
> - 因此现在的实机固件**仍然是第 30 版**（内核 `90e89742` / rootfs `ea2fd8e0`），没有被本轮改动污染。

---

## 1. 这台机器到底是什么（实测，不是推断）

| 项目 | 实测值 |
|---|---|
| 型号 / 主板 | 友华 PT952G（联通定制 GPON） / `PT936G REV1.0` |
| SoC | **Realtek RTL9607C**（subtype 08，rev A），MIPS interAptiv 大端，`VPE topology {2,2}`，CPU0 950MHz |
| 内存 | 256 MB DDR3（OpenWrt 可用约 243 MB） |
| 闪存 | 256 MB SPI-NAND，128 KB 擦除 / 2 KB 页 |
| Bootloader | **U-Boot 2011.12.NA-svn5097**，提示符 `9607C/9603C#`，`bootdelay=1` |
| 以太网 | RTL960x 内置交换机（DSA `rtl960x-switch`）+ LUNA GMAC |
| USB | RTL9607C 片内 **EHCI `0x18021200` + OHCI `0x18020200`**，共享中断 **`GIC_SHARED 17`**（hwirq 24） |
| 无线 | **板载 RTL8192ER 2.4G 11n WiFi（PCIe 接口！）** —— 2026-12-15 原厂启动日志实锤：`Realtek WLAN driver v3.6.2` / `base_addr:ba000000` / `PCIE0 reset pin is set to GPIO 40` / `9607c pcie port 0` / `Port0 Link@2.5GHz`。WiFi 挂在 **pcie0**（不是 USB），reset=GPIO40（=`&gpio1 8`），原厂固件 `rtl8192cd.ko` builtin。OpenWrt DTS 里 `&pcie0` 之前 disabled（"link training fails"），正在攻关启用。旧结论"无 radio"和"USB #1"均错误。详见 `docs/PT952G-完整适配计划.md`。 |
| 光口 | 原厂 EPON（23 个闭源 ko），主线无驱动，放弃 |
| MAC / OMCI / 条码 | `34:E7:1C:83:63:8C` / `YHTC1C83638C` / `XT0189YH0000534` |

> ⚠️ **仓库里的 `dts/en7526f_youhua_pt952g.dts`、`patches/econet-eth/*`、`patches/kernel/916-*`、`device_snippet.mk`、`openwrt.config` 是早期把机器误判成 EN7526FU + TcBoot 时的产物，对这台机器完全无效**，仅作历史保留。旧版说明已归档到 [`docs/legacy-en7526fu-bringup.md`](docs/legacy-en7526fu-bringup.md)。
> 真正在用的目标文件在 [`rtl960x/`](rtl960x/)（`realtek/rtl960x` 子目标）。

---

## 2. 当前运行状态

| 项 | 现状 |
|---|---|
| 启动链 | U-Boot → NAND 银行 B 的 `k1`(`0x2b80000`) → `mtd7 rootfs` squashfs |
| 内核 | `Linux PT952G 6.18.67`（OpenWrt，`realtek/rtl960x`，本地补丁） |
| overlay | **ext4**，19.2 MB，实测 `/dev/mtdblock8 on /overlay type ext4`（jffs2 在这颗 SPI-NAND 上必 `-77`） |
| 管理 | LuCI `http://192.168.1.1`，`root` / `pt952g123` |
| 网口映射 | 面板「1-千兆」= `lan1`，「2-百兆」= `lan2`，「3-百兆」= `lan3`，「4-百兆」= `lan4` = **WAN**（`switch.2` / VLAN 2 / DHCP 客户端） |
| LAN 形态 | **没有 `br-lan`**：LAN 是 DSA 端口组 `switch.1`，`192.168.1.1/24` 直接配在上面 |
| 复位键 | 已驱动（GPIO 549 = gpio1 line 5，低有效）：短按重启、长按 ≥5s 恢复出厂 |
| 串口 | `COM16`，115200 8N1，**DtrEnable=false / RtsEnable=false** |
| 重启 | ✅ **已修复**（补丁 835：watchdog regmap 大端 + 强制 SOC reset），可软重启进系统；但软重启曾触发 PCIe 掉链（已修，见 WiFi 文档） |
| 板载 WiFi | ✅ `wlan2` = phy#3，PCIe `10ec:818b`，`rtl8192ee` 驱动；AP 配置固化在 `60_pt952g_wifi`（待烧写验证广播） |
| LED | 🟡 `/sys/class/leds/` 为空，驱动待落地；已启用 `CONFIG_DEVMEM=y` 供抓寄存器 |

---

## 3. 分区表（实测 `/proc/mtd`）

| mtd | 名称 | 偏移 / 大小 | 说明 |
|---|---|---|---|
| 0 | boot | `0x0` / `0xc0000` | U-Boot，只读 |
| 1,2 | u-boot-env, u-boot-env2 | `0x80000` 起，各 `0x20000` | 环境变量 |
| 3 | config | `0x100000` / `0xb00000` | 原厂配置 |
| 4 | k0 | `0xc00000` / `0x800000` | **原厂内核，从未写入，回退用** |
| 5 | r0 | `0x1400000` / `0x1780000` | **原厂 rootfs，从未写入** |
| 6 | k1 | `0x2b80000` / `0x800000` | **OpenWrt 内核** |
| 7 | rootfs | `0x3380000` / `0x1780000` | **OpenWrt squashfs** |
| 8 | rootfs_data | squashfs 尾对齐后自动切分 | **ext4 overlay** |
| 9 | osgi | `0x4b00000` / `0x3000000` | 原厂只读 |
| 10 | app | `0x7b00000` / `0x8000000` | 原厂只读 |

U-Boot 侧变量：`fl_kernel2=0x2b80000`、`fl_rootfs2=0x3380000`，默认可从 B 银行启动。

> **注意**：`rootfs_data` 起始偏移 = rootfs 起址 + 对齐后的 squashfs 长度，**每次重刷 rootfs 都会改变**，overlay 的 ext4 镜像必须按新偏移重新生成并写入。

---

## 4. 编译

WSL2 `Ubuntu-D`（Ubuntu 24.04，14 核 / 19 GB），源码树 `/srv/openwrt`，必须 root。**必须在 WSL 的 ext4 里编译，不能在 `/mnt/d` 上编。**

```powershell
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/run8.sh    # 打 USB 补丁 + 后台编译
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/getk5.sh   # 从 sysupgrade.bin 取 uImage + md5/crc32
```

- 编译日志 `/srv/build8.log`
- 产物 `bin/targets/realtek/rtl960x/openwrt-realtek-rtl960x-yhtc_pt952g-squashfs-sysupgrade.bin`（7.47 MB，tar 包，内含 `kernel` 与 `root`）
- 内核树 `build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67/`
- 版本号 `version.buildinfo` = `r0-128fe6f`（源码树是纯本地仓库，没有 remote）
- 环境怎么从零搭、依赖清单、五个必踩的坑（PowerShell 吞 `$`、PATH 里的 `/mnt/c` 污染、root、`setsid nohup`、`-Werror=missing-prototypes`）→ **`docs/pt952g-build-env.md`**

---

## 5. 刷写：三条路，现在只有一条能用

| 方式 | 状态 | 说明 |
|---|---|---|
| **串口 YMODEM**（`_deploy/flash2.ps1`） | ✅ **当前唯一可靠** | 抢 U-Boot 提示符 → `loady 0x83000000` → 11 KB/s 上传 3.8 MB（约 5.5 分钟）→ `crc32` → `spi_nand erase/write` → 回读再校验。全程约 10 分钟 |
| U-Boot `tftpboot` | ❌ 不可用 | U-Boot 阶段**不初始化交换机芯片**，LAN 口没有链路，包发不出去（`Loading: *T T T`） |
| 网页/SSH `sysupgrade` | ❌ **禁用！会刷坏 rootfs** | 实测（2026-12-15 21:42）：`nand_do_upgrade` 对这块板走 UBI 路径，只写 k1 不写 mtd7 rootfs → `mtdsplit: no squashfs found in "rootfs"` → 循环重启。刷机一律用 `flash3.ps1` 串口刷 kernel+rootfs |

---

## 6. USB 攻关现状（核心任务）

目标：USB 口可用 → 插 USB 5G 上网棒（RNDIS/NCM）→ 其余 LAN 口做下游。

### 已完成
- **原厂取证**：U-Boot `loady` 灌静态 MIPS 大端 `regdump`，用 `init=/bin/sh` 启动**原厂内核**拿免密 root，dump 出 `0x18000000~0x180007ff` 全文（`_deploy/dump_sys.txt`）
  - 原厂 `0x18000600`（IP_EN / `BSP_IP_SEL`）= **`0x44003887`**
  - 原厂日志证明 USB 硬件与 PHY 物理正常（枚举出 `usb-storage / SZXF MMC Storage`）
- **拿到厂商源码**：`jameywine/GPL-for-GP3000` 的 `arch/mips/rtl9607c/usb.c` + `bspchip.h`
  - 完整 UTMI PHY 上电协议、**36 条 `u2phy_data` 参数表**、初始化顺序、`USB3_CAP_MASK` 处理
- **内核侧实现**（补丁在 `drivers/clk/realtek/clk-rtl83xx.c` 末尾，脚本 `_deploy/applypatch8.py`）
  - 门控：`IP_SEL=0x44003887`、`NEW_BSP_IP_SEL=0x23000030`（`[31:29]=1` 把 USB2 口路由给 EHCI）
  - PHY 回放在 postcore + 2.5s 的 delayed work 里执行（更早访问会把总线读死）
  - `ehci/ohci_platform_probe` 先 `rtl960x_usb_phy_wait()` 等 completion，再复位控制器
  - 保留 `/proc/usbpoke`：`r A [N]` / `w A V` / `m A MASK V` / `p`

### 已通过（第 11 / 12 版）

```
ehci-platform 18021200.usb: USB 2.0 started, EHCI 1.00
hub 1-0:1.0: USB hub found
hub 1-0:1.0: 1 port detected
ohci-platform 18020200.usb: new USB bus registered
hub 2-0:1.0: 1 port detected
```

根因**不是 PHY**：36 条参数早已写进并回读验证通过，`HCRESET` 也 0 ms 完成。真正的卡点是
**这颗 SoC 的 USB 控制器只接受字节交换的 MMIO 访问**（`HcPeriodicStart` 只吃高半字、
`PORTSC`/`CONFIGFLAG` 写不进、驱动读回值被搬位）。启用 `CONFIG_SWAP_IO_SPACE=y`
后通用 `ehci-platform`/`ohci-platform` 直接可用，与 OpenWrt PR #25705 的方案一致。

| 位置 | 改动 |
|---|---|
| `arch/mips/Kconfig` → `MACH_REALTEK_RTL` | `select SWAP_IO_SPACE`（补丁 `patches-6.18/827-*`） |
| `drivers/reset/reset-simple.c` | `readl/writel` → `__raw_*`（补丁 `patches-6.18/828-*`） |
| `drivers/net/ethernet/realtek/rtl960x_gmac.c` | 两个 `regmap_config` 加 `REGMAP_ENDIAN_BIG` |
| `drivers/net/dsa/rtl960x/rtl960x_dsa.c` | 改用 `devm_regmap_init_mmio` + `REGMAP_ENDIAN_BIG`，不再用 syscon 默认 regmap |
| `drivers/usb/host/{ehci,ohci}-platform.c` | 保留 2.5s 延迟 PHY 回放（`files-6.18` 覆盖层） |

⚠️ 启用后凡是用 `readl/writel` 碰 SoC 寄存器的驱动都会失灵，必须改 `__raw_*` 或
`REGMAP_ENDIAN_BIG`。本板已处理上述四个；`pcie-realtek`（`readl`）因 DTS 未启用 PCIe 暂不影响。

### 关键寄存器（对照金标准）

```
0x18000600 IP_SEL      = 0x44003887   ← 与原厂一致
0x1800063c NEW_IP_SEL  = 0x23000030   ← 写后读回 0x22000030（bit24 只读）
0x18000500             = 0x6000e100   ← 与原厂一致
0x18000504             = 0x409f0000   ← 原厂 0x41004000（差异，未处理）
0x18000508             = 0x18000000   ← 原厂 0（bit27/28 = USB3_CAP_MASK，需清）
0x18140300 port2 ext   = f002cc11 / 00000000 / 00010000 / 00000000 / 306a306a
EHCI 0x21200           = 01000010  CAPLENGTH=0x10 HCIVERSION=0x0100
EHCI 0x21204           = 00001111  1 port
EHCI 0x21210 USBCMD    = 00080b00
EHCI 0x21214 USBSTS    = 00001000  HCHalted
```

### 死路清单（**勿重试**）
1. 读 `0x18020000` / `0x18140314+` / `0x18140200` → **整机锁死**，只能断电
2. postcore 或 probe 阶段（~0.7s）访问 PHY 寄存器 → 挂死；**~2.5s 之后**才可访问
3. U-Boot `md 0x1800xxxx` / `0xb80xxxxx` → 读到 DRAM 别名垃圾
4. U-Boot **没有 `ping`**；`tftpboot` 因交换机未初始化而不可用
5. OpenWrt 里 `reboot -f` → SPL 卡死，必须拔电冷启动
6. `CONFIG_DEVMEM=y` 曾被 generic 配置覆盖导致 `/dev/mem` 不可用（历史坑，**已于 21:18 修复**：需在顶层 `.config` 设 `CONFIG_KERNEL_DEVMEM=y` 才会转成内核符号，只改 target config 无效；同时关掉 `CONFIG_IO_STRICT_DEVMEM`）
7. 串口 shell 里直接回放 UTMI 表（大端/小端两版）均无效
8. 本机账户 `DESKTOP-19OFO0L\Danny` **不是管理员**，`New-NetIPAddress` / `New-NetFirewallRule` 一律拒绝

---

## 7. 已知问题

### 7.1 以太网数据面 —— ✅ **已打通**（2026-12-15 21:18 实测；以下为历史攻关记录）
- 第 11 版启用 `SWAP_IO_SPACE` 后交换机 regmap 被连带字节翻转，`failed to read PHY1 reg 02 @ a404, ret -ETIMEDOUT`，LAN 全断；第 12 版给 GMAC / 交换机 regmap 加 `REGMAP_ENDIAN_BIG` 后 PHY 全部注册、`Link is Up`。
- **但那条"`ping 192.168.1.1` 0 ms 通"是误判**：第 12 版内核其实 panic 了（SPI-NAND ECC 没跟 `__raw_*`），应答来自别的机器。第 29/30 版重新取证：链路层 `100M/Full` 正常、`lan3` `operstate=up`，可 `rx_packets` / `tx_packets` **双向都是 0**，交换机端口一个帧都不转发。
- 已排除：插错口（4 个口都试过）、VLAN 划分、帧长、端口 MAC 能力、STP、dnsmasq 配置。
- **第 13 节的原厂对照实验已把硬件彻底排除**：同一块板子刷原厂固件，电脑能拿到 `192.168.1.2/24` 且 ARP 解出 `192.168.1.1 → 34-E7-1C-83-63-8C`，二层双向正常。所以问题 100% 在 `rtl960x_dsa` 驱动 / 板级初始化。
- **✅ 结果**：`PHY_PATCH_DONE` 假设已被实测推翻（运行时置位反而掉链，已回滚）。真正修复是字节序/时钟层——`CONFIG_SWAP_IO_SPACE` 全局翻转后各驱动统一 `__raw_*` / `REGMAP_ENDIAN_BIG`。21:18 实测 `lan3 rx=3587 / tx=3110` 双向有帧，`ifstatus lan` up。详见 `docs/PT952G-LAN攻关方案.md` 结案块。

### 7.2 其他
- WAN 口只有百兆（lan4）；要千兆上行需把 lan1/lan4 角色对调
- GPON 光口、VoIP、运营商 OMCI 管理：无驱动，放弃
- LED 挂在交换机 LED 引擎上（闭源 SDK），主线无实现 → 🟡 正在适配：已启用 `CONFIG_DEVMEM=y`，待烧写抓 `0x18023000` 寄存器后写驱动（见 `docs/PT952G-LED驱动方案.md`）
- 板载 WiFi 已打通（PCIe/rtl8192ee/wlan2），见 `docs/PT952G-WiFi适配方案.md`

---

## 8. 文档索引

| 文件 | 内容 |
|---|---|
| [`docs/PROGRESS-变更文档同步记录.md`](docs/PROGRESS-变更文档同步记录.md) | **变更-文档同步台账**：每次代码变更对应更新了哪些文档（先读这个了解最新进展） |
| [`docs/PT952G-WiFi适配方案.md`](docs/PT952G-WiFi适配方案.md) | **WiFi**：PCIe 打通全过程、软重启掉链修复、AP 配置固化（最新） |
| [`docs/PT952G-LED驱动方案.md`](docs/PT952G-LED驱动方案.md) | **LED**：SDK 逆向进展、诊断抓寄存器方案、数据源分析（最新） |
| [`docs/PT952G-完整适配计划.md`](docs/PT952G-完整适配计划.md) | 三大必须项计划 + 实际完成记录（第六节） |
| [`docs/PT952G-LAN攻关方案.md`](docs/PT952G-LAN攻关方案.md) | LAN 攻关（结案见开头块：已打通） |
| [`docs/pt952g-build-env.md`](docs/pt952g-build-env.md) | **本地编译环境**：WSL2 实测配置、依赖清单、补丁清单、编译/取核命令、五个坑、从零复现 |
| [`docs/pt952g-usb-progress.md`](docs/pt952g-usb-progress.md) | **工程进度归档**：已完成 / 未完成 / 死路 / 待办 / 操作手册 |
| [`docs/pt952g-openwrt-install.md`](docs/pt952g-openwrt-install.md) | 安装现状与维护手册：分区、ext4 overlay 机制、重刷与救砖、寄存器探测 |
| [`docs/pt952g-usb5g-plan.md`](docs/pt952g-usb5g-plan.md) | USB 5G 上网方案（阶段 0~3 执行情况） |
| [`docs/pt952g-openwrt-feasibility.md`](docs/pt952g-openwrt-feasibility.md) | 2026-12-13 的可行性评估快照 + 后续勘误 |
| [`docs/legacy-en7526fu-bringup.md`](docs/legacy-en7526fu-bringup.md) | **历史文档，勿参考**：早期误判为 EN7526FU + TcBoot 时的刷机说明 |
| [`rtl960x/`](rtl960x/) | 真正在用的目标文件：DTS、`device.mk`、`config.seed`、`patches/`（DSA / 内核 config / fstools） |

---

## 9. 待办

- [x] **USB 控制器**：复位打通（`SWAP_IO_SPACE`，第 11 版），EHCI/OHCI 均 `1 port detected`
- [x] **USB 中断号**：`GIC_SHARED 17`（第 15 版）
- [x] **USB 驱动集**：50 个 `.ko` 进镜像，`cdc_ether/cdc_ncm/rndis_host/option/...` 全部注册（第 16/29 版）
- [x] **USB WAN**：4G 上网棒零掉线、`eth1` 自动拿租约，已固化 `97-pt952g-wwan` + `10-wwan`（第 30 版）
- [x] **刷机提速**：只擦/只回读写入范围，单次约 13 分钟（第 30 版，`flash4.ps1`）
- [x] **LAN 数据面**：✅ 已打通（21:18 实测双向有帧，字节序/时钟层修复，见 7.1 结案）
- [x] **板载 WiFi PCIe**：✅ 打通（link=0x11 / wlan2 / rtl8192ee），AP 配置固化，待烧写最终验证广播
- [x] **软重启掉链**：✅ 修复（PCIe retry 失败后 phy_init 重校准，21:18 固件已含）
- [ ] **LED 驱动**：启用 `CONFIG_DEVMEM=y`，待烧写后抓 `0x18023000` 寄存器 → 写 `leds-rtl9607c` 驱动
- [ ] **烧写验证 21:18 固件**：断电进 U-Boot，YMODEM 烧 `sysupgrade-devmem.bin`，验证 WiFi AP + 软重启 + LED 抓数
- [ ] **网页/SSH 刷机**：依赖 LAN 通了才有意义；U-Boot 无 `ping`/TFTP，暂不可用
- [ ] `init.d/usbmodem` 里 `cdc_mbim`/`qmi_wwan` 排在 `cdc-wdm` 之前，报 `Unknown symbol usb_cdc_wdm_register (err -2)`，镜像里调换模块加载顺序即可
- [ ] **`/proc/usbpoke` 加防护**：让 `r` 的个数参数硬上限 64，避免再把整片寄存器 dump 打进 115200 串口（第 31 节事故）
- [ ] **构建树改动导出为 git 补丁**：`uci-defaults/97-pt952g-wwan`、`hotplug.d/usb/10-wwan`、12 个 `.ko`、`config-6.18`、`usb.mk`、`.config` 目前只在 WSL `/srv/openwrt`，未进仓库
- [ ] `mtd8 rootfs_data` 启动报 `jffs2: cannot read OOB`（overlay 实际用 ext4，不影响使用）
- [ ] 维护手册补 USB 章节，更新 `docs/pt952g-usb5g-plan.md` 的实测结论
- [ ] 把 USB PHY 回放从"内联进 `ehci/ohci-platform.c`"整理成独立 `phy` 驱动（可选，便于上游化）

---

## 10. 回退原厂

原厂双银行完好（k0/r0 从未写入），完整备份在 `_backup/pt952g-stock-20261213/`（mtd0..mtd13 + md5 清单）。

- 方式一（U-Boot）：`setenv sw_commit 0` + `saveenv` + `reset`
- 方式二：回写备份的 `mtd1.bin` / `mtd2.bin`（u-boot-env）后断电重启