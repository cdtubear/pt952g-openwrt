# PT952G 刷 OpenWrt 可行性评估（2026-12-13 快照 + 事后勘误）

> **本文是 2026-12-13 的评估快照，用于回溯当时的判断依据。** 下方正文保留原样，末尾附「事后勘误」，标出哪些判断已被实测推翻或已超额完成。
> 当前真实状态请看仓库根 `README.md` 与 [`pt952g-usb-progress.md`](pt952g-usb-progress.md)。
> **2026-12-17 13:00 补充**：USB host 驱动已彻底打通（5G usb0+DHCP 实测）、PCIe/WiFi 打通、LAN 打通、ext4 overlay 持久化已解决（v5.1，配置跨 reboot 保留）；设备正常运行。GPON/OMCI/VoIP 按用户确认不做。权威进度见 `PROGRESS-变更文档同步记录.md`。

最初结论：**能刷，而且比预期乐观得多**——OpenWrt 主线 `realtek/rtl960x` 子目标已在包里（内核 6.18），驱动齐、启动链对得上。

- 2–6 小时内可以从 RAM 跑起 OpenWrt（initramfs，不写 flash）
- 1–2 周业余时间可以写进 flash、断电重启可用
- 拿不到：GPON 光口当 WAN、VoIP、运营商 OMCI 管理（厂商 SDK 私有栈）

## 一、SoC 判断（当时的结论）

上一轮曾判断成 RTL9607C，看到主线代码后修正为 **RTL9603C**：U-Boot 自报 `Board:RTL9603C`，`/proc/cpuinfo` 是 interAptiv 2 VPE、CPU0 950MHz / CPU1 500MHz。

| 判据 | PT952G 实测 | RTL9607C | RTL9603C |
|---|---|---|---|
| U-Boot 自报 | `Board:RTL9603C` | — | — |
| 主频 | CPU0 950MHz / CPU1 500MHz | 双核 1.15GHz | 单核 950MHz + 500MHz |
| cpuinfo | interAptiv V2.0，`VPE topology {2,2}` | VPE {2,2} | 2 线程 |
| 公开规格 | — | 双核/1.15G/USB+POTS | 单核 950+500MHz |

## 二、社区进度（当时查到的）

- `target/linux/realtek` 的 `SUBTARGETS` 里**已有 `rtl960x`**，`KERNEL_PATCHVER := 6.18`，已合入主线
- 已支持 4 款机型（`alphion_asee-1447`、`bt-pon_bt-g711ax`、`buffalo_wsr-1500ax2s`、`eltex_rg-5520`）
- `config-6.18` 已开 `NET_RTL960X_GMAC`、`NET_DSA_RTL960X`、`SPI_REALTEK_SNAND`、`MTD_NAND_ECC_REALTEK`、`REALTEK_OTTO_TIMER/WDT`、PCIe、I2C、GPIO、thermal
- `300-02-enhance-realtek-board-setup.patch` 的 SoC 匹配表里有通用项 `realtek,rtl960x-soc`——只要 DTS 用这个 compatible，不改内核就能被识别
- 当时状态：只支持 initramfs 启动，刷写未验证

寄存器布局对照（主线 dtsi vs 本机）：串口 `0x18002000` 115200 ✔；SPI-NAND `spi@1a400` ✔；以太网 `gmac0/1/2` @ `0x12000/0x14000/0x16000` ⚠；交换机 `0x1b000000` ⚠；PCIe `0x18b20000`/`0x18b00000` ⚠（当时以为板载 MT7603E）。

## 三、能力判定（当时的表）

| 能力 | 判定 | 说明 |
|---|---|---|
| 从 RAM 启动、串口控制台 | ✅ 大概率直接通 | 通用 compatible + 自写 DTS |
| 4 口千兆交换（DSA） | 🟡 中等把握 | 9603C 与 9607C 的 switch 是否同源待实测 |
| 2.4G WiFi（MT7603E） | 🟡 中等把握 | 需 PCIe 先枚举 |
| 旁路由 / sing-box / WG / AdGuardHome | ✅ | 前提网络起来，256MB 够 |
| USB 3.0 | 🟡 | 9607C 的 USB 支持主线还在 PR #25705 |
| 轻 NAS（USB 硬盘 + Samba） | 🟡 | 依赖 USB |
| 断电重启可用（写 flash） | ✅ 可做 | 只写 B bank |
| GPON 光口做 WAN | ❌ | 需厂商 PON MAC + OMCI 栈 |
| VoIP / 运营商远程管理 | ❌ | 同上 |

天花板：NAT 大约 300–600Mbps（单核 950MHz，无卸载）。

## 四、分阶段路线（当时的计划）

| 阶段 | 内容 | 耗时 | 失败后果 |
|---|---|---|---|
| 0 | 编译环境 | 0.5–1h | 无 |
| 1 | 写 DTS + 编 initramfs-kernel.bin | 2–4h | 无 |
| 2 | RAM 试启动（tftpboot + bootm） | 0.5–2h | 无（不写 flash） |
| 3 | NAND、分区表、ECC、按键与灯 | 2–6h | 无 |
| 4 | GMAC + DSA 交换机（最大不确定项） | 0.5–3 天 | 无 |
| 5 | PCIe + MT7603E 出 WiFi | 2–8h | 无 |
| 6 | 固化：写 B bank | 4–8h | 可回滚 |
| 7 | 长期跑：装包、调旁路由 | 按需 | — |

## 五、刷写与救砖（当时的底牌）

- 全量备份已完成并逐分区 md5 校验：`_backup/pt952g-stock-20261213/`，含 boot 区 768K
- 三个入口：`upimgtar`（喂 img.tar）、`upk1`/`upr1`（tftp + `spi_nand write.raw`）、`yu`（串口 ymodem 写 boot 区，真砖才用）
- 双 bank + `sw_commit / sw_active / sw_tryactive` 控制从 A 还是 B 启动
- 真砖场景只有写坏 `0x0–0xC0000` boot 区，已有完整备份 + CRC 校验

## 六、风险清单（当时）

| 风险 | 概率 | 缓解 |
|---|---|---|
| GMAC 与 9607C 不同源，网口起不来 | 中 | 早验 + 退化为单口 |
| switch 寄存器不同，DSA 绑不上 | 中 | 先用 gmac 直连单口 |
| CPU 时钟/PLL 差异导致计时错乱 | 低-中 | 通用 compatible 先试 |
| NAND ECC 参数不匹配 | 低 | 逐组试 |
| 大端 PCIe/WiFi 异常 | 中 | 先用有线 |
| 刷写把双 bank 写坏 | 低 | 只写 B bank + 备份在手 |

止损线：阶段 4 后网口仍完全不通就重新评估。

---

# 事后勘误（2026-12-14 21:00）

| 当时的判断 | 实际情况 |
|---|---|
| SoC 是 RTL9603C，不是 RTL9607C | **反向更正**：芯片是 **RTL9607C**（subtype 08，rev A），`RTL9603C` 只是这颗芯片在 U-Boot/同族里的型号名。950/500 这个组合并不能区分两者 |
| 板载 2.4G WiFi = MediaTek MT7603E（PCIe） | **完全错误**：板上**没有 radio**，`/sys/bus/{pci,sdio}/devices` 全空，原厂自己也是 `wlan0: No such device`。WiFi 做不了（也与用户目标无关，已明确告知） |
| USB 3.0 支持不确定、可能不可用 | **部分错误**：USB 是片内 **EHCI + OHCI（USB2）**，没有 XHCI 路径可走；硬件存在且原厂可用，缺的是私有上电序列。**目前已推进到"控制器被内核认到"，但 HCRESET 未通过** |
| 只支持 initramfs 启动，刷写未验证 | **已超额完成**：内核 + rootfs 已写入 NAND 银行 B，ext4 overlay 持久化，LuCI 可用，复位键已驱动 |
| DSA 交换是最大不确定项 | **半个坑**：4 个 LAN 口配置与命名已打通、链路能 Up 1Gbps；但**数据面仍不通**（收包计数全 0、ARP 双向失败），是当前第二大阻塞项 |
| LED 可后续处理 | **已确认做不了**：挂在交换机 LED 引擎上，闭源 SDK 才有 |
| 刷写入口：`upimgtar` / `upk1` / `yu` | **实测**：U-Boot 有 `tftpboot` 但**交换机未初始化 → LAN 无链路，TFTP 不可用**；实际可靠通道是串口 `loady` YMODEM |
| 阶段 4 是止损点 | 实际的止损/瓶颈变成了 **USB PHY 上电序列** 与 **以太网数据面** |

仍然成立的判断：GPON 光口做不了、VoIP/OMCI 做不了、只写 B bank 可回滚、备份在手可救砖、NAT 天花板受单核限制。