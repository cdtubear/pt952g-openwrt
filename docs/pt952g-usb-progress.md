# PT952G USB 打通工程 · 进度归档

> ## 📌 当前状态（2026-12-17 11:10，下方为历史记录）
> - **USB host 驱动已彻底打通**：2026-12-17 修复回归（此前 config.seed 只有 rndis/cdc 协议、漏编 kmod-usb2/core/ohci，导致 5G "网络设备不存在"）。`usbfix` 固件实测 `usbcore`/`ehci`/`ohci` 全加载、重插 5G 后 `usb0` 生成、DHCP 拿 `192.168.9.2`、ping 网关通。
> - **5G 冷启动晚到 = 设备物理特性，软件无解**：4 种手段实测无效，冷启动后需物理重插一次，非 bug。
> - **勘误**：下方"已确认放弃 WiFi（板上无 radio）"是 12-15 的早期误判——后来发现是板载 RTL8192ER PCIe WiFi，已于 12-17 打通（见 `PT952G-WiFi适配方案.md`）。LED 仍未做（缺 GPIO 映射）。
> - 权威当前进度见仓库根 `README.md` 与 `PROGRESS-变更文档同步记录.md`。

> 历史更新时间：2026-12-15 00:45（第 15 版已烧入，等待启动验证；中断号根因见 **第十节**）
> 设备：友华 PT952G，板号 `PT936G REV1.0`，RTL9607C subtype 08 rev A（4 核 MIPS 大端，SPI-NAND 256MB）
> 目标：USB 口可用，插 USB 5G 上网棒（RNDIS/NCM）上网，其余 LAN 口做下游

---

## 一、总体进展

| 模块 | 状态 | 说明 |
|---|---|---|
| OpenWrt 系统底座 | ✅ 完成 | 4 LAN DSA、NAND 双 bank、ext4 overlay、LuCI、复位键 |
| 原厂寄存器取证 | ✅ 完成 | 拿到 IP_EN 金标准、控制器窗口、原厂能枚举 U 盘的证据 |
| 厂商 PHY 源码 | ✅ 完成 | GPL 包里的 `usb.c`，含 36 条参数表与上电时序 |
| USB 门控解锁 | ✅ 完成 | IP_SEL / NEW_BSP_IP_SEL 已按原厂值写入 |
| USB 控制器被内核认到 | ✅ 完成 | EHCI/OHCI 均 probe 进来、bus 注册成功 |
| PHY 参数回放 | ✅ 跑通 | 36 条参数执行完毕并打点 |
| EHCI / OHCI 复位握手 | ✅ 完成（第 11 版） | 根因是**寄存器字节序**：`CONFIG_SWAP_IO_SPACE=y` 后通用 `ehci-platform` 直接起来，两个 hub 各 `1 port detected` |
| SWAP_IO_SPACE 副作用修复 | ✅ 完成（第 12 / 13 版） | GMAC/交换机/SPI-NAND/ECC 统一改 `REGMAP_ENDIAN_BIG`，系统可正常启动到 `procd`、overlay 为 ext4 |
| USB 网络/串口驱动 | 🔧 第 16 版重做 | 第 14 版只写了 `DEVICE_PACKAGES`，没在 `.config` 选包 → 模块没编进 rootfs；第 16 版改为 `CONFIG_PACKAGE_kmod-usb-net` 等 11 个包直接选中 |
| **USB 中断路由** | ✅ 已验证（第 15 版） | DTS 中断号 41 → **17**；实机 `MIPS GIC 24` 中断计数 23，描述符读取 14s → 170ms，`-71` 消失 |
| 硬件本身可用性 | ✅ 已证实 | 原厂固件下同一个口、同一主控把 62.9GB U 盘认成 `sda`，证明 VBUS/PHY/DMA 无问题 |
| **U 盘 / 4G 棒联调** | ⏳ 待第 16 版 | 中断已通、枚举已正常；差 usb-storage / usb-net 驱动进镜像后验证 `sda` 与 netdev |
| WiFi / LED / GPON / VoIP | ❌ 已判定不可做 | 板上无 radio（WiFi）、LED 归交换机闭源引擎、GPON 需 OMCI、VoIP 需厂商 DSP 固件 |

---

## 二、已完成（可复用的成果）

### 1. 系统底座

- **4 个 LAN 口 DSA 打通**，按丝印反序命名：
  `lan1` = 最右"1-千兆"，`lan2` = 3-百兆，`lan3` = 2-百兆，`lan4` = 最左"4-百兆"（WAN / switch.2 / VLAN2 / DHCP）
- **没有 br-lan**：LAN 是 DSA 端口组 `switch.1`，`192.168.5.1/24` 直接配在 `switch.1` 上
- **内核 + rootfs 写 NAND 银行 B**：k1 `0x2b80000`、rootfs `0x3380000`，U-Boot 默认从 B 启动；**原厂 k0/r0 从未写入**（可随时回退）
- **ext4 overlay 持久化**：jffs2 在这颗 SPI-NAND 上必然 `error -77`，改用 ext4
  - `fstools` 补丁 `100-mtd-identify-ext4.patch`
  - config 内建 `ext4 / jbd2 / mbcache / crc16`
  - `_deploy/mkrd.sh` 生成 rootfs
  - 实测 `/dev/mtdblock8 on /overlay type ext4`，19.2M
- **LuCI 已装**，账号 `root` / 密码 `pt952g123`
- **复位键已驱动**：GPIO 549（gpio1 line 5），低有效，短按重启、长按恢复出厂

### 2. 原厂取证（阶段 1）

- 手法：U-Boot `loady` 灌静态 MIPS 大端 `regdump`，`bootargs ... init=/bin/sh` 启动**原厂内核**拿免密 root shell
  （原厂 rootfs 是只读 squashfs，`/tmp` 不存在，`/dev` 是 devtmpfs 可写，结果写 `/dev/rd1`）
- 关键结论：
  - 原厂 `0x18000600`（IP_EN / `BSP_IP_SEL`）= **`0x44003887`**
  - 控制器窗口：OHCI `0x18020200`、EHCI `0x18021200`（各 `0x200`），共享中断 `GIC_SHARED 41`
  - 原厂日志证明 **USB 硬件与 PHY 物理上都好**（枚举出 `usb-storage / SZXF MMC Storage`）

### 3. 厂商源码到手（决定性突破）

来源：`https://github.com/jameywine/GPL-for-GP3000`
文件：`linux-5.10.x/arch/mips/rtl9607c/usb.c` 与同目录 `bspchip.h`

拿到的东西：

- `BSP_IP_SEL = 0xb8000600`、`NEW_BSP_IP_SEL = 0xb800063c`
- `BSP_USB_PHY_CTRL = 0xb8000500`、`BSP_USB3_PHY_CTRL = 0xb8000508`
- EHCI 组：
  - port1：`0xB8021000` / UTMI `+0xA4` / ext `0xB8140200`
  - port2：`0xB8021200` / UTMI `0x180212A4` / ext `0xB8140300`（aux 在 `+0xc`，force-host-disconnect 在 `+0x10` bit5）
- **PHY 上电协议**：`BUILD_CMD(vp,vctrl)=((vp&0xf)<<13)|((vctrl&0xf)<<8)`、`UTMI_NOP=(1<<12)`、`UTMI_LOAD=(0<<12)`、`UTMI_BUSY=bit17`、`vport=1`
- **36 条 `u2phy_data` 参数表**（rev A/B 用；rev C 用 13 条 `u2phy_data_revC`）
- 初始化顺序：`IP_SEL |= (1<<3)|(1<<31)` → `mdelay(5)` → PHY → 注册控制器
- ehci2 路径：`NEW_BSP_IP_SEL[31:29]=1` → 校验读回 → `IP_SEL |= (1<<30)|(1<<13)` → `mdelay(5)` → PHY → 注册

### 4. 内核侧已实现

补丁位置：`drivers/clk/realtek/clk-rtl83xx.c` 末尾（`_deploy/applypatch8.py` 可重放）

- **门控**：写 `IP_SEL = 0x44003887`；写 `NEW_BSP_IP_SEL = 0x23000030`
- **PHY 回放放在 postcore + 2.5 秒的 delayed work**：早期（postcore / probe 约 0.7s）访问这些寄存器会把总线读死，2.5 秒时才可访问
- **控制器等 PHY**：`ehci_platform_probe` / `ohci_platform_probe` 先调 `rtl960x_usb_phy_wait()` 阻塞在 completion 上，等 PHY 配好再走复位
- `/proc/usbpoke` 保留：`r A [N]` / `w A V` / `m A MASK V` / `p`（重放）
- 已实测：控制器被认到、`new USB bus registered`、PHY 回放 36 条跑完、寄存器 dump 正常
- 仍失败：`EHCI can't setup: -145`、`OHCI init err (c8300000 0000)`

### 5. 第 8 版实测结果（2026-12-14 21:03 烧入，21:05 启动）

**重大进展：`HCRESET` 自检通过。**

```
rtl960x-usb: port @212a4 ext=140300 ext+00=f002cc11 +08=00010000 +0c=00000000 +10=306a306a utmi=00100000
rtl960x-usb: ext+10 306a306a -> 306a304a
rtl960x-usb: 0/36 reg=f4 utmi=9b3f0000 ... port done, utmi=9b3f0200
rtl960x-usb: readback f4=9b e0=e3 e7=91
rtl960x-usb: hcreset OK after 0ms, usbcmd=00080b00 usbsts=00001000
rtl960x-usb: phy ready, continuing controller probe
```

- 36 条 PHY 参数**这次真的写进去了**（`utmi` 值随进度变化，回读 `f4/e0/e7` 有响应）——证明 nibble 寻址修正是对的
- `HCRESET` 0 ms 完成，`USBCMD=00080b00`、`USBSTS=00001000`
- 两个控制器都完成 `new USB bus registered`（bus 1 / bus 2）

**但仍失败，且失败点后移了一层：**

| 控制器 | 报错 | 位置 |
|---|---|---|
| EHCI | `can't setup: -145` | `usb_add_hcd()` → `hcd->driver->reset()`（`ehci_platform_reset` → `ehci_setup()` → `ehci_init()` / `ehci_halt()`）。`ehci_reset()` 的返回值在此版本被忽略，所以 `-145` 不是我们的自检那句 `CMD_RESET` 握手 |
| OHCI | `init err (c8300000 0000)` → `startup error -79` | `ohci_init()` 的健全性检查：`fminterval & 0x3fff0000` 非 0 但 **`HcPeriodicStart` 读回 0**，直接 `return -EOVERFLOW` |

解读：控制器时钟与复位已经通了（否则 `HCRESET` 不会 0 ms 完成、`ehci[21200]=01000010` 不会读得对），卡的是**控制器内部功能性初始化**——`ehci_halt` 等不到 `STS_HALT`、OHCI 的 periodic 相关寄存器读回 0。这两个现象一致指向**控制器功能时钟（非总线时钟）没开到位**，或厂商在 PHY 之后还有一步控制器侧的初始化没做。

### 6. 第 10 版（对齐 `0x18000504`）+ 线上寄存器实测（2026-12-14 21:33）

`0x18000504` 写成原厂值 `0x41004000` 后，回读确认生效（`409f0000 -> 41004000`），但两个控制器报错**完全不变**：

```
ehci-platform 18021200.usb: can't setup: -145
ohci-platform 18020200.usb: init err (c8300000 0000) → startup error -79
```

于是不再靠猜，改用设备上现成的 `/proc/usbpoke` 直接读/写控制器寄存器（`echo "r 20234 1" > /proc/usbpoke`，参数是**相对 `0x18000000` 的偏移**，写成完整物理地址会算到 `0x30020234` 直接 oops）。实测结果：

| 寄存器 | 偏移 | 结论 |
|---|---|---|
| `HcFmInterval` | `20234` | **可读写**，写 `0x11223344` 读回一模一样 |
| `HcPeriodicStart` | `20240` | **只有高半字能写进去**：写 `0x2f2a0000` 读回 `0x2f2a0000`；写 `0x00002a2f` 读回 `0` |
| `HcControl` / `HcCommandStatus` | `20204` / `20208` | 恒为 `0` |
| `EHCI CONFIGFLAG` | `21240` | 写 `0x01000000` 或 `0x1` 都读回 `0`，**写不进去** |
| `EHCI PORTSC` | `21244` | 写 `0x00100000` / `0x00001000` 都读回 `0`，**端口电源位 PP 永远置不上** |
| `EHCI USBCMD` | `21210` | **可写**，写 `0x010b0800` 读回 `0x010b0800`（驱动视角即 `RS=1`），`USBSTS` 随之出现 bit3/bit12 |

另外做了两个对照实验：

1. **排除时序**：在系统跑起来 3 分钟后手动 `unbind` / `bind` 重新 probe，报错与开机时一字不差 → 不是“采得太早”。
2. **发现驱动写入与我们原生访问存在系统性字节错位**：先往 `20234` 写 `0x2edf`，再 rebind，驱动打印的 `init err` 从 `c8300000` 变成 `27382edf`（低半字被我们写进去的值改掉了）。说明**驱动的 `readl/writel`（小端转换）与这块控制器实际的字节序不一致**，`HcPeriodicStart` 只有高半字生效正是同一现象。

结论：PHY 与门控这一层已经打通（参数写入 + 回读验证 + `0x504` 对齐 + `HCRESET` 0 ms 完成 + `RS` 可置位），**剩下的问题在控制器寄存器映射/字节序**：EHCI 的 `PORTSC`/`CONFIGFLAG` 与 OHCI 的 `HcPeriodicStart` 在驱动视角下写不进去，导致端口永远不上电、复位检查失败。

**下一步（未做）**：用 `loady` + `init=/bin/sh` 启动原厂内核，抓 `0x18020200-0x18020260` 与 `0x18021200-0x18021260` 的快照作为基准。目的有两个：确认原厂运行时 `PORTSC` 是否真的 `PP=1`、`HcPeriodicStart` 是否非 0；若是，则差异必在“我们缺的某个使能位”，否则说明这块控制器的寄存器语义与标准 EHCI/OHCI 有偏差，需要按厂商驱动改寄存器访问方式。

---

## 三、寄存器金标准（对照用）

### `0x18000600` 段

| 偏移 | 线上（OpenWrt） | 原厂 |
|---|---|---|
| `600` IP_SEL | `44003887` | `44003887` ✅ |
| `604` | `0034a104` | `0034a104` ✅ |
| `608` | `0` | `0` ✅ |
| `60c` | `80000000` | `80000000` ✅ |
| `610` / `614` | `02048a5e` | 同 ✅ |
| `618` | `f0000000` | 同 ✅ |
| `61c`–`638` | `0` | `0` ✅ |
| `63c` NEW_IP_SEL | 原 `00000010` → 写 `23000030` 读回 `22000030`（bit24 只读） | `23000030` |

### `0x18000500` 段（PHY 电源/PLL）

| 偏移 | 线上 | 原厂 | 备注 |
|---|---|---|---|
| `500` | `6000e100` | `6000e100` | ✅ 一致 |
| `504` | `409f0000` | `41004000` | **差异，尚未处理** |
| `508` | `18000000` | `00000000` | **差异**，bit27/28 需清（本轮已修） |
| `510` | `0000007b` | `0000007b` | ✅ |
| `514` | `00000001` | `00000001` | ✅ |

### `0x18140300` 段（port2 ext）

```
140300 = f002cc11   140304 = 00000000   140308 = 00010000
14030c = 00000000   140310 = 306a306a  (bit5 已为 0)
```

### EHCI 寄存器（`0x21200` 起，小端访问）

```
21200 = 01000010  CAPLENGTH=0x10 HCIVERSION=0x0100
21204 = 00001111  HCSPARAMS（1 口）
21208 = 0000a016  HCCPARAMS
21210 = 00080b00  USBCMD
21214 = 00001000  USBSTS（HCHalted）
21220 = 00000000  PORTSC1（未上电、无设备）
```

---

## 四、死路清单（**勿重试**）

1. 读 `0x18020000` → 整机锁死（门控开/关都锁死，验证两次）
2. 读 `0x18140314` 及之后 → 锁死
3. 读 `0x18140200`（port1 ext）→ 锁死
4. postcore 直接访问 `0x18140310` → 挂死
5. probe 阶段（约 0.7s）访问 PHY 寄存器 → 挂死；只有 ~2.5s 之后可访问
6. U-Boot 里 `md 0x1800xxxx` / `0xb80xxxxx` → 读到 DRAM 别名垃圾
7. U-Boot **没有 `ping` 命令**；`tftpboot` 因交换机未初始化、LAN 无链路而不可用
8. OpenWrt 里 `reboot -f` 会导致热复位后 SPL 卡死、串口全无输出 → **必须拔电冷启动**
9. `CONFIG_DEVMEM=y` 被 generic 配置覆盖，`/dev/mem` 不可用（用 `/proc/usbpoke` 替代）
10. 串口 shell 里回放 UTMI 表（大端/小端两轮）均无效
11. 原厂 `reboot` 在 `init=/bin/sh` 下无效，要 `/bin/busybox reboot -f`
12. 本机账户 `DESKTOP-19OFO0L\Danny` **不是管理员**：`New-NetIPAddress` / `New-NetFirewallRule` 一律拒绝

---

## 五、待办清单

### 已完成（第 11 ~ 15 版）

- [x] 控制器复位打通：`CONFIG_SWAP_IO_SPACE=y` → `USB 2.0 started, EHCI 1.00`
- [x] 副作用修复：GMAC / 交换机 / SPI-NAND / ECC regmap 加 `REGMAP_ENDIAN_BIG` → 系统可正常启动
- [x] 改动固化：`patches-6.18/827`、`828`、`830` + `files-6.18` 覆盖层（驱动与 PHY 回放）
- [x] 第 14 版：`DEVICE_PACKAGES` 补齐 USB 网络/串口/存储驱动
- [x] 第 15 版：DTS 的 USB 中断号 41 → **17**（真机实测推导，见第十节）
- [x] 文档同步：README、本文、`pt952g-build-env.md`、`pt952g-usb5g-plan.md`

### 立即（第 15 版验证）

- [ ] 启动后确认 `cat /proc/interrupts | grep -i ehci` 计数不再是 0
- [ ] 热插 U 盘：应出现 `usb 2-1: new high-speed USB device` + `sd 0:0:0:0` + `/dev/sda`
- [ ] 插 4G 棒：`set_config` 不再 `-71`，应出 `rndis_host`/`cdc_ether` 的 netdev
- [ ] 出 netdev 后：配 WAN（DHCP 或 `qmi`/`AT` 拨号）、LAN 做下游 NAT，实机验证上网

### 之后

- [ ] 改成**网页刷机**迭代：LuCI → 系统 → 备份/刷写固件 → `sysupgrade.bin`（7.4MB，十几秒），串口只用于救砖
- [ ] 维护手册 `pt952g-openwrt-install.md` 补 USB 章节
- [ ] 把内联在 `ehci/ohci-platform.c` 里的 PHY 回放整理成独立 `phy` 驱动（便于上游化）
- [ ] 向上游 PR #25705 回帖：RTL9607C 的 2 号主控（`0x18021200`）中断是 `GIC_SHARED 17`，不是沿用 1 号的 51

---

## 六、操作手册（常用命令）

### 编译（WSL `Ubuntu-D`，必须 root）

```powershell
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/run8.sh   # 打补丁 + 后台编译
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/getk5.sh  # 取 uImage + md5/crc32
```

编译日志：`/srv/build8.log`；内核树：`/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67/`

> 环境的完整说明（发行版/依赖/工具链/补丁清单/从零复现/五个坑）见 **`pt952g-build-env.md`**。
> 源码树 `/srv/openwrt` 是**纯本地 git 仓库、没有 remote**，当前工作区还有 4 处未提交改动（dts、rtl960x_dsa.c、config-6.18、fstools 补丁），已全量导出到仓库 `rtl960x/`（dts 本体 + `patches/` 三个补丁），重装环境时以仓库这四份为准。

### 串口

`COM16`，115200，**DtrEnable=false / RtsEnable=false**

### 烧写（U-Boot YMODEM，约 10 分钟）

```powershell
# 设备停在 U-Boot 提示符时
pwsh -File D:\project\laipu\_deploy\flash2.ps1 -LogFile D:\project\laipu\_deploy\ymodemN.log
# 需要先断电冷启动时
pwsh -File D:\project\laipu\_deploy\flash2.ps1 -LogFile ... -ColdBoot
```

流程：`loady 0x83000000` → YMODEM 上传（11 KB/s）→ `crc32` 校验 → `spi_nand erase 0x2b80000 0x800000` → `write` → `read` + `crc32` 双向校验

### 启动抓日志

```powershell
pwsh -File D:\project\laipu\_deploy\bootnew.ps1 -Wait 95 -Out D:\project\laipu\_deploy\boot_usbN.txt
```

### 串口跑 shell 命令

把命令写进 `_deploy/cmds_*.txt`，再：

```powershell
pwsh -File D:\project\laipu\_deploy\shcmd.ps1 -CmdFile ... -PerCmd 2500 [-Login]
```

### 回退原厂

U-Boot 里 `setenv sw_commit 0` + `saveenv` + `reset`，或回写 `mtd1.bin` / `mtd2.bin`（原厂 k0/r0 未动，安全）

---

## 七、关键参数速查

| 项 | 值 |
|---|---|
| 设备 MAC | `34:E7:1C:83:63:8C`（WAN `...:8E`） |
| OMCI | `YHTC1C83638C` |
| 条码 | `XT0189YH0000534` |
| 系统 | `Linux PT952G 6.18.67` |
| 网口 | `eth0 / lan1..lan4 / lo / switch / switch.1 / switch.2` |
| LuCI | `192.168.5.1`，`root` / `pt952g123` |
| 串口 | `COM16` 115200 8N1 |

### 分区表

```
mtd0 boot 0xc0000        mtd1/mtd2 u-boot-env 各 0x20000
mtd3 config 0xb00000     mtd4 k0 0x800000        mtd5 r0 0x1780000
mtd6 k1 0x800000         mtd7 rootfs 0x1780000   mtd8 rootfs_data
mtd9 osgi                mtd10 app
```
U-Boot：`fl_kernel2=0x2b80000`、`fl_rootfs2=0x3380000`

---

## 八、突破：SWAP_IO_SPACE（第 11 / 12 版）

### 1. 根因

第 8~10 版把 PHY 层完全打通（36 条参数写入 + 回读校验 `f4=9b e0=e3 e7=91`，`HCRESET` 0 ms 完成），但 `ehci_setup()` 仍报 `-145`、`ohci_init()` 报 `-79`。第 10 版在线实测把矛盾指得很清楚：

| 寄存器 | 现象 | 含义 |
|---|---|---|
| `HcFmInterval` `0x20234` | 写 `0x11223344` 原样读回 | 访问通路本身是通的 |
| `HcPeriodicStart` `0x20240` | 只接受高半字：写 `0x2f2a0000` → 读回同值；写 `0x00002a2f` → 读回 `0` | **半个字错位** |
| `CONFIGFLAG` `0x21240` / `PORTSC` `0x21244` | 任何值都写不进 | 值被搬到错误地址 |
| 先写 `0x20234=0x2edf` 再 rebind | 驱动打印从 `c8300000` 变成 `27382edf` | 驱动 ↔ 控制器的**字节序不一致** |

即：这颗 SoC 的 USB 控制器要求**字节交换的 MMIO 访问**，而 `readl/writel` 在 MIPS 大端下是原样访问。

### 2. 上游已有同款方案

OpenWrt PR **#25705**（`realtek: add USB2 support for RTL9607C (via SWAP_IO_SPACE)`，作者 jameywine，分支 `rtl960x-usb2-swap`，Draft）走的就是这条路，其日志与我们的目标一致：

```
ehci-platform 18021000.ehci: EHCI Host Controller
ehci-platform 18021000.ehci: USB 2.0 started, EHCI 1.00
hub 1-0:1.0: USB hub found
hub 1-0:1.0: 1 port detected
```

代价是**全局翻转**：所有用 `readl/writel` 访问 SoC 的驱动都要改成 `__raw_*`。上游只改了 `reset-simple`（补丁 824），并注明 `pinctrl-single`、`realtek pcie` 也受影响。

### 3. 我们做的改动

| 位置 | 改动 | 目的 |
|---|---|---|
| `arch/mips/Kconfig` → `MACH_REALTEK_RTL` | 新增 `select SWAP_IO_SPACE` | 该符号是 `bool` 无提示符，只能由平台 select |
| `drivers/reset/reset-simple.c` | `readl/writel` → `__raw_readl/__raw_writel` | 复位控制器不受翻转影响 |
| `drivers/net/ethernet/realtek/rtl960x_gmac.c` | 两个 `regmap_config` 加 `.val_format_endian = REGMAP_ENDIAN_BIG` | regmap 会再 `swab32(readl())`，与 SWAP 抵消回 raw |
| `drivers/net/dsa/rtl960x/rtl960x_dsa.c` | 弃用 `syscon_node_to_regmap()`，改 `devm_regmap_init_mmio()` + 自建 `REGMAP_ENDIAN_BIG` 配置 | 同上，交换机核心寄存器恢复 raw |

不受影响的部分（已确认）：`clk-rtl83xx.c` 的 `read_soc/write_soc`、`gpio-realtek-otto.c` 本来就用 `__raw_*`；UART 是 8 bit 访问；SPI-NAND 正常工作（能启动就是证据）。

### 4. 实测结果

**第 11 版**（`uImage` 3 794 690 B，crc32 `ee066ecc`，`ymodem11.log` / `boot_usb11.txt`）：

```
ehci-platform 18021200.usb: EHCI Host Controller
ohci-platform 18020200.usb: Generic Platform OHCI controller
ehci-platform 18021200.usb: new USB bus registered, assigned bus number 1
ohci-platform 18020200.usb: new USB bus registered, assigned bus number 2
ehci-platform 18021200.usb: USB 2.0 started, EHCI 1.00
hub 1-0:1.0: USB hub found
hub 1-0:1.0: 1 port detected
hub 2-0:1.0: USB hub found
hub 2-0:1.0: 1 port detected
```

USB 侧 **彻底通过**。同时暴露副作用（预期内）：

```
rtl960x-switch 1b000000.ethernet-switch: failed to read PHY1 reg 02 @ a404, ret -ETIMEDOUT
rtl960x-switch 1b000000.ethernet-switch: unable to register MDIO bus
rtl960x-switch 1b000000.ethernet-switch: probe with driver rtl960x-switch failed with error -5
```

**第 13 版**（`uImage` 3 796 736 B，crc32 `11c9fb28`，`ymodem13.log` / `boot_usb13.txt`）：**SWAP 副作用全部收干净，系统真正跑起来了**。

第 12 版虽然 USB 与交换机都正常，但**启动失败了**——这一点当时被我误判（详见下面"误判记录"）：

```
spi-nand spi0.0: probe with driver spi-nand failed with error -145
VFS: Cannot open root device "" or unknown-block(0,0): error -19
Kernel panic - not syncing: VFS: Unable to mount root fs
```

SPI-NAND 控制器（`spi-realtek-rtl-snand.c`）与 ECC 引擎（`ecc-realtek.c`）同样走 regmap 默认字节序。第 13 版处理：

| 文件 | 方式 | 原因 |
|---|---|---|
| `drivers/spi/spi-realtek-rtl-snand.c` | `files-6.18` 覆盖层（加 `REGMAP_ENDIAN_BIG`） | 没有补丁改这个文件，`files` 覆盖不会冲突 |
| `drivers/mtd/nand/ecc-realtek.c` | 补丁 `830-mtd-nand-ecc-realtek-regmap-big-endian.patch` | 已有补丁 `022` 改它，若放 `files-6.18` 会把 `022` 的上下文冲掉 → `patch failed` |

第 13 版启动结果（正常）：

```
VFS: Mounted root (squashfs filesystem) readonly on device 31:7
EXT4-fs (mtdblock8): mounted filesystem ... r/w without journal
mount_root: switching to ext4 overlay
procd: - init -
switch: port 1(lan1) entered forwarding state
ehci-platform 18021200.usb: USB 2.0 started, EHCI 1.00
hub 1-0:1.0 / hub 2-0:1.0: 1 port detected
```

### 6. USB-A 口到底在哪个控制器上（已定论）

一度推断"USB-A 口在控制器 #1"，**该推断错误**，起因是读错 PORTSC 偏移（见第 9 节）。插上 4G 棒后的实测证据表明：**口在控制器 #2**。

```
usb 2-1: new high-speed USB device number 2 using ehci-platform
usb 2-1: New USB device found, idVendor=19d2, idProduct=0581
```

厂商 `usb.c` 的两个实例（供参考）：

| 控制器 | 基址 | IRQ 名 | PHY port | 状态 |
|---|---|---|---|---|
| #1 | OHCI `0x18020000` / EHCI `0x18021000`（UTMI `0x180210a4`） | `BSP_USB_2_IRQ` | `port = 1` | 未启用；读其寄存器会把总线读死，**不要碰** |
| **#2** | OHCI `0x18020200` / EHCI `0x18021200`（UTMI `0x180212a4`） | `BSP_USBHOSTP2_IRQ`（= GIC_SHARED 41） | `port = 2, vport = 1`（ext `0x18140300`） | ✅ 已启用，USB-A 口在这里 |

### 8. 4G 棒已枚举，但 SET_CONFIGURATION 失败（当前卡点）

插中兴 4G 棒（`19d2:0581`，Product `SZXF Mobile Boardband`，`bMaxPower=480mA`，`speed=480`）后：

```
usb 2-1: new high-speed USB device number 2 using ehci-platform   ← 3.84 s
usb 2-1: New USB device found, idVendor=19d2, idProduct=0581       ← 17.59 s（慢 14 秒）
usb 2-1: Product: SZXF Mobile Boardband
usb 2-1: can't set config #1, error -71                            ← EPROTO，每次必现
```

判断：
- 设备在**控制器 #2**（`ehci-platform 18021200.usb`）上，说明 USB-A 口确实挂 #2，之前"口在 #1"的推断是**错的**，起因是读错了 PORTSC 偏移（见下）。
- `GET_DESCRIPTOR`（IN）最终能成，`SET_CONFIGURATION`（无数据阶段）稳定失败 → 指向 HS 信号质量或 DMA/PHY 调参，而不是驱动缺失。
- 枚举耗时 14 秒、且 `unbind`/`bind` 后不再是即插即识，都符合"传输在反复重传"的特征。
- 镜像里**没有** `usb-net` / `usb-serial` 模块（`/lib/modules/6.18.67` 只有 crc/gpio-button 等），即使配置成功也还需要补 `kmod-usb-net-rndis`、`kmod-usb-net-cdc-ncm`、`kmod-usb-serial-option`。

### 9. 寄存器偏移勘误（重要）

EHCI 操作寄存器基址 = `EHCI base + CAPLENGTH`（本板 CAPLENGTH=`0x10`，`ehci[21200]=01000010`）：

| 寄存器 | 正确偏移 | 早期误读的偏移 |
|---|---|---|
| `USBCMD` | `0x18021210` | `0x21210` ✅（这个本来就对） |
| `CONFIGFLAG` | `0x18021250` | `0x21240` ❌ |
| `PORTSC` | `0x18021254` | `0x21244` ❌ |

因此第 10 版"`PORTSC`/`CONFIGFLAG` 任何值都写不进"的结论**是误读保留区导致的，不成立**。修正后实测（有设备在位）：
`0x21254 = 0x03180000` → 逻辑值 `0x00001803`，`CCS=1`、`CSC=1`，端口状态正常。

SWAP_IO_SPACE 的结论不受影响（`HcPeriodicStart` 半字现象、驱动读回值搬位、以及启用后 EHCI 立刻 `USB 2.0 started` 都是独立证据）。

### 10. 误判记录（避免重复踩）

- **`ping 192.168.5.1` 在本机不可信**：`192.168.5.77` / `192.168.5.200` 这类不存在的地址同样"通"，是本机 TUN 代理假应答。第 12 版我曾据此宣称 "LAN 已恢复"，实际当时内核已 panic。**判断设备状态只能用串口日志 / 真实协议流量。**
- **不要把"寄存器读回 0"当成"写不进"**：先确认操作寄存器基址（`base + CAPLENGTH`），否则读到的是保留区。
- 读 `0x18021000`（控制器 #1 CAPLENGTH）会把系统读死（串口不再响应）——#1 的 PHY/时钟没上电，别去碰。
- `files-6.18` 的拷贝**先于**补丁应用：被现有补丁改过的内核文件不能放进 `files-6.18`，否则补丁上下文被冲掉报 `patch failed`。

```
# USB
ehci-platform ... hub 2-0:1.0: 1 port detected
ohci-platform ... hub 1-0:1.0: 1 port detected

# 交换机 / DSA
rtl960x-switch: gphy1 bmcr=1140 ... gphy4 bmcr=1140
rtl960x-switch lan1..lan4: PHY [user_mii:01..04] driver [Generic PHY]
rtl960x-gmac 18012000.ethernet eth0: entered promiscuous mode
DSA: tree 0 setup
rtl960x-switch: Link is Up - 1Gbps/Full - flow control off
```

PC 侧 `ping 192.168.5.1` 0 ms 通，LAN 数据面正常。

### 5. 结论与后续

- 之前判定"PHY 没配好"是**误判**：PHY 参数回放一直是对的，卡点全在控制器访问字节序。
- 自研的 2.5 s 延迟 PHY 回放可以保留（`ehci-platform.c` / `ohci-platform.c` 内联），不必等上游 `phy-rtk-usb2` 的 RTL9607C 支持。
- 启用 SWAP_IO_SPACE 后，凡是用 `readl/writel` 访问 SoC 寄存器的驱动都必须改 `__raw_*`（或 regmap 加 `REGMAP_ENDIAN_BIG`）。本板已处理：`reset-simple`、`rtl960x_gmac`、`rtl960x_dsa`；未处理但无影响的：`pcie-realtek`（DTS 里 PCIe 节点未启用）。
- 剩余待办：插 USB 5G 上网棒验证 RNDIS/NCM 枚举与拨号；把这轮 Kconfig/驱动改动固化成 `target/linux/realtek/patches-6.18/` 下的正式补丁文件。

---

## 九、文件清单

### 文档（仓库内）
- `README.md`（仓库根）—— 项目总览与当前状态
- `docs/pt952g-openwrt-install.md` —— 安装现状与维护手册
- `docs/pt952g-usb5g-plan.md` —— USB 5G 方案与执行情况
- `docs/pt952g-openwrt-feasibility.md` —— 2026-12-13 评估快照 + 事后勘误
- `docs/legacy-en7526fu-bringup.md` —— 历史文档（EN7526FU 误判期，勿参考）
- `docs/pt952g-usb-progress.md` —— 本文件
- `rtl960x/README.md` —— 目标文件说明（DTS / device.mk / config.seed）
- `D:\project\laipu\_docs\board.jpg` —— 主板照片（未入仓库）

### 内核补丁（按代）
- `_deploy/applypatch3.py` —— 首版：dump + `/proc/usbpoke`
- `_deploy/applypatch4.py` —— postcore 直接跑（**会卡死**，历史版）
- `_deploy/applypatch5.py` —— 延迟 workqueue + 全步骤打点
- `_deploy/applypatch6.py` —— 提前到 probe（**会卡死**，历史版）
- `_deploy/applypatch7.py` —— 控制器等 PHY（completion）
- `_deploy/applypatch8.py` —— PHY 回放定稿版（nibble 修正 + 回读校验 + HCRESET 自检）
- `_deploy/applypatch11.py` / `run11.sh` —— **第 11 版**：`MACH_REALTEK_RTL` 加 `select SWAP_IO_SPACE` + `reset-simple` 改 `__raw_*`
- `_deploy/applypatch12.py` / `run12b.sh` —— **第 12 版**：GMAC / 交换机 regmap 加 `REGMAP_ENDIAN_BIG`
- `_deploy/persist12.sh` —— 把 build_dir 改动回写 `files-6.18`，并从 dl 的原始 tar 生成 827/828 补丁
- `_deploy/fix827.py` —— 把 827 重做成最小 hunk（首版混进了别补丁的内容）
- `_deploy/reinject_phy.py` —— prepare 后把 PHY 回放块重新注入并固化（`postcore_initcall.h` 不存在的坑也在这里修）
- `_deploy/export12.sh` —— 把补丁与驱动导出到仓库 `rtl960x/patches/kernel-6.18/`

### 固化后的正式产物（仓库内）
- `rtl960x/patches/kernel-6.18/827-mips-rtl960x-enable-swap-io-space.patch`
- `rtl960x/patches/kernel-6.18/828-reset-simple-use-raw-accessors.patch`
- `rtl960x/patches/kernel-6.18/files-6.18/…`（`clk-rtl83xx.c`、`ehci-platform.c`、`ohci-platform.c`、`rtl960x_gmac.c`、`rtl960x_dsa.c`）
- `rtl960x/patches/kernel-6.18/README.md` —— 这批改动的说明与部署步骤

### 烧写/串口工具
- `_deploy/flash2.ps1` —— 登录/reboot/YMODEM 一体（`-ColdBoot` 抢冷启动提示符）
- `_deploy/bootnew.ps1` —— 启动并抓日志
- `_deploy/shcmd.ps1` + `cmds*.txt` —— 串口批量执行 shell 命令
- `_deploy/ubcmd.ps1` / `ubraw.ps1` / `peek.ps1` —— U-Boot 命令、原始字节、存活探测
- `_deploy/buildusb2.sh` / `run6.sh` / `run7.sh` / `run8.sh` —— 后台编译
- `_deploy/getk5.sh` —— 从 sysupgrade bin 提取 uImage
- `_deploy/wsl-setup.sh` —— WSL 换镜像源 + 装编译依赖（一次**建环境**用，详见 `pt952g-build-env.md`）
- `_deploy/wsl-bootstrap.sh` —— 拉 OpenWrt main 快照 + 套 dts/device.mk/config.seed
- `_deploy/wsl-fetch-openwrt.sh` —— 下载源探测（codeload / gh-proxy / ghfast / kkgithub）

### 日志
- `_deploy/boot_usb6/7/8.txt` —— 各版启动日志
- `_deploy/ymodem5..9.log` —— 各次烧写记录
- `_deploy/dump_sys.txt` —— 原厂 `0x18000000~0x180007ff` 寄存器全文（金标准）

### 备份（**勿动**）
- `_backup/pt952g-stock-20261213/` —— 原厂 mtd0..mtd13、stock-boot-console.bin、README、md5 清单

---

## 十、根因定位：USB 中断号写错 24 条线（第 15 版，2026-12-15）

### 1. 现象与排除过程

第 13 版的状态是"4G 棒能枚举、描述符能读到，但 `set_config` 稳定 `-71`；换两个 U 盘则连 `new high-speed USB device` 都不打印"。为区分"host 侧问题"和"设备侧问题"，做了两组对照：

- **换设备对照**：换过两个 U 盘，行为一致 → 不是某一支棒子的问题。
- **同一硬件跑原厂固件**：U-Boot 里 `setenv bootargs_base "console=ttyS0,115200 init=/bin/sh"` + `run b0` 起原厂系统，插着的 U 盘当场被认成盘：

```
usb 1-1: new high-speed USB device number 2 using rtl86xx-ehci
usb-storage 1-1:1.0: USB Mass Storage device detected
scsi 0:0:0:0: Direct-Access  Move  Speed SD 3.1
sd 0:0:0:0: [sda] 122880000 512-byte logical blocks: (62.9 GB/58.5 GiB)
 sda: sda1
```

同一个口（`0x18021200` 主控）、同一支 U 盘 → **VBUS、PHY 调参、DMA coherency 全部排除**，问题只可能在我们的 host 侧软件配置。

### 2. 决定性证据：中断一次都没进来

设备侧（我们的 OpenWrt）读寄存器与中断表：

| 项 | 值 | 含义 |
|---|---|---|
| `USBSTS`（`0x18021214`） | `0x0000000c` | `PCD`+`FLR` 已置位，USB IP **正在拉中断** |
| `USBINTR`（`0x18021218`） | `0x00000037` | `PCE` 等中断**已使能** |
| `USBCMD`（`0x18021210`） | `0x00010005` | 控制器运行中 |
| `/proc/interrupts` | `28: 0 0 0 0 MIPS GIC 48 ohci_hcd:usb1, ehci_hcd:usb2` | **四个 CPU 计数全 0** |

控制器在拉中断、CPU 一个都没收到 → 中断号接错了。这也解释了全部症状：

- 开机前就插好的设备能被认到（初始端口扫描不依赖中断）；
- 之后的热插拔永远发现不了（端口变化中断进不来）；
- 传输靠 EHCI 的"丢中断兜底"机制每 200ms 轮询，于是描述符读取慢 14 秒、`SET_CONFIGURATION` 这种无数据阶段的控制传输容易被打断成 `-71`（EPROTO）。

### 3. 中断号是怎么算错的

DTS 里原本写的是 `GIC_SHARED 41`，依据是原厂日志 `rtl86xx-ehci.1: irq 33` + "厂商编号比 GIC 共享基址偏移 +8" 的猜测。实际两处都错：

1. **偏移不是 +8**：原厂 `irq` 是虚拟号，与真实 hwirq 的差值是 **+9**（三个设备交叉验证）；
2. **DT 的 `GIC_SHARED` 编号本身还要减 7**（该 binding 从共享线 0 开始数，驱动内部再加 7 条 local 线）。

原厂 `/proc/interrupts`（`init=/bin/sh` 下 `mount -t proc proc /proc` 后读取）：

```
 16: 6501 0  MIPS GIC  EXT_TIMER
 17: 0 6487  MIPS GIC  EXT_TIMER
 31: 0 0     MIPS GIC  apl_sw
 33: 87 0    MIPS GIC  ehci_hcd:usb1, ohci_hcd:usb2   ← USB
 37/38:      MIPS GIC  apl_gpio / apl_gpio2
 39: 154 0   MIPS GIC  serial                        ← 串口
 61: 0 0     MIPS GIC  aipc_irq
 76/77:      MIPS GIC  IPI_resched
```

对照我们内核的 hwirq：

| 设备 | 原厂虚拟号 | 我们的 hwirq | 差值 |
|---|---|---|---|
| 串口 | 39 | 30 | 9 |
| eth0 | 52 | 43 | 9 |
| IPI_resched | 76 / 77 | 67 / 68 | 9 |
| **USB（ehci+ohci 共用）** | **33** | **24**（= 33 − 9） | 9 |

于是 `GIC_SHARED = 24 − 7 = 17`。旁证：早前读 `GIC_SHARED_PEND`（bank0）时置位的正是**第 24 位**，与推导一致。

### 4. 改动

`rtl960x/rtl9603_yhtc_pt952g.dts` 两个 usb 节点（`_deploy/fixirq.py` 同步到 `/srv/openwrt` 构建树）：

```dts
usb_ohci: usb@18020200 { interrupts = <GIC_SHARED 17 IRQ_TYPE_LEVEL_HIGH>; ... };
usb_ehci: usb@18021200 { interrupts = <GIC_SHARED 17 IRQ_TYPE_LEVEL_HIGH>; ... };
```

第 14 / 15 版产物基线：

| 版本 | 内容 | uImage 大小 | crc32 |
|---|---|---|---|
| 第 13 版 | SPI-NAND/ECC 修复 | 3 796 736 | `11c9fb28` |
| 第 14 版 | + USB net/serial/storage 模块（`DEVICE_PACKAGES`） | 3 796 736 | 未单独记录（内核未变，只多编了 kmod） |
| 第 15 版 | + USB 中断号 41 → 17 | 3 796 736 | `67b285f1` |

> 说明：内核 `vmlinux` 没变，只有末尾内嵌的 DTB 变了，所以 uImage 总大小不变、crc 变化；已用 `dtc` 反编译确认内嵌 DTB 里 `interrupts = <0x00 0x11 0x04>`（= 17）。

### 5. 第 15 版实测：中断确实通了（2026-12-15 01:00）

烧入后（写入端 CRC 回读 `67b285f1` 与源一致）：

```
28:  23  0  0  0  MIPS GIC  24  ohci_hcd:usb1, ehci_hcd:usb2   ← 计数不再为 0
usb 2-1: new high-speed USB device number 2 using ehci-platform   3.84 s
usb 2-1: New USB device found, idVendor=346d, idProduct=5678      4.02 s（+170 ms）
usb 2-1: Product: Speed SD 3.1 / Manufacturer: Move
```

对比修复前：描述符读取从 **14 秒** 降到 **170 毫秒**，`can't set config #1, error -71` **完全消失**。中断挂在线 24 上，与推导的 hwirq 完全一致。

### 6. 第 16 版：kmod 为什么没进镜像（问题与修正）

第 14 版虽然把 `DEVICE_PACKAGES` 写进了 `rtl960x.mk`，但设备上 `/lib/modules/6.18.67/` 里依然只有 `crc-ccitt`、`usb-storage` 全无 —— 原因：

- `DEVICE_PACKAGES` 只喂给 **image builder**（`include/image.mk` 里的 `PACKAGES`），**不会**让包被编出来；
- 源码编译时包必须先在 `.config` 里选中（`CONFIG_PACKAGE_xxx=y`），否则 `opkg` 阶段无包可装，rootfs 与第 13 版逐字节相同（7 475 455 字节，这也是当时"加了模块但 sysupgrade 大小没变"的原因）。

第 16 版修正：在 `.config` 与 `config.seed` 里同时选中
`kmod-usb-net`、`-rndis`、`-cdc-ether`、`-cdc-ncm`、`-qmi-wwan`、`-cdc-mbim`、`kmod-usb-serial`、`-serial-option`、`kmod-usb-acm`、`kmod-usb-storage`、`usb-modeswitch`。

### 7. 教训

- **原厂 `irq` 日志不是 hwirq**，是虚拟号，必须用多个已知设备反推偏移，不能凭"看起来像 +8"就套。
- **热插拔失灵 + 已插设备能认 + 传输极慢**，这三个症状同时出现，优先怀疑收不到中断，而不是 PHY 或供电。
- 判断 host 侧是否正常，最快的办法是**同一硬件跑原厂固件**，一次就把"硬件坏"这条分支砍掉。
---

## 第 29 版（2026-12-15 上午，当前实机版本）

### 8. kmod 为什么一直进不了镜像（总根因链，已全部踩平）

这一条是整轮最大的工程收获。前 28 版所有"加了驱动却没生效"的失败，根因按顺序是：

1. **串口 YMODEM 只写 k1（内核），rootfs 从来没更新过**。任何 kmod 都在 rootfs 里，所以无论 `.config` 怎么改都不可能出现在系统里。→ 解决方案：`_deploy/flash3.ps1`，一次 U-Boot 会话顺序烧两个镜像：内核 → k1（`0x2b80000` / `0x800000`）、rootfs → mtd7（`0x3380000` / `0x1780000`），每个都走 `crc32 源 → spi_nand erase → write → read 0x86000000 → crc32 目标` 全流程校验。
2. **这版 OpenWrt 用 apk 而不是 opkg**，`DEVICE_PACKAGES` 只喂 image builder，不编包；`CONFIG_PACKAGE_kmod-*` 会掉进依赖地狱：
   - `kmod-usb-serial-option` 缺 `option.ko`（内核 `.config` 没刷新）；删内核 `.config` 又会让 make 报 `No rule to make target`；
   - `kmod-usb-net` 依赖 `kmod-usb-core`，但 **`CONFIG_USB=y`（内建）时该包根本不存在**，我加的占位包会被真 KernelPackage 覆盖；`kmod-usb-common` / `kmod-nls-base` 同理。
   - 用 `_deploy/fix_usbdeps.py` 把 `usb.mk` 里 `usb-core` 对 `kmod-usb-common` 与 `$(call AddDepends/nls)` 的依赖删掉。
   - 改内核配置会改变 kernel hash → 旧 `.apk` 全部报 `breaks: kernel-6.18.67~<hash>`，必须删 `bin/targets/realtek/rtl960x/packages/*.apk` 与 `ipkg-mips_24kc/kmod-*` 重编。
3. **第 27 版"编译失败"是假失败**：`find: The relative path 'Data/Default/connector_runtime/shims' is included in the PATH` —— **WSL 继承了 Windows 的 PATH**，`package/install` 阶段的 `find -execdir` 直接报错。修法：`env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 V=s`。

**最终采用的最干净方案（绕开所有 kmod 打包）**：

- 12 个 `.ko` 直接放进 target 覆盖层 `target/linux/realtek/rtl960x/base-files/lib/modules/6.18.67/`（`_deploy/setup_usbmods2.sh` + `_deploy/cp_cdc.sh`；注意 `cdc-acm.ko` / `cdc-wdm.ko` 是**连字符**命名）；
- 写 `base-files/etc/init.d/usbmodem`（`START=39`，逐条 `insmod`，因为 rootfs 里没有 depmod 索引）；
- 在 `target/linux/realtek/rtl960x/config-6.18` **钉住 12 个内核符号**为 `=m`（`CONFIG_MII`、`USB_USBNET`、`USB_NET_CDCETHER`、`USB_NET_RNDIS_HOST`、`USB_NET_CDC_NCM`、`USB_NET_QMI_WWAN`、`USB_NET_CDC_MBIM`、`USB_ACM`、`USB_WDM`、`USB_SERIAL`、`USB_SERIAL_WWAN`、`USB_SERIAL_OPTION`），`.config` 里所有 `CONFIG_PACKAGE_kmod-usb-*` / `usb-modeswitch` / `kmod-mii` / `kmod-nls-base` 全部注释掉。

**验收方法（血泪）**：镜像大小不变不代表没改，root 在 tar 里固定 3 670 020 字节，必须

```bash
unsquashfs -l sysupgrade-yhtc_pt952g/root | grep modules/6.18.67
```

烧写后 `ls /lib/modules/6.18.67/*.ko | wc -l` → **50**。

**已知遗留 bug**：`cdc_mbim` / `qmi_wwan` 在 dmesg 里报 `Unknown symbol usb_cdc_wdm_register (err -2)` —— `init.d/usbmodem` 里 `cdc-wdm` 排在它们之后加载，调换顺序即可（尚未改，本机不用这两个驱动，不影响 RNDIS）。

### 9. 4G 棒：从"完全看不见"到"认得出但每 4 秒自复位"

第 29 版起来后插上 4G 棒，dmesg 稳定复现这个循环：

```
usb 1-1: new high-speed USB device number N using ehci-platform
usb 1-1: New USB device found, idVendor=19d2, idProduct=0581
usb 1-1: Product: SZXF Mobile Boardband
rndis_host 1-1:1.0 eth1: register 'rndis_host' ..., ZTE RNDIS device, 34:4b:50:00:00:00
... 3~12 秒后 ...
usb 1-1: USB disconnect, device number N
rndis_host 1-1:1.0 eth1: unregister ...
```

关键判据：

- 掉线前**没有任何 USB 错误码**（没有 `-71`、没有 `device descriptor read`、没有 `reset`），是设备自己从总线上消失 → 设备侧自我复位。
- `cat /sys/kernel/debug/usb/devices`：`#Ifs=7`、`MxPwr=500mA`，if0/if1 被 `rndis_host` 接管，if2/if3（vendor ff）无驱动。
- 把 `rndis_host` 从接口上 `unbind` 后，循环照旧 → **不是驱动交互触发的**。
- 同一端口插 U 盘（`346d:5678`，100mA 级）能稳定数分钟 → **USB 总线本身没问题**。
- 结论：棒子每 4 秒自己掉一次，最可能是 **500mA 供电拉不起来 / 内部看门狗**，软件侧已无手段。

下一步（需要动手）：换**带外部供电的 USB HUB** 复测；或换一根已知在 PC 上稳定的上网棒。两者都能一票定性。

### 10. LAN 数据面：链路通、双向零帧（未解）

用户在「1-千兆」(lan1) 和「3-百兆」(lan3) 都试过，都拿不到 IP。系统侧结论：

- **链路层正常**：`lan3` `carrier=1`，`ethtool lan3` 显示 `Link is Up - 100Mbps/Full`，PC 侧网卡也是 Up/100M。
- **双向零流量**：交换机 MIB `tx_packets: 113~139`、`rx_packets: 0`；`etherStatsCrcAlignErrors/DropEvents/PortInDiscards` 全 0（不是被过滤）；`/sys/class/net/{lan1..lan4}/statistics/rx_packets` 与 `eth0` 全 0；PC 侧 20 秒 `ReceivedBytes` 增量 0 而 `SentBytes` 增量 342（PC 确实在发 DHCP）；`logread` 里一条 `DHCPDISCOVER` 都没有。
- **已排除**：① 插错口；② VLAN 过滤（`vlan_filtering=0` 后依旧）；③ 每端口最大接收帧长（`0x1b011028/2c/30/34/38/4c` 全 `0x5f6`=1526，port0 `0x3ff0`）；④ 端口能力寄存器（port2 `FORCE_P_ABLTY(0x30001d4)=0`、`ABLTY_FORCE_MODE(0x3000240)=0`；手工写 `0x95`/`0xffff` 回读一致，rx 仍 0。对照 CPU port9 `0x30001f0=0x96`，说明 usbpoke 读写有效）；⑤ STP 阻塞（dmesg 明确 `port 3(lan3) entered forwarding state`）；⑥ dnsmasq 未运行（2 个进程，监听 `0.0.0.0:67`）。
- **同时存在的老问题**：每个端口都报 `failed to add FDB entry: -ENOSPC`（连交换机自身 MAC 都装不进 L2 表），来自 `drivers/soc/realtek/otto_table.c` 写 L2 表后 `hit_bit` 未置位；但它与本轮 rx=0 未必同因。
- **最可信假设**：交换机端口 MAC 与内部 GPHY 之间的数据通路（MII/RGMII mux 或端口 MAC 使能）未被初始化 —— 证据是"链路上两个方向都没有帧"，而原厂固件下 LAN 是好用的。
- **待做**：原厂固件对照（`_deploy/ubvendor.ps1`，走 `setenv bootargs_base "console=ttyS0,115200 init=/bin/sh"` + `run b0`，不要 saveenv）。这轮没做成：脚本要求先看到 `OpenWrt` / `root@` 才继续，当时抓到的是启动中途的 failsafe 提示，于是空等 120 秒 `SYNC_FAIL`。下次先从串口确认停在 `root@OpenWrt:~#` 再抓。

### 11. 这轮的性能刻度与教训

- 串口实测 **11.0 KB/s**：内核 3.7 MB ≈ 5.6 分钟，rootfs 3.67 MB ≈ 5.5 分钟，加擦写校验全程约 **35 分钟**一次。
- **后台 Bash 任务会被"用户新消息"直接中断**（`ymodem29` 就在 `spi_nand write` 阶段被中断，k1 被擦到一半）。改用独立进程即可：`Start-Process -FilePath pwsh -ArgumentList ... -WindowStyle Hidden -PassThru`，PID 28160 全程存活。
- `shcmd.ps1 -PerCmd` 单位是**毫秒**；`wsl bash -c "...$K/..."` 里的 `$` 会被 PowerShell 吃掉，需要写成 .sh 文件执行。

### 9.1 已解决（2026-12-15 03:00）：棒子要的是「枚举后 3 秒内被 open」

- **带电 HUB 复测**：拓扑变成 `1-1.2`（棒子）+ `1-1.4.1`（U 盘）挂在同一个 HUB 下，棒子**依旧 12 秒一次循环** → **供电这条排除**。
- **关键实验**：后台跑 `while true; do ifconfig eth1 up; sleep 1; done`，45 秒后 dmesg **停在最后一次 `register` 上不再掉线**，`ifconfig eth1` 变成 `UP BROADCAST RUNNING`，`RX packets 19`（棒子确实在发帧）。
- **结论**：这类 RNDIS 上网棒必须在枚举后约 3 秒内被 host `open()`（即发出 RNDIS INIT），否则它自己的固件看门狗会把设备复位 —— 表现就是"没有错误码的 USB disconnect"。
- **永久方案（已进镜像）**：
  - `etc/uci-defaults/97-pt952g-wwan`：建 `wwan` 接口（`proto dhcp` / `device eth1` / `metric 5`），并加入 `firewall.@zone[1]`（wan 区）；
  - `etc/hotplug.d/usb/10-wwan`：USB 设备插入后 1 秒把 `eth*` 拉起来兜底。
  - 让 netifd 持住这个 dhcp 接口即可稳定（实测 `ifstatus wwan` → `up: true`，之后 dmesg 再无掉线）。
- **联网实测**：`udhcpc` 从棒子拿到 `192.168.10.100/24`，网关 `192.168.10.1`（RTT 0.9ms，通），但公网 8.8.8.8 / 域名都不通 —— **棒子自身没有数据服务**（用户确认"棒子本身没网"）。所以"USB WAN 能不能上网"这一环，等有一根能上网的棒子/卡即可验证，链路上已经没有未知项。
- **第 30 版镜像**：内核 `3 798 249 B / crc32 90e89742`（未变），rootfs `3 670 020 B / crc32 ea2fd8e0`（含上述两个脚本）。

### 12. 刷机通道：为什么还不能走网页/SSH，以及怎么提速

结论先说：**网页 `sysupgrade` 和 SSH 刷机都依赖以太网，而 LAN 数据面双向零帧（第十节），设备收不到包，所以这两条现在都不可用**；U-Boot 里的 TFTP 也不行（U-Boot 不初始化交换机，网口没有链路）。

现实的三条路：

| 路径 | 现状 | 代价 |
|---|---|---|
| 串口 YMODEM @115200 | 可用 | 双镜像约 35 分钟 |
| 串口 YMODEM @921600（新） | 可用，见下 | 约 2~3 分钟 |
| USB 网卡做带外管理（未做） | 需在镜像里加 `r8152` / `asix` / `smsc95xx` 驱动 | 一次性，之后网页/SSH 都是秒级 |

**串口提速做法**：U-Boot 支持 `baudrate` 环境变量，`setenv baudrate 921600` 后控制台立刻切档（不 `saveenv`，下次上电仍是 115200）。新增 `_deploy/flash4.ps1`：烧写前先切档并回读提示符确认，失败自动退回 115200，其余流程与 `flash3.ps1` 完全一致。

### 12.1 第 30 版实测耗时与刷机提速（2026-12-15 03:31）

rootfs 3 670 020 B（`ea2fd8e0`）一次完整烧写的分段实测：

| 阶段 | 耗时 | 说明 |
|---|---|---|
| YMODEM 上传 | 5 分 27 秒 | 11.0 KB/s，1 KB 块逐块 ACK，已是 115200 下的协议上限 |
| 擦除 24 MB 整分区 | 2 分 00 秒 | `spi_nand erase 0x3380000 0x1780000` → 188 块 |
| 写入 3.67 MB | 7 分 00 秒 | NAND 物理速度，无法压缩 |
| 回读 24 MB + CRC | 4 分 10 秒 | 读的是整个分区，但 CRC 只算 3.67 MB |
| 合计 | **约 18 分 40 秒** | 回读 CRC `ea2fd8e0` 与源一致，`ALL OK` |

**波特率上限已封顶**：`921600`、`460800`、`230400` 三档全部试过（`setenv baudrate` 后切换串口再回读提示符），U-Boot **都没有回应**，脚本自动回退 115200 并保持可用。结论：**这块板子的 U-Boot 控制台只有 115200**，不存在"把串口开快"这条路。

**因此提速只能从"少搬数据"下手**（已改进 `flash4.ps1`）：

- 擦除只擦"写入长度向上对齐 128 KB 块"的范围：24 MB → 3.8 MB，省约 **1 分 50 秒**；
- 回读只回读同一范围，CRC 仍只比对 3.67 MB，校验强度不变，省约 **3 分 40 秒**；
- 预计单次 rootfs 烧写从 18 分 40 秒降到 **约 13 分钟**。

**更值得记住的一条**：纯配置/脚本改动**根本不需要刷固件**。把脚本写进 overlay（`/etc/...`，掉电不丢），走串口几 KB 只要几秒 —— 本轮的 `97-pt952g-wwan`、`10-wwan` 就是这么先在设备上验证成功的，确认有效才回填镜像。日常迭代按这个来，只有内核/大改才付 13 分钟的代价。

---

## 13. 原厂固件对照实验：LAN 硬件是好的（2026-12-15 03:5x）

第 29 版留下的最后一个悬念"LAN 到底是硬坏还是驱动错"，本轮终于做成对照实验并被**一票定性**。

做法：U-Boot 里 `setenv bootargs_base "console=ttyS0,115200 init=/bin/sh"` + `run b0` 起原厂 bank A（原厂内核 `Linux 3.18.24 [luna SDK V3.1.0]`，Youhua Smart Home Gateway Software），拿到 `#` shell 后在 shell 里 `exec /sbin/init` 让原厂用户态完整启动。

结果：

- 原厂固件启动日志出现 `IPv4+IPv6 both bridge`、`total 1 vlan values` 等 LAN 建桥动作，最终到 `login:`；
- **电脑侧（Realtek USB GbE，DHCP 已启用）自动拿到 `192.168.5.2/24`，默认网关 `192.168.5.1`** —— 这个租约只可能来自原厂固件的 DHCP 服务，说明 DISCOVER/OFFER/REQUEST/ACK 四个包**双向都过了线**；
- **ARP 也解出来了**：`192.168.5.1 → 34-E7-1C-83-63-8C`（本机 MAC），二层双向正常。

结论：

1. **交换机的 PHY、变压器、RJ45、端口 MAC 全部正常**，不存在"硬件坏了"这条分支；
2. 问题 100% 在**我们这套 OpenWrt DSA 驱动/板级初始化**里；
3. 因此下一步不需要再怀疑硬件，可以放心在驱动侧做对照排查（候选方向：端口映射是否与丝印一致、CPU tag 的 insert/aware 配置、端口 MAC 使能与 MII/RGMII mux、L2 表 `hit_bit` 导致的 `-ENOSPC`）。

补充记录：

- 原厂固件下 ICMP/TCP 80/23 不通（`Request timed out`、端口 closed），但 DHCP + ARP 已足以证明数据面正常，ICMP 很可能被原厂防火墙挡掉；
- 原厂 root 口令不在 rootfs 里（`/etc/passwd` 是 `-> /var/passwd`，运行时由 `monitord` 按 `config` 分区配置生成），从备份里翻不到明文，因此**没能在原厂固件里直接 dump 交换机寄存器**；若要抄原厂寄存器值，需要从 `config` 分区（`mtd3.bin`）里找账号配置，或改走"原厂内核 + 自己的读寄存器手段"这条路。

---

## 14. 第 31 版：`PHY_PATCH_DONE` 取证 + 一次把串口打死的操作事故（2026-12-15）

本节只做**取证**和**记账**，没有产出新镜像 —— 实机仍然是第 30 版（内核 `90e89742` / rootfs `ea2fd8e0`）。

### 14.1 `/proc/usbpoke` 到底支持什么（源码实读）

`/proc/usbpoke` 不是一个独立驱动，它挂在 **时钟驱动** `drivers/clk/realtek/clk-rtl83xx.c` 里（`rtl960x_usb_gate_init()` → `proc_create("usbpoke", 0200, ...)`），只开放 write、不开放 read。命令表（源码 `rtl960x_usbpoke_write()`，1100 行起）：

| 命令 | 语法 | 行为 |
|---|---|---|
| `r` | `r <偏移hex> [个数hex]` | 从偏移开始**连续**读 N 个 32 位寄存器，每个都 `pr_info` 一行；**省略个数时 N=1** |
| `w` | `w <偏移hex> <值hex>` | 整字写入，回显 `usbpoke: <偏移> <- <值>` |
| `m` | `m <偏移hex> <掩码hex> <值hex>` | 读改写：`(old & ~mask) \| (v & mask)`，回显 `old -> new` |
| `p` | `p` | 重放原厂 USB PHY 初始化序列（`rtl960x_usb_phy_run(1)`） |

要点：**偏移是相对 `0x18000000` 的**，交换机基址 `0x1b000000` → 写交换机寄存器时偏移要加 `0x3000000`。

### 14.2 本轮拿到的关键数值

```
echo "r 3000114" > /proc/usbpoke
→ usbpoke: 3000114 = 00000000
```

`0x114` 就是驱动里的 `RTL960X_WRAP_GPHY_MISC`，`BIT(0)` = `RTL960X_PHY_PATCH_DONE`。读回 **0** 意味着：

1. 该位确实**没有被置起**；
2. 与源码静态检查的结论完全吻合 —— `WRAP_GPHY_MISC` / `PHY_PATCH_DONE` 在 `rtl960x_dsa.c` 里只有 `#define` 和注释（注释写明"PHY_PATCH_DONE 让 SoC 接管 PHY 控制，必须在 PHY 被 probe 之前置位"），**全驱动没有任何一处代码去写它**；
3. 这是目前 LAN 不转发的最强单一嫌疑之一，但**还没有被实验证实**（置位动作没做成，见下）。

### 14.3 事故记录：一条 `r` 命令把串口打死

为了验证"置位后 LAN 是否恢复"，执行了 `echo "w 3000114 1" > /proc/usbpoke`。问题出在同一次会话里紧邻的一条 `r`：**个数参数被传成了一个巨大的值**，驱动 `while (n--) { pr_info(...); a += 4; }` 就开始从 `0x3000114` 一路往后 dump，读不到的地方照样打印 `bad0bad0`（读不报错，所以循环不会自己中断）。

后果与教训：

- 115200 波特率下每秒只能吐出几百字节，一次 dump 就是几十万行，**串口带宽被 100% 占死**；
- 打印发生在**发起 `write()` 的那个进程的内核上下文里**，所以 `Ctrl-C`、`Ctrl-\` 全部无效 —— 信号要等 `write()` 返回才可能被处理，而它永远不返回；
- shell 被这个 `write()` 挡住，**后面输入的命令只会被 tty 回显、不会被执行**；
- 唯一恢复手段是**断电重新上电**（软件方式复位会让 SPL 卡死，同样不能用）。

由此定下的三条硬规则，写进操作手册：

1. **只用 `w` 和 `m`，不要用 `r`**；必须读回时，只允许 `r <偏移>` 且**显式带个数 1**（写成 `r 3000114 1`）；
2. **一次串口会话只发一条 usbpoke 命令**，回显确认后再发下一条，绝不把 `w` 和 `r` 串在同一个 cmd 文件里；
3. 驱动侧给 `n` 加硬上限（建议 64），`n > 64` 直接 `-EINVAL` —— 这属于必须修的防护，已列入待办。

### 14.4 下一轮怎么接着做（不动硬件、不需要重新取证）

1. **先补防护再上机**：把 `usbpoke` 的 `r` 个数钳到 64，顺手加一条 `r1 <偏移>` 单读命令，避免重演 14.3；
2. **验证 `PHY_PATCH_DONE` 假设**：`echo "m 3000114 1 1" > /proc/usbpoke`（掩码写，比裸 `w` 安全），然后**电脑侧打流量 + 设备侧 `cat /sys/class/net/lan3/statistics/rx_packets`**，一条命令看结果；
3. 若置位无效，按第 13 节列的候选继续：CPU tag `insert/aware`、用户端口 enable、`MII/RGMII` mux、L2 表 `hit_bit` 导致的 `-ENOSPC`；
4. 每验证一条就把结论回填本文件，并且**只有确认有效才回填镜像** —— 配置类改动直接写 overlay，几秒钟生效，不用付 13 分钟的刷机成本。

### 14.5 本轮之后仍未完成的事（与 README 第 9 节同步）

- **LAN 数据面仍然不通**：这是用户核心诉求"4 个 LAN 口做下游"的唯一拦路石，硬件已排除，责任在驱动；
- **网页/SSH 刷机仍不可用**：依赖 LAN 通；U-Boot 侧没有 `ping`、`tftpboot` 也不可用，因此"网线传固件"这条路当前是死的，唯一通道仍是串口（优化后约 13 分钟/次）；
- `init.d/usbmodem` 模块加载顺序（`cdc_mbim`/`qmi_wwan` 在 `cdc-wdm` 之前，报 `Unknown symbol usb_cdc_wdm_register`）；
- 构建树改动（`uci-defaults`、`hotplug`、12 个 `.ko`、`config-6.18`、`usb.mk`、`.config`）尚未导出成 git 补丁；
- `mtd8 rootfs_data` 启动报 `jffs2: cannot read OOB`（overlay 实为 ext4，不影响）；
- WiFi、LED、GPON/EPON、VoIP：板上无 radio、LED 属交换机闭源引擎、光口 23 个闭源 ko，均已判定不做。
