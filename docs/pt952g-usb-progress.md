# PT952G USB 打通工程 · 进度归档

> 更新时间：2026-12-14 21:00
> 设备：友华 PT952G，板号 `PT936G REV1.0`，RTL9607C subtype 08 rev A（4 核 MIPS 大端，SPI-NAND 256MB）
> 文档位置：本文件与同目录文档均已纳入 `pt952g-openwrt` 仓库 `docs/` 目录
> 目标：**USB 口可用**，插 USB 5G 上网棒（RNDIS/NCM）上网，其余 LAN 口做下游
> 已确认放弃：WiFi（板上无 radio）、LED（交换机 LED 引擎闭源）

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
| **EHCI 复位握手** | ❌ 未通过 | `can't setup: -145`（HCRESET 等不到完成） |
| **OHCI 初始化** | ❌ 未通过 | `init err (c8300000 0000)` / `startup error -79` |
| 5G 上网棒联网 | ⏸ 阻塞 | 依赖上两项 |
| **以太网数据面** | ❌ 新发现问题 | 链路 Up 1Gbps，但四个 LAN 口收包计数全 0 |

---

## 二、已完成（可复用的成果）

### 1. 系统底座

- **4 个 LAN 口 DSA 打通**，按丝印反序命名：
  `lan1` = 最右"1-千兆"，`lan2` = 3-百兆，`lan3` = 2-百兆，`lan4` = 最左"4-百兆"（WAN / switch.2 / VLAN2 / DHCP）
- **没有 br-lan**：LAN 是 DSA 端口组 `switch.1`，`192.168.1.1/24` 直接配在 `switch.1` 上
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

### 5. 最新修正（第 8 版，正在烧入验证）

| 修正 | 依据 |
|---|---|
| 只做 port2（`0x18140300`），彻底不碰 `0x18140200` | 读 port1 ext 会锁死总线（已实测） |
| 清 `0x18000508` bit27/28 | 厂商 `bsp_usb_init_9607c()` 在 EHCI2 初始化前 `&= ~USB3_CAP_MASK`；我们读出 `0x18000000`，原厂是 `0` |
| `utmi_wait()` 前补 `mdelay(1)` | 厂商每个 UTMI 访问前都等 1ms |
| **PHY 子地址修正**：写路径 **不减** `0x20` | 厂商 `__ehci_phy_write` 原样拆 nibble（`0xF4` → 发 `4`、`F`）；只有 `__ehci_phy_read` 才 `reg -= 0x20`。之前 36 条参数全写到错误子地址 |
| 加 PHY 回读（`f4 / e0 / e7`） | 验证参数是否真的写进 PHY |
| 加 HCRESET 自检打印 | 不依赖控制器 probe 就能判断复位能否完成 |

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

### 立即（本轮烧写后）

- [ ] 启动抓日志，看两行关键输出：
  - `hcreset OK / TIMEOUT`（自检）
  - `readback f4=.. e0=.. e7=..`（PHY 是否真被写入）
- [ ] 若 HCRESET OK → EHCI 起来 → 插 5G 上网棒 → 查 `lsusb`、`ip link`（期望出现 `usb0`）、`dmesg | grep -i rndis/ncm`

### 若 HCRESET 仍 TIMEOUT（下一批假设，按优先级）

- [ ] 写 `0x18000504 = 0x41004000`（原厂值，疑为 USB2 PHY PLL 控制）
- [ ] 核对 `0x18000600` 的 bit31（厂商 `|= (1<<31)`，我们读回是 0，疑为只写使能）
- [ ] 试 `CONFIGFLAG`（`0x21240` bit0）后再复位
- [ ] 谨慎试探 `0x18021000` 控制器（**读它有锁死风险**，需先备份寄存器）

### 以太网数据面（**新发现，必须解决**）

- [ ] 现象：`lan1` 内核报 `Link is Up - 1Gbps`，PC 网卡也 `Up 1Gbps`，但
  - 设备 `lan1..lan4` 的 `rx_packets` 全为 `0`
  - `switch.1` `rx=0 / tx=21`
  - PC 网卡收包计数在设备发 ping 时完全不动
  - 双向 ARP 都不通（设备 `ip neigh` 显示 `probes 6 FAILED`；PC 侧 `Unreachable`）
- [ ] 排查方向：DSA 的 CPU 口 tagging / bridge vlan 配置、交换机 VLAN 成员表、端口隔离
- [ ] 影响：DHCP、LuCI 网页刷机、下游 LAN 全部依赖这条链路
- [ ] 临时绕过（已试）：给 `switch.1` 加 `169.254.64.1/16` 与 PC 的 APIPA 同网段 → 仍不通，说明不是 IP 层问题

### 之后

- [ ] 修好以太网后，改成**网页刷机**迭代：LuCI → 系统 → 备份/刷写固件 → `sysupgrade.bin`（7.4MB，十几秒），串口只用于救砖
- [ ] `_docs/pt952g-usb5g-plan.md` 按本轮 PHY 结论更新（目前还是旧版）
- [ ] 维护手册 `_docs/pt952g-openwrt-install.md` 补 USB 章节
- [ ] 5G 上网棒联网收尾：`usb0` 拿到地址 → 配 `wan` 口 → LAN 做下游 NAT

---

## 六、操作手册（常用命令）

### 编译（WSL `Ubuntu-D`，必须 root）

```powershell
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/run8.sh   # 打补丁 + 后台编译
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/getk5.sh  # 取 uImage + md5/crc32
```

编译日志：`/srv/build8.log`；内核树：`/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67/`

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
| LuCI | `192.168.1.1`，`root` / `pt952g123` |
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

## 八、文件清单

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
- `_deploy/applypatch8.py` —— **当前版**：只 port2 + 清 0x508 + mdelay(1) + nibble 修正 + 回读校验 + HCRESET 自检

### 烧写/串口工具
- `_deploy/flash2.ps1` —— 登录/reboot/YMODEM 一体（`-ColdBoot` 抢冷启动提示符）
- `_deploy/bootnew.ps1` —— 启动并抓日志
- `_deploy/shcmd.ps1` + `cmds*.txt` —— 串口批量执行 shell 命令
- `_deploy/ubcmd.ps1` / `ubraw.ps1` / `peek.ps1` —— U-Boot 命令、原始字节、存活探测
- `_deploy/buildusb2.sh` / `run6.sh` / `run7.sh` / `run8.sh` —— 后台编译
- `_deploy/getk5.sh` —— 从 sysupgrade bin 提取 uImage

### 日志
- `_deploy/boot_usb6/7/8.txt` —— 各版启动日志
- `_deploy/ymodem5..9.log` —— 各次烧写记录
- `_deploy/dump_sys.txt` —— 原厂 `0x18000000~0x180007ff` 寄存器全文（金标准）

### 备份（**勿动**）
- `_backup/pt952g-stock-20261213/` —— 原厂 mtd0..mtd13、stock-boot-console.bin、README、md5 清单