# PT952G（RTL9607C）OpenWrt 移植与运维

> **状态（2026-12-14 21:00）**
> 系统已可用：NAND 银行 B 启动 + ext4 overlay 持久化 + LuCI + 复位键；4 个 LAN 口 DSA 已配置。
> **两个未解决项**：① USB 主机控制器复位不通过（`-145`，正在按厂商 PHY 序列攻）；② 以太网**数据面**不通（链路 Up 1Gbps 但收不到任何帧）。
> 详情见 [`docs/pt952g-usb-progress.md`](docs/pt952g-usb-progress.md)。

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
| USB | RTL9607C 片内 **EHCI `0x18021200` + OHCI `0x18020200`**，共享中断 41 |
| 无线 | **无 radio**（`/sys/bus/{pci,sdio}/devices` 全空，原厂自己也报 `wlan0: No such device`） |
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
| 冷启动 | **必须断电冷启动**；OpenWrt 里 `reboot -f` 会导致热复位后 SPL 卡死、串口无输出 |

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
| 网页 `sysupgrade` | ⏸ 等以太网修好 | 7.4 MB 十几秒，是后续迭代的正确通道；依赖 LAN 数据面 |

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

### 未通过
- `ehci-platform 18021200.usb: can't setup: -145`（HCRESET 等不到完成）
- `ohci-platform 18020200.usb: init err (c8300000 0000)` / `startup error -79`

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
6. `CONFIG_DEVMEM=y` 被 generic 配置覆盖，`/dev/mem` 不可用（用 `/proc/usbpoke`）
7. 串口 shell 里直接回放 UTMI 表（大端/小端两版）均无效
8. 本机账户 `DESKTOP-19OFO0L\Danny` **不是管理员**，`New-NetIPAddress` / `New-NetFirewallRule` 一律拒绝

---

## 7. 已知问题

### 7.1 以太网数据面不通（阻塞项）
- `lan1` 内核报 `Link is Up - 1Gbps`，PC 侧网卡也是 `Up 1Gbps`
- 但：设备 `lan1..lan4` 的 `rx_packets` **全为 0**，`switch.1` `rx=0 / tx=21`；PC 网卡收包计数在设备发包时**完全不动**
- 双向 ARP 都不通（设备 `ip neigh` → `probes 6 FAILED`；PC → `Unreachable`）
- 给 `switch.1` 加 `169.254.64.1/16` 与 PC 的 APIPA 同网段也无用 → **不是 IP 层问题**
- 待查：DSA 的 CPU 口 tagging、bridge vlan 成员、交换机端口隔离
- 影响：DHCP、LuCI 网页刷机、下游 LAN 全部依赖这条链路

### 7.2 其他
- WAN 口只有百兆（lan4）；要千兆上行需把 lan1/lan4 角色对调
- GPON 光口、VoIP、运营商 OMCI 管理：无驱动，放弃
- LED 挂在交换机 LED 引擎上（闭源 SDK），主线无实现

---

## 8. 文档索引

| 文件 | 内容 |
|---|---|
| [`docs/pt952g-build-env.md`](docs/pt952g-build-env.md) | **本地编译环境**：WSL2 实测配置、依赖清单、补丁清单、编译/取核命令、五个坑、从零复现 |
| [`docs/pt952g-usb-progress.md`](docs/pt952g-usb-progress.md) | **工程进度归档**：已完成 / 未完成 / 死路 / 待办 / 操作手册 |
| [`docs/pt952g-openwrt-install.md`](docs/pt952g-openwrt-install.md) | 安装现状与维护手册：分区、ext4 overlay 机制、重刷与救砖、寄存器探测 |
| [`docs/pt952g-usb5g-plan.md`](docs/pt952g-usb5g-plan.md) | USB 5G 上网方案（阶段 0~3 执行情况） |
| [`docs/pt952g-openwrt-feasibility.md`](docs/pt952g-openwrt-feasibility.md) | 2026-12-13 的可行性评估快照 + 后续勘误 |
| [`docs/legacy-en7526fu-bringup.md`](docs/legacy-en7526fu-bringup.md) | **历史文档，勿参考**：早期误判为 EN7526FU + TcBoot 时的刷机说明 |
| [`rtl960x/`](rtl960x/) | 真正在用的目标文件：DTS、`device.mk`、`config.seed`、`patches/`（DSA / 内核 config / fstools） |

---

## 9. 待办

- [ ] **USB**：验证 `HCRESET` 是否通过（PHY nibble 寻址已修正，`0x508` 的 USB3_CAP 位已清）；不通过则试 `0x504 = 0x41004000`
- [ ] **USB**：通了之后插 5G 上网棒，验证 `usb0` 与 `kmod-usb-net-rndis/ncm`
- [ ] **以太网**：修 LAN 数据面（DSA CPU 口 / VLAN），修好即可改用网页 `sysupgrade` 迭代
- [ ] 5G 上网棒接入（WAN）+ 下游 LAN NAT
- [ ] 维护手册补 USB 章节，更新 `docs/pt952g-usb5g-plan.md` 的实测结论

---

## 10. 回退原厂

原厂双银行完好（k0/r0 从未写入），完整备份在 `_backup/pt952g-stock-20261213/`（mtd0..mtd13 + md5 清单）。

- 方式一（U-Boot）：`setenv sw_commit 0` + `saveenv` + `reset`
- 方式二：回写备份的 `mtd1.bin` / `mtd2.bin`（u-boot-env）后断电重启