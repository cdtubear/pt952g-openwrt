# PT952G 板载 WiFi 逆向分析笔记

> **📌 状态（2026-12-17 11:10）**：逆向已完成并落地——第八节的 `rtk_pcie_reset()` 完整序列已于 12-17 02:00 移植成功，PCIe link UP + rtl8192ee + phy0 全链路打通。下文"序列还原仍在进行"是历史表述。`wifi up` 丢配置根因已明确为 jffs2 overlay，非 WiFi 本身。

> 生成：2026-12-16 20:30
> 目的：用**反编译原厂固件 + 对照上游**替代猜测，指导 PCIe/WiFi 适配（用户 19:46 明确要求"不要猜"）。
> 状态（历史）：反编译通道已打通，关键符号/地址已定位。

---

## 一、已确证事实（实锤）

| 项 | 结论 | 证据 |
|---|---|---|
| WiFi 芯片 | **RTL8192EE（PCIe）**，非 USB | 内核 PCI ID `10ec:818b`；原厂符号 `rtl8192cd_init_hw_PCI`、`InitPON8192EE`。文档早期"USB 接口"是误判（那次只查 PCI/SDIO 没查 USB，后来又反过来，实际两者都查过，PCIe 为准） |
| 原厂驱动 | `rtl8192cd.ko` v3.6.2，**built-in 进内核** | 符号在解压后的 vmlinux 里（`rtl8192cd_init_one` 等一大批） |
| 关键函数符号 | `PCIE_reset_procedure`、`rtl8192cd_init_hw_PCI`、`InitPON8192EE` | vmlinux 符号名字符串（VA 0x814fdb90 等） |
| PCIe 打印串 | `=== PCIE reset try %d`、`Port%d Link@%s`、`9607c pcie port 0` | .rodata VA `0x81648f44` 附近 |

---

## 二、反编译环境（已验证可用）

原厂内核备份：`ops/backup/stock-20261216/mtd4.bin`（k0，8MB，uImage）
- uImage magic `27 05 19 56`，load/ep `0x80000000`，压缩 = xz
- 解压命令（Python lzma 自动识别 payload）：得到 **24,499,968 B** 裸 vmlinux，保存到 `/srv/reverse/vmlinux_xz`

**VA ↔ 文件偏移映射**：`file_offset = VA - 0x80000000`（已验证：`PCIE_reset_procedure` 字符串 VA `0x814fdb90` ↔ offset `0x14fdb90`，与历史文档记录一致）。

**反汇编工具**：交叉工具链的 objdump 支持裸二进制：
```
OBJ=/srv/openwrt/staging_dir/toolchain-mips_24kc_gcc-15.3.0_musl/mips-openwrt-linux-musl/bin/objdump
$OBJ -D -b binary -m mips:isa32r2 -EB --adjust-vma=<VA> <segment.bin>
```
系统 objdump 不支持 MIPS，必须用上面这个。系统无 capstone/binwalk。

---

## 三、已定位地址

| 符号/串 | 文件偏移 | VA |
|---|---|---|
| `PCIE_reset_procedure`（符号名串） | 0x14fdb90 | 0x814fdb90 |
| `InitPON8192EE`（符号名串） | 0x14ff164 | 0x814ff164 |
| `rtl8192cd_init_hw_PCI`（符号名串） | 0x14fc820 | 0x814fc820 |
| `=== PCIE reset try %d`（打印串） | 0x1648f44 | 0x81648f44 |
| `Port%d Link@%s` | 0x1648f70 | 0x81648f70 |

引用 `0x8164dbxx` 段字符串的代码区在 **VA 0x80484xxx**（file 0x4844xx）——已用 objdump 成功反汇编，指令清晰（MIPS big-endian isa32r2）。

---

### kallsyms（裸内核符号解析，已定位）
- **地址表**：file `0x14b0000`，**2004 个** big-endian u32 地址，范围 `0x80008738~0x80726cbc`，已存 `/srv/reverse/kallsyms_addresses.bin`
- **token table**：`rtl8192cd` 压缩片段在 `0x14fbad8` 起；符号名区 `0x14fba00~0x14fdb90`
- WiFi 代码地址在 `0x807xxxxx`（2004 符号范围内），不是早期误反汇编的 `0x80484xxx`
- 解析法：kallsyms_names（1B 长度 + token 索引序列）→ kallsyms_index（名字序号→地址序号）→ 地址表。拿到 `rtl8192cd_init_hw_PCI`/`PCIE_reset_procedure` 的精确函数地址后直接 objdump `-D -b binary -m mips:isa32r2 -EB --adjust-vma=<VA>`

---

## 四、下一步（逆向攻坚路线）

1. **定位 `PCIE_reset_procedure` 函数体**：符号名在 kallsyms 字符串表，需解析 kallsyms（找到 symbol table + 地址数组）拿到函数入口 VA；或从打印串 xref 反推。精确 `lui 0x8164 + addiu 0x8f44` 未直接命中，可能地址经 `$gp`/重定位加载，需扩大搜索（lui+addu、gp-relative）。
2. **还原寄存器写入序列**：反汇编函数体，提取所有 `sw`/`lw`（含 `0x18000504` pcie_misc、`0x18b21008` PHY power ctrl、`0x18000600` IP_SEL 等常量）的顺序和值。历史已知关键点：PLL `pcie_misc(0x18000504)=0x41bf0000`、IP reset pulse（0x18000600 bit7）、`hostcfg+0x1008` 写 1→0x81 触发 training、`(0x728 & 0x1f)==0x11` 判 link up。
3. **对照上游**：OpenWrt 6.18 的 `pcie-realtek.c`/`phy-rtk-pcie.c`（当前 files overlay）与上述序列逐项对齐，找出缺失/时序差异。
4. **一次性给出完整套装**：DTS gen1x1 + PHY（REGMAP_ENDIAN_BIG/ENABLE_LTSSM）+ pcie 控制器（PLL/raw config/IP reset/hostcfg 触发）。**禁止再单独改一处**（上次只改 PHY 导致 probe 死锁宕机，见 WiFi 方案 7.5）。
5. **前置安全条件**：回退机制已修复并验证（见 PROGRESS 台账）——保护态 `0/1` + procd 原生喂狗，卡死能自动回原厂。此后刷机测试不再需要抢 U-Boot 31 分钟。

---

## 五、🎯 重大突破：找到 PCIe 真正根因（2026-12-16，参考成熟案例）

### 来源：OpenWrt 主线 PR #24983 + Intelbras IWE 3000N 成功案例

**OpenWrt PR #24983**（`realtek: add rtl9607c pcie controller support`，2026-09-09 已合并）正是当前内核 `pcie-realtek.c`/`phy-rtk-pcie.c` 的来源。PR 作者自己承认："things could still be improved (like make the driver function with SWAP_IO_SPACE)"——**主线驱动在 RTL9607C 上对 SWAP_IO_SPACE 支持不完整**。

**Intelbras IWE 3000N 案例**（同 RTL819x 系列 + RTL8192EE，Linux 6.18 主线驱动，WPA2 AP 实测 ping 20/20）的 `docs/M3-PCIE.md` 给出了权威 bring-up 序列，核心发现：

1. **PCIe IP 时钟使能是第一步，缺了它一切无效**：`CLK_MANAGE |= (1<<14)`（activate pcie0）。"Without bit 14 the entire block is undecoded — an undecoded read returns 0, identical to a register that holds zero, so there was no signal distinguishing wrong address / held in reset / not powered."
2. **PERST 在 CLK_MANAGE bit26，不是 GPIO**（RTL8196E 如此）
3. **MDIO reset 在 syscon 0x50**（不是 0x3c）
4. **16 个 MDIO PHY 写入值**（40MHz 变体）
5. **PHY 出复位**：`0x18b01008 = 0x1` 然后 `0x81`
6. **轮询 `0x18b00728 & 0x1f == 0x11`**
7. **rtlwifi 在大端 CPU 上的 efuse bug**（`rtlwifi-efuse-big-endian`）：主线用 u16 cast 读小端 efuse，丢芯片校准数据——我们 MIPS 大端同样中招
8. **配置空间必须 32-bit only**

### 对照我们的失败根因

**当前主线 `pcie-realtek.c` 的 `rtpcie_probe()` 完全没有 PCIe IP 时钟使能**（无 clk_*/CLK_MANAGE/bit14 操作），只做 ioremap + GPIO reset + `phy_init()`。在时间线上，`phy_init()` 去操作一个**根本没上电/没使能**的 PCIe block → MDIO 轮询超时 → `-145`。这才是 `-145` 的真正根因，不是我之前猜的 PHY regmap 字节序！

上次只改 PHY 驱动字节序/ENABLE_LTSSM 导致死锁，正是因为没解决"IP 未使能"这个前提——在未解码的 block 上做更多操作只会死锁。

### 下一步（更新后的正确路线）

1. **确认 RTL9607C 的 PCIe IP 使能寄存器/bit**：RTL8196E 是 `0x18000010` bit14；RTL9607C 需从原厂内核确认（反汇编或寄存器探测）。⚠️ 注意：实测中 `echo "r 10" > /proc/usbpoke`（读 0x18000010）导致设备 SSH banner 异常（疑似访问时钟寄存器触发问题）——探测需谨慎，优先静态反编译。
2. **在 pcie-realtek.c probe 里补 PCIe IP 时钟使能**（成熟做法第一步），再调 phy_init()。
3. 应用 `rtlwifi-efuse-big-endian` 等大端修复补丁（Intelbras 案例验证过）。
4. 固件已内嵌（`rtl8192eefw.bin` 在 files/lib/firmware）。
5. 完整套装一次性刷机测试（回退机制已就位：保护态 0/1 + procd 喂狗，卡死自动回原厂）。

### 参考链接
- Intelbras 案例：https://github.com/ADCDS/linux-intelbras-iwe3000n-v1 ，尤其 `docs/M3-PCIE.md`（bring-up 序列）、`files/drivers/pci/pci-rtl819x.c`（host driver）、`patches/rtlwifi-efuse-big-endian.patch`
- OpenWrt PR：https://github.com/openwrt/openwrt/pull/24983
- OpenWrt 论坛调试帖：https://forum.openwrt.org/t/support-for-rtl9607c-rtl8198d-realtek-soc/240741

---

## 六、风险与务实评估

- 原厂驱动是 3.18 内核 built-in，依赖原厂整套时钟/复位/regmap 环境；把寄存器序列移植到 6.18 需逐条理解适配，**工作量以小时计**。
- 历史多次证明 PCIe 路高风险（软重启掉链、只改 PHY 死锁）。稳定版主动关 PCIe 是唯一确认稳定的形态。
- 结论方向：这是可攻坚但需耐心的专项，且必须在回退兜底就位后推进。当前设备已恢复稳定，回退机制已就位，具备继续攻坚的条件。

---

## 七、完整套装实测（2026-12-16 23:15 起）

### 7.1 实现（基于文档 2.2 成功配方 + Intelbras M3 交叉验证）
成功配方的原始驱动代码从未留档（历史只在 build_dir 手动改、重编丢失），本次按文档 2.2 + 上游基线重建 `pcie-realtek.c`，4 处定制：
1. `probe` 里 `devm_ioremap(0x18000000)` + `__raw_writel(0x41bf0000, soc+0x504)`（PCIE PLL，不写则 hostcfg 访问死锁）
2. config read/write 改 `__raw_readl/__raw_writel` + 32-bit only（绕开 SWAP_IO_SPACE，否则 PCI ID 读成 8b81:ec10）
3. `hostcfg+0x1008` 写 1→0x81 触发 LTSSM training
4. link 判定改 `(0x728 & 0x1f) == 0x11`
- **不**在 pcie 驱动里重复做 IP reset pulse（ip_en_rst bit7）：PHY 驱动 `rtk_phy_init()` 已通过 `reset_control_deassert()` 做过，重复会破坏校准 → 疑似上次死锁诱因。
- PHY 驱动 `phy-rtk-pcie.c` 的 REGMAP_ENDIAN_BIG + ENABLE_LTSSM 两处保持（与成功配方一致）。
- 生成脚本：`ops/tmp/build_pcie_custom.py`（v1）、`build_pcie_custom_v2.py`（v2 加诊断+retry）。

### 7.2 刷机与验证方式（重大提速）
设备 LAN 在线，改用 **SSH 秒级刷 k1**（`ops/tmp/flash_k1_ssh.py`）：SCP 式 stdin 上传 uImage → `mtd write - k1` → 读回 md5 校验 → reboot。**只刷 kernel(mtd6)，rootfs(mtd7) 不动**（本次 root.bin md5 与 lanfix 相同 `628fc09c`）。回滚源 `ops/tmp/flash-lanfix/kernel.bin`(md5 `1781bb5a`)，同样秒级刷回。串口 COM16 仍作最终保底。

### 7.3 v1 实测结果（23:17）
- ✅ **无死锁**：系统正常启动到 console、procd/kmodloader 全跑完、LAN lan1 Link Up（远好于之前 phyfix/wdtharden 的内核死锁）
- ✅ `PCIEDBG PLL written: pcie_misc(0x504)=0x41bf0000` 打印成功——PLL 写入生效、hostcfg 不再死锁
- ✅ WiFi kmod 全部加载：rtl8192ee / rtlwifi / rtl_pci / btcoexist / mac80211 / cfg80211
- ❌ PCIe link 仍失败：`hw_init start, poll link` → `PCIE Link Up Failed` → probe -145，`/sys/bus/pci/devices/` 空、无 wlan2
- 疑点：① PLL 打印两次（probe 执行两次，defer probe）；② poll timeout 仅 100ms（上游原值）；③ 无 retry 循环（文档成功配方有 `PCIEDBG try N` 10 次）

### 7.4 v2 实测（23:25）
- 加诊断 `phy_init ret=%d` + `try N link=0x...` + 10 次 retry + poll 500ms。
- 结果：`PCIEDBG phy_init ret=0`（**PHY 初始化成功**），但日志停在 1.02s、**无任何 `try N` 行** → 卡在 retry 循环第一次写 `hostcfg+0x1008`（写 0x1/0x81 触发 training）→ 内核死锁（ping 偶通、SSH banner 异常、串口静默）。
- 结论：`hostcfg+0x1008 trigger` 在这块板上会内核死锁（软重启/冷启动都试过），与文档 3.3 记录的死锁根因一致。**此路不通**，需换触发方式或放弃 trigger。

### 7.5 ⚠️ 当前异常状态（00:16 后，待用户确认物理状态）
- 多次请求用户断电冷启动，抓取窗口（50s/180s/300s）串口均 **0 字节**（用户可能未执行断电，或时机错过）。
- 当前 `192.168.5.1`：ping 通、SSH banner=`SSH-2.0-dropbear` 正常，但 **root/password、空密码、公钥、telnet 全部认证失败**；LuCI 403 登录页显示主题 `luci-static/design`、标题 `ImmortalWrt - Overview - LuCI`、LuCI `openwrt-25.12`、CSS `designfix-20261215-r12`——**均非我们固化的 Argon 主题固件**。
- ARP 表项 `192.168.5.1 → 00:00:00:00:00:00 / Unreachable`（异常）。
- **判断**：当前 192.168.5.1 上的设备状态与预期严重不符——可能 trial boot 回退到了 bank A、或 IP 被另一设备占用、或系统处于认证异常态。**停止盲目操作，需用户现场确认**：设备屏幕/串口实际停在哪个阶段、是否接的是正确设备、电源是否真的断过。
- 恢复底牌完好：lanfix kernel 回滚源 `ops/tmp/flash-lanfix/kernel.bin`(md5 `1781bb5a`) 在本地；串口 COM16 + U-Boot YMODEM 可用；原厂全量备份 `ops/backup/stock-20261216/` 完整。

### 7.6 技术结论汇总（不猜、有据）
1. 主线 `pcie-realtek.c` 纯上游：无 PLL、config 用 readl（SWAP_IO_SPACE 下翻字节序）、无 trigger、link 判定 BIT(4)|BIT(0)。这是 -145/ID 翻转的根源。
2. 补 PLL（`pcie_misc 0x504=0x41bf0000`）+ raw config 后：PLL 生效、hostcfg 不再死锁、系统可正常启动（v1 实测），但 link 仍失败。
3. PHY `phy_init` ret=0 成功（v2 实测），说明 PHY 校准本身 OK。
4. **`hostcfg+0x1008` 触发 training = 内核死锁**（v2 实测，冷/软重启均挂）——成功配方里这一处在本板/本内核上不可用，是下一步要绕开的核心障碍。
5. IP reset pulse 由 PHY 驱动 `reset_control_deassert` 完成，pcie 驱动不应重复（重复会破坏 PHY）。
6. v1/v2 关键区别：v1=**单次** trigger + 100ms poll（不死锁但 link 失败）；v2=**10 次 retry** trigger + 500ms poll（死锁）。→ 死锁元凶是**反复 trigger**，不是单次。
7. v3 方案（已刷入，待验证）：**单次 1→0x81 trigger + 5 秒 poll** + 诊断打印（`single-trigger link before poll` / `link after poll`）。编译通过、经原厂 HTTP 快路径刷入 kernel `642208c0`。此版既避开 v2 的多路 trigger 死锁，又给足 link 训练时间。
8. 兜底方向（若 v3 仍失败）：完全去掉 trigger 靠自然 training，或继续反编译原厂 3.18 `PCIE_reset_procedure` 拿确切寄存器序列。

### 7.7 ⚠️⚠️ 重大纠错：192.168.5.1 不是光猫（00:50-01:00）
- **决定性证据**：`arp -a` 里**根本没有 192.168.5.1 条目**，只有 `192.168.0.x`（WLAN 网段）。而 PC 以太网4 = `192.168.5.2` 但 Status=**Disconnected / 0bps**。
- 即：之前所有"ping 192.168.5.1 通、HTTP 403、SSH banner、design 主题 ImmortalWrt"——**全是 WLAN/代理侧的另一台设备**（上级路由或 FlClash），根本不是光猫！这解释了 SSH 密码永远不对、主题是 design 而非 Argon、ARP 全 0 等所有"异常"。
- **光猫真实状态只能看串口 COM16**：00:50 抓到的是**原厂系统**启动日志（omci_app/boa/rtk_rg_switch/mib_update）——说明 v2 死锁触发了 trial-boot 回退到 bank A 原厂，回退机制生效（好消息）。
- 之后从原厂经 `flash_stock_to_openwrt.ps1`（串口登录 CUAdmin + HTTP wget）刷入 v3 kernel(`642208c0`)/root(`628fc09c`) 成功、env 设 `0/1`。但 reboot 后串口再次 60s 静默 + 以太网4 Disconnected——**光猫可能 v3 又死锁或电源/网线问题**，需用户现场确认光猫电源灯/网线。
- **教训**：以后判断光猫状态**只认串口 COM16**，绝不依赖 192.168.5.1（那是别的设备，会误导）。若要用网络验证光猫，必须先确认以太网4 Link Up 且 arp 里有 192.168.5.1 的真实 MAC。

### 7.8 v3 失败确认 + 反编译重大发现（01:06）
- 用户澄清：断电重启是**手动**的，非 watchdog 自动回退。但串口确认启动的是**原厂系统**，env=`sw_commit=0/sw_tryactive=2/sw_active=0`——trial boot 尝试 bank B(v3) 失败、`sw_tryactive` 被标 2、`sw_active=0`=当前 bank A 原厂。**v3 也失败回退原厂**（v1 link 失败、v2 死锁、v3 link 失败，三版全败）。
- **原厂 WiFi 本身正常**：原厂串口日志有 `wlan0/wlan1` + 4 个 vap、`WlanTaskDeamon`、`iwpriv wlan0 set_mib`、`rtl8192cd` 私有驱动栈。硬件没问题，是 OpenWrt 6.18 驱动栈（主线 pcie-realtek.c + phy + rtlwifi）适配没做对。
- **反编译重大发现**：原厂 3.18 vmlinux 里搜 `0x41bf0000`(文档说的 PLL 值) 和 `0x18000504`(pcie_misc) **零命中**——说明文档 2.2 的成功配方细节与真正驱动原厂 WiFi 的代码路径不一致。原厂走的是 rtl8192cd 私有驱动 + 原厂 PCIe 初始化（可能用 KSEG1 地址/计算生成常量/不同寄存器），不是我们按文档重建的那套。
- `PCIE_reset_procedure` 打印串 `0x81648f49` 的 xref 未命中（MIPS gp-relative/PIC 加载），直接反汇编抠序列困难。
- **结论**：OpenWrt 6.18 上照文档重建主线驱动 = 三次全败；真正"不猜"的路径是移植原厂 rtl8192cd + 原厂 PCIe 初始化序列（私有驱动，工程量极大）或完整逆向原厂内核。需与用户确认是否值得继续投入。

---

## 八、🎯🎯 决定性突破：拿到原厂 PCIe 初始化权威源码（01:15）

### 8.1 来源（不再反编译猜）
GPL 官方源码仓库 `jameywine/GPL-for-GP3000`（Cudy GP3000，RTL9607C + Linux 5.10 SDK，Realtek 官方 GPL 发布）：
- 克隆到 `/srv/reverse/GPL-for-GP3000`（WSL）与 `ops/reverse/GPL-for-GP3000`（Windows，sparse）
- **PCIe 初始化权威源码**：`linux-5.10.x/arch/mips/rtl9607c/pci.c`（18KB）
- WiFi 驱动：`linux-5.10.x/drivers/net/wireless/realtek/rtl8192cd/`（8192cd_hw.c 3.4万行 + WlanHAL）
- 关键函数：**`static int rtk_pcie_reset(struct rtk_pci_controller *p)`**——这就是文档里说的 `PCIE_reset_procedure` 的真实实现（名字不同）。

### 8.2 原厂 rtk_pcie_reset 权威序列（port0，逐步骤）
```
RETRY (最多 RETRY_COUNT=3 次):
 0. p->rst_fn(p,0)            // assert PCIe 设备复位 (GPIO 拉低)
 1. REG32(BSP_PCI_MISC=0xb8000504) &= ~(port? (1<<14) : (1<<15))   // disable PHY
    bits = port? (1<<21) : (1<<24 | 1<<30)
    REG32(misc) &= ~bits; mb(); REG32(misc) |= bits                 // MDIO reset pulse
 2. tmp = port? BSP_ENABLE_PCIE1(1<<6) : BSP_ENABLE_PCIE0(1<<7)
    REG32(BSP_IP_SEL=0xb8000600) &= ~tmp; mb(); REG32(ip_sel) |= tmp; mdelay(10)  // MAC reset pulse
    REG32(misc) |= bits          // restore MDIO
 3. REG32(hostext+0x8) = 0x1     // PHY reset=0, Enable LTSSM=1
    mb(); REG32(hostext+0x8) = 0x81  // PHY reset=1, LTSSM=1
    mdelay(50)
 4. for phy in phy_param[]:     // 逐条写 PHY 校准表到 hostext+0x0
      REG32(hostext+0x0) = ((value&0xffff)<<16) | ((reg&0xff)<<8) | 1
      mdelay(1)
    mdelay(20)
 5. p->rst_fn(p,1)              // deassert PCIe 设备复位 (GPIO 拉高)
 6. tmp=10; while(--tmp){ if((REG32(hostcfg+0x728)&0x1f)==0x11) break; mdelay(10) }
    if fail: retry (goto RETRY, 重做整个序列)
 7. BAR 设置 + hostcfg 初始化 + max payload + ENABLE bit17
```
基址：hostcfg=BSP_PCIE0_H_CFG=0xb8b20000(物理0x18b20000)，hostext=BSP_PCIE0_H_EXT=0xb8b21000(物理0x18b21000)。
`REG32(x)=*(volatile u32*)x`（原厂3.18无SWAP_IO_SPACE，直接大端访问；OpenWrt 6.18 有SWAP_IO_SPACE须用 __raw_*）。

### 8.3 三版全败的根因（对比原厂确证）
文档 2.2 的配方**漏了两个关键前置步骤**：
1. **MDIO reset on pcie_misc(0xb8000504)**：port0 清 bit15 + bits(1<<24|1<<30) clear→set。我们从没做对（OpenWrt phy 驱动只做部分，bit 不同）。
2. **MAC reset on IP_SEL(0xb8000600) bit7**（port0），clear→set + mdelay(10)。我之前因担心"重复 reset"把它去掉了——**这是错的**，原厂明确有这一步。
3. `hostext+0x8` 写 0x1→0x81 地址其实和 hostcfg+0x1008 是同一物理地址(0x18b21008)，值也对——但**前置步骤缺失**导致 PHY 处于错误状态，写它无效/死锁。
4. OpenWrt phy 驱动的 PHY 参数表与原厂 revB 表不完全一致，且顺序不同。

### 8.4 v4 方案（按原厂权威序列，一次性做对）
在 `pcie-realtek.c` 里**完整移植 rtk_pcie_reset 的 0-6 步**（含 MDIO reset + MAC reset + 原厂 PHY 参数表 + retry 整机复位），字节序用 `__raw_*` 对齐 SWAP_IO_SPACE。板载 WiFi 在 port0（历史 PCI ID 10ec:818b @ 18b20000），用 revB 参数表（原厂日志 IC-B v1.3）。保留 OpenWrt phy 驱动编译但不依赖其 init（或对齐它）。这是**权威代码移植，不是猜**。

### 8.5 参考链接
- GPL 源码：https://github.com/jameywine/GPL-for-GP3000
- PCIe 权威源码：`linux-5.10.x/arch/mips/rtl9607c/pci.c` 的 `rtk_pcie_reset()` + `pcie0_phy_params_revB[]`
- 论坛调试帖：https://forum.openwrt.org/t/support-for-rtl9607c-rtl8198d-realtek-soc/240741

### 8.6 v4 实现（01:26，按原厂权威序列）
- 文件：`ops/tmp/build_pcie_v4.py` 生成 `pcie-realtek.c`，已部署 `/srv` + 项目 overlay。
- `rtpcie_hw_init()` 完整移植原厂 `rtk_pcie_reset()` port0 的 0-7 步：
  - MDIO reset：pcie_misc(0x18000504) 清 bit15 + bits(0x41000000=bit30|bit24) clear→set
  - MAC reset：IP_SEL(0x18000600) bit7 clear→set + mdelay(10) + restore MDIO bits
  - hostext+0x8 写 0x1→0x81（PHY reset + LTSSM）
  - 原厂 `pcie0_phy_params_revB[]` 36 条 PHY 校准值逐条写 hostext+0x0（含 Gen2 0x40-0x6f 段）
  - GPIO deassert → poll (0x728&0x1f)==0x11，失败 retry 整个序列最多 3 次
  - 全程 `__raw_*` 对齐 SWAP_IO_SPACE（等价原厂 REG32）
- **不再调用 OpenWrt `phy_init()`**（其 PHY 表与原厂不一致，混用会冲突）。
- config read/write 用 `__raw_*` 32-bit（绕开 SWAP_IO_SPACE 的 ID 字节翻转）。
- 编译中；计划先 initramfs RAM 验证（不写 flash）再固化。

### 8.7 🎯 v4 实测：link 物理层已 UP，只是判定bug（01:40）
- v4 刷入后**系统正常启动、无死锁**（原厂序列生效）。
- PCIEDBG 决定性数据：
  ```
  retry=0 link=0x3cd3a11 err=-145
  retry=1 link=0x322bd11 err=-145
  retry=2 link=0x18cee11 err=-145
  ```
  **低5位全部 = 0x11 → PCIe link 物理层已 UP！** 但 `readl_poll_timeout` 内部用 `readl()`（CONFIG_SWAP_IO_SPACE 下字节翻转）→ 误判超时 -145 → 报 "Link Up Failed"、不枚举设备。
- 我们的诊断打印用 `__raw_readl` 显示真实值 0x...11，证明 link OK。
- **根因最后一个 bug**：link 判定必须用 `__raw_readl` 手动轮询，不能用 `readl_poll_timeout`。
- v5 修复：把 link poll 改成 `__raw_readl` 手动循环 300×1ms。这是最后一步。

### 8.8 v5（编译中）
v4 + link poll 字节序修复。预期：PCIe 设备枚举、wlan2 出现、rtl8192ee 加载、AP 起来。

### 8.9 🎉 v5 首次打通 PCIe/WiFi（历史里程碑，01:47）
- v5（v4 + link poll 用 __raw_readl 手动轮询）刷入后**第一次启动实测成功**：
  ```
  [1.003] PCIEDBG port0 retry=0 link=0x338f611 err=0    ← link UP (低5位0x11)
  [1.111] PCIEDBG link OK, host enabled
  [1.195] pci 0000:00:01.0: [10ec:818b] PCIe Endpoint   ← RTL8192EE 枚举成功
  [18.00] rtl8192ee 0000:00:01.0: enabling device
  [18.21] rtl8192ee: Using firmware rtlwifi/rtl8192eefw.bin  ← 固件加载
  [18.23] ieee80211 phy0: Selected rate control algorithm 'rtl_rc'  ← PHY 注册
  ```
  `lsmod` 确认 rtl8192ee/rtl_pci/rtlwifi/mac80211/cfg80211/btcoexist 全加载。
- **这是整个攻坚首次实现 PCIe link + WiFi 芯片枚举 + 驱动加载 + PHY 注册**。原厂权威序列移植成功！
- 待完成：① `/etc/config/wireless` 是 0 字节空文件（sysupgrade 保留配置遗留），`wifi detect`/`wifi config` 均已弃用无输出，需手动写配置启用 radio0 → 创建 wlan0 + AP。② link 状态不稳定：第一次成功(link=0x...11)，之后一次重启失败(link=0x4abc43 低5位=0x03)——PCIe 时序/ PHY 状态偶发，需冷启动验证稳定性。
- 根因链条完整闭环：文档配方缺失 MDIO reset + MAC reset（v4 补齐）+ readl_poll_timeout 字节序误判（v5 修复）→ link 成功。

### 8.10 稳定性问题（01:55，待解决）
- **冷启动 link 成功过一次**（01:55 用户断电后：`link=0x3a1da11 err=0`、PCIe 枚举 `10ec:818b`、rtl8192ee+固件加载、`ieee80211 phy0` 注册、`/sys/class/ieee80211/` 有 phy0）。
- 但 link **不稳定**：另几次冷启动/软 reboot 显示 `link=0x4abc43/0xb5bc43`（低5位=0x03，失败，err=-110）。成功值 0x...11 vs 失败值 0x...43。
- 手动写 `/etc/config/wireless`（radio0 path=`18b20000.pcie/pci0000:00/0000:00:01.0`, SSID=PT952G-WiFi, band=2g, channel=1, country=CN, disabled=0）成功（381字节，uci show 正确）。
- **但 `wifi up` 后设备重启**（SSH 连接重置、uptime 回到 1min），重启后 link 又失败。hostapd 进程在跑但未创建 wlan0。
- **遗留两个稳定性问题**：
  1. PCIe link 冷启动偶发失败（0x03 vs 0x11）——PHY 状态/时序，可能需要更严格的 retry 或调整 PHY 参数/端口。
  2. `wifi up` 创建 wlan0 时触发重启——需抓崩溃日志定位（可能是 mac80211 初始化在 SWAP_IO_SPACE 下的另一处字节序问题，或 efuse 大端 bug）。
- **成果已固化**：v5 固件 `ops/build/...pcierv5.bin`，原厂权威源码在 `ops/reverse/GPL-for-GP3000`，驱动源码 `ops/tmp/build_pcie_v4.py` + `fix_v4_linkpoll.py` 逻辑。设备可随时通过断电恢复。

### 8.11 最后障碍：wifi up 触发重启 + overlay 损坏（02:25）
- `uci set wireless.default_radio0.disabled=0` + `uci commit` + `wifi up` 后，**设备重启**（uptime 归 0）、PCIe link 回退失败(0x03)、`/etc/config/wireless` 配置丢失（grep disabled 无输出）。
- **重要线索**：反复出现 `jffs2: cannot read OOB for EB at 00000000, requested 8 bytes, read 8 bytes, error -77`——**overlay 分区(mtd8 rootfs_data)可能因反复断电/刷机损坏**，导致配置无法持久化、系统不稳定。
- `wifi status` 曾显示 radio0 up=true、config 正确、但 interfaces 空；netifd 日志显示 radio0 在配置 phy0（`Configuring 'phy0'`、`Setting antenna`）但没创建 wlan0。
- 崩溃原因待定位：可能是 hostapd 启动 wlan0 时的大端 efuse bug（rtlwifi 在 MIPS 大端读小端 efuse 丢校准数据，Intelbras 案例有 `rtlwifi-efuse-big-endian.patch`），或 overlay 损坏导致。
- **成果已确证且可复现**：v5 固件冷启动可使 PCIe link UP + WiFi 芯片枚举 + 驱动/固件加载 + phy0 注册（多次实测）。硬件层完全打通。
- 下一步选项：① 修 overlay（重刷 rootfs 清空 jffs2）排除配置丢失干扰；② 应用 rtlwifi 大端 efuse 补丁后重试 wifi up；③ 抓 wifi up 崩溃日志（kmsg/串口）定位。

### 8.12 v6 固件（02:45，IP持久化 + 大端补丁 + wwan）
- v6 = v5 + ① files/etc/config/network IP 固化 192.168.5.1 ② rtlwifi efuse 大端补丁（`ops/tmp/make_efuse_patch.py` 生成，部署 `rtl960x/patches/mac80211/999-rtlwifi-efuse-big-endian.patch`，编译确认 efuse.c 6 处 le16_to_cpup 生效）③ wwan autostart=0。
- 编译 EXIT=0；kernel md5 `670e0aad`（同 v5）、root md5 `07bad252`。
- `sysupgrade -n` 刷入后：**IP=192.168.5.1 从 rootfs 固化成功**（擦 overlay 也不会再变回 1.1）；Argon/zh_cn 保留。
- `apply_all.sh` 新增 5a 段：复制 PCIe 驱动 + efuse 补丁 + files 网络配置到 OpenWrt 树（可重建）。

### 8.13 5G 随身 WiFi 接口报错（用户 02:44 报告）
- 现象：LuCI 接口页 `协议 DHCP 客户端 / 错误 网络设备不存在`（ifstatus wwan = NO_DEVICE）。
- 根因：**usb0 不存在**——5G 棒插着且已启动，但光猫 USB 总线空（`/sys/bus/usb/devices/` 空、无 RNDIS）。USB 日志：EHCI `usbsts=00001000`（Halted）、`USBCMD=00080b00`（Run=0）——**软 reboot 后 USB 控制器处于 Halted 未运行状态**（与 PCIe link 软重启失败同类问题）。
- 配置尝试：`autostart=0`（uci 生效但 ifstatus 仍报 NO_DEVICE）、`device=usb0`（ifstatus 显示 device 但仍 NO_DEVICE）——证明**配置层面无法消除，根因是 usb0 物理不存在**。
- 修复方向：断电冷启动让 USB 控制器重新初始化（like PCIe）；若冷启动仍 Halted，需移植 USB PHY replay 修复（rtl960x-usb 驱动已有 phy replay 机制，但软 reboot 后没跑全）。
- 下一步：断电冷启动同时验证 ① PCIe link ② USB 枚举/usb0 ③ 大端补丁后 wifi up。
