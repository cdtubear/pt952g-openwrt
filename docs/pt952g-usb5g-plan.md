# PT952G：用 5G 上网、LAN 口做下游 —— 方案与执行情况

> **📌 当前状态（2026-12-17 11:10）**：最终方案 = OpenWrt + USB 5G（RNDIS），已打通。此前"网络设备不存在"真因是固件漏编 USB host controller（kmod-usb2/core/ohci），12-17 修复并刷入 `usbfix` 固件验证：usb0 生成、DHCP 192.168.9.2、网关通。5G 冷启动晚到需物理重插一次（软件无解）。下方为 12-14 的原始方案评估，保留作决策依据。当前权威进度见 `PROGRESS-变更文档同步记录.md`。

日期 2026-12-14（22:50 更新执行状态）。基于对原厂 rootfs（`_backup/.../mtd5.bin`，squashfs 4.0 / xz / 128K）与原厂内核（`mtd4.bin`，3.18.24 大端）的实地拆包结果。

## 执行状态一览

| 阶段 | 内容 | 状态 |
|---|---|---|
| 0 | 以太网口接 5G 设备当 WAN | ✅ **可用**（LAN 数据面已于第 12 版恢复） |
| 1 | 原厂固件当"寄存器取证平台" | ✅ **已完成**（第二轮取证还证明了 U 盘在原厂下能认成 `sda`，把"硬件坏"这条分支砍掉） |
| 2 | OpenWrt 侧回放上电序列 | ✅ **完成**：PHY 回放 + `CONFIG_SWAP_IO_SPACE` 解控制器字节序，`USB 2.0 started, EHCI 1.00`，两个 hub 各 `1 port detected` |
| 2.5 | USB 中断路由 | ✅ **已修（第 15 版）**：DTS 中断号 `GIC_SHARED 41` → **17**，此前 CPU 从未收到 USB 中断 |
| 3 | 5G 设备接上做成 WAN | 🟡 **第 15 版验证中**：镜像已含 `kmod-usb-net-rndis/-cdc-ncm/-cdc-ether` 等，待确认枚举与 netdev |

## 一句话结论

**「原厂固件 + USB 5G 网卡」这条路本身走不通**，但原厂固件有另一个关键价值：**它是这台机器上唯一能让 USB 硬件真正跑起来的系统**，可以拿它当"寄存器取证平台"，把缺的那段 USB 上电序列挖出来，最终让 OpenWrt 拿到 USB。USB 一通，5G 就是标准功能。

## 为什么原厂底座不能直接当 5G 路由器

拆开原厂 rootfs 后的事实（都是文件里读出来的，不是推测）：

| 检查项 | 结果 | 后果 |
|---|---|---|
| 内核 `usbnet` / `rndis_host` / `cdc_ether` / `cdc_ncm` / `asix` / `rtl8152` | **全部为 0**（内核里连字符串都没有） | USB 网卡、USB 5G CPE（RNDIS/NCM 拨号棒）**一个都认不了** |
| `cfg80211` / `mac80211` | **均为 0** | 没有任何通用无线栈，11ac/ax 网卡不可能 |
| 唯一的无线驱动 `rtl8192cd` | 存在（42 处字符串） | 只支持 8192C 家族、**2.4G 11n**，与"5G"无关 |
| `wpa_supplicant` / `wpa_cli` / `hostapd` / `pppd` | **都没有** | 连不上 WPA2 AP，也拨不了号 |
| `iptables` / `ip6tables` | 有 | NAT 可以做 |
| `ifconfig` / `route` / `lsmod` / `insmod` / `udhcpc` / `brctl` / `dnsmasq` | 都有 | 基本组网工具齐全 |
| USB 主机控制器 | 原厂**已工作**（`hub 1-0/2-0: 1 port detected`） | 硬件通路没问题，缺的是"接上去的设备驱动" |
| 串口控制台 | `/bin/login -p` on ttyS0 | 要密码才能进 shell |

要往原厂 3.18.24 里加 `usbnet`/`mac80211`，必须有厂商内核源码重编 `.ko` —— 我们没有 SDK。所以原厂底座上最多只能跑 2.4G 11n 老网卡，**达不到"5G 上网"的目标**。

---

## 阶段 0（⚠️ 暂不可用）以太网口接 5G

把 5G CPE / 随身 WiFi 的网线插 **lan4（面板"4-百兆"）**，它配好就是 WAN（`switch.2`，VLAN 2，DHCP 客户端），lan1~lan3 做下游。

**但现在做不了**：这台机器的以太网**数据面**不通（链路 Up 1Gbps，四个 LAN 口收包计数全 0，双向 ARP 都不通），任何依赖 LAN 口转发的方案都跑不起来。这是独立的阻塞项，见 `pt952g-usb-progress.md` 的"以太网数据面"。

## 阶段 1（✅ 已完成）原厂取证

**没有采用原计划的"重打包 rootfs + rc63 + 写回 r0"**（13.9 MB 传不进去），改用了更省事的办法：

- U-Boot `loady` 灌一个静态链接的 MIPS 大端 `regdump` 程序
- `bootargs ... init=/bin/sh` 直接启动**原厂内核**，`/sbin/init` 被绕过，拿到免密 root shell（原厂 rootfs 只读、`/tmp` 不存在，但 `/dev` 是 devtmpfs 可写，结果写 `/dev/rd1`）
- 一次拿到 `0x18000000~0x180007ff` 全量寄存器（存放在 `_deploy/dump_sys.txt`）

**取证结果**：

- 原厂 `0x18000600`（IP_EN / `BSP_IP_SEL`）= **`0x44003887`**
- `0x18000500` = `0x6000e100`、`0x18000504` = `0x41004000`、`0x18000508` = `0x00000000`
- 控制器窗口 OHCI `0x18020200` / EHCI `0x18021200`（各 `0x200`），共享 `GIC_SHARED 41`
- 原厂日志里 `usb-storage / SZXF MMC Storage` 枚举成功 → **硬件与 PHY 物理上都好**

**更关键的收获**：找到了厂商 GPL 源码
`github.com/jameywine/GPL-for-GP3000` → `linux-5.10.x/arch/mips/rtl9607c/usb.c` + `bspchip.h`，
里面有完整的 UTMI PHY 上电协议、**36 条 `u2phy_data` 参数表**、`USB3_CAP_MASK` 处理与初始化顺序。取证阶段的目标达成。

## 阶段 2（🟡 进行中）OpenWrt 侧回放上电序列

已完成的部分：

1. DTS 里 `usb_ohci@18020200` / `usb_ehci@18021200` 已启用
2. 回放代码放在 `drivers/clk/realtek/clk-rtl83xx.c` 末尾（脚本 `_deploy/applypatch8.py`）：
   - `IP_SEL = 0x44003887`，`NEW_BSP_IP_SEL = 0x23000030`（`[31:29]=1` 把 USB2 口路由给 EHCI）
   - PHY 回放在 postcore **+2.5 秒**的 delayed work 执行（postcore / probe 阶段访问会挂总线）
   - `ehci/ohci_platform_probe` 先调 `rtl960x_usb_phy_wait()` 等 PHY 就绪，再复位
   - 只回放 port2（`0x18140300`）；port1 的 `0x18140200` 一读就锁死总线
3. 实测：控制器被认到、`new USB bus registered`、36 条参数跑完、寄存器 dump 正常

**未通过**：

```
ehci-platform 18021200.usb: can't setup: -145        ← HCRESET 等不到完成
ohci-platform 18020200.usb: init err (c8300000 0000)
```

正在验证的两处修正（2026-12-14 晚）：

- **PHY 子地址 nibble**：厂商 `__ehci_phy_write` 用 `reg&0xf` / `reg>>4`（`0xF4` → 发 `4`、`F`），**不减 0x20**；只有读路径才减。之前 36 条参数全写到错误子地址
- **`0x18000508` bit27/28**：厂商 `bsp_usb_init_9607c()` 在 EHCI2 初始化前 `&= ~USB3_CAP_MASK`；我们读出 `0x18000000`，原厂是 `0`

若仍失败，下一批假设：`0x18000504 = 0x41004000`（疑为 USB2 PHY PLL）、`CONFIGFLAG`、`IP_SEL` bit31。

通过标准：`dmesg` 里 EHCI/OHCI 正常 probe，`lsusb` 出现 root hub，插 U 盘能出 `/dev/sda`。

## 阶段 3（⏸ 未开始）5G 设备接上，做成 WAN

USB 一通，剩下全是 OpenWrt 标准活：

- **USB 5G 上网棒（RNDIS / NCM / ECM）**：装 `kmod-usb-net`、`kmod-usb-net-rndis`、`kmod-usb-net-cdc-ether`、`kmod-usb-net-cdc-ncm`，出来 `usb0`，配成 WAN（DHCP 或 PPP），防火墙 zone `wan`，下游 lan1~lan3
- **USB 5G WiFi 网卡（station 模式）**：按芯片装驱动，`wpa_supplicant` 连 AP，接口进 `wan` zone
- 可选 `watchcat` / `mwan3`：掉线自动重连

最终形态：**5G（USB）→ OpenWrt NAT → lan1~lan3 下游**，千兆口留给下游，LuCI 可管。

## 耗时与风险一览（事后回看）

| 阶段 | 内容 | 计划耗时 | 实际 |
|---|---|---|---|
| 0 | 以太网接 5G 当 WAN | 15 分钟 | 被数据面问题阻塞 |
| 1 | 原厂取证 dump 寄存器 | ~2 小时 | ✅ 完成，且额外拿到厂商源码 |
| 2 | OpenWrt 回放上电序列 | 半天 | 🟡 一天多，仍在攻 HCRESET |
| 3 | 5G 接口 + WAN zone | 半天 | 未开始 |

## 前提确认（已确认）

用户已明确：5G 设备是 **USB 上网棒**；并接受"OpenWrt 无法实现可以放弃"、按"原厂取证 → 回放"路线推进。