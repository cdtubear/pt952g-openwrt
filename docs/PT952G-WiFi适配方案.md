# PT952G WiFi 适配方案（板载 RTL8192ER / PCIe）

> 生成：2026-12-15 12:10
> **最后更新：2026-12-15 21:20（PCIe 打通 + 软重启掉链修复 + AP 配置固化）**
> 状态：✅ **PCIe link 打通、rtl8192ee 驱动加载、wlan2 出现**；AP 配置已固化，待烧写验证。

---

## 更新日志

| 日期 | 变更 |
|---|---|
| 2026-12-15 21:20 | PCIe link 打通确认（link=0x11 / PCI ID 10ec:818b / rtl8192ee 加载 / wlan2 出现）；定位 hostapd `Invalid country_code '00'` 根因；WiFi AP 配置固化到 uci-defaults；软重启掉链根因与 phy_init 恢复修复；启用 CONFIG_DEVMEM 供 LED 诊断 |
| 2026-12-15 12:10 | 初版：记录架构障碍与可选路径（当时的分析，已被上面取代） |

---

## 一、已确证的事实（实锤）

| 项 | 结论 | 证据 |
|---|---|---|
| WiFi 芯片 | RTL8192ER（PCIe 2.4G 11n） | 原厂 `wlaninfo`：`RTL8192ER firmware version 31.1`；内核 PCI ID `10ec:818b` |
| 物理接口 | **PCIe pcie0**（不是 USB） | 原厂日志：`PCIE0 reset pin is set to GPIO 40` / `Port0 Link@2.5GHz`；内核 `wlan2` 挂在 `18b20000.pcie/.../0000:00:01.0` |
| WiFi MMIO | PCIe MEM `0x1a000000`；芯片配置空间 `0xba000000`（原厂口径） | 内核 host bridge ranges；原厂 `base_addr:ba000000` |
| Reset 脚 | GPIO 40 = `&gpio1 8` | 原厂日志 + dtsi `reset-gpios=<&gpio1 8>` |
| 原厂驱动 | 私有 `rtl8192cd.ko` v3.6.2（builtin），绕过标准 PCI 枚举直接 mmap | 原厂启动日志 |
| OpenWrt 驱动 | **`rtl8192ee`**（rtlwifi 框架）+ 内嵌固件 `rtl8192eefw.bin` | `dmesg`：`RTL8192EE` 加载成功；固件来自 Debian `firmware-realtek` deb，内嵌进内核 `CONFIG_EXTRA_FIRMWARE` |
| 用户态工具 | `wpad-basic-mbedtls` / `hostapd` / `iw` 已编入 rootfs | 编译 config + 实机 `ps` |

---

## 二、打通 PCIe 的关键修复（已实机验证）

### 2.1 走过的弯路（死路，勿重试）
1. `PHY_PATCH_DONE` 置位 → 掉链（回滚）
2. 在 pcie 驱动里执行 `phy_init()`（默认 gen2x1 参数）→ 破坏 U-Boot 已配好的 PHY，link 起不来 → **冷启动路径必须跳过 phy_init**
3. usbpoke 读 syscon/0x23010 → 卡死（改用内核 ioremap）
4. PCI config 用 `readl()` → 在 `CONFIG_SWAP_IO_SPACE` 下字节序被翻转，ID 读成 `8b81:ec10` → 改用 `__raw_readl()`

### 2.2 最终生效的配置
- **DTS**：`&pcie0 status="okay"`；`&pcie0_phy compatible="realtek,rtl9607c-revB-gen1x1-pcie-phy"`（原厂 LF/HF 校准参数，比 gen2x1 更贴合这块板）
- **PHY 驱动** `phy-rtk-pcie.c`：
  - regmap 加 `REGMAP_ENDIAN_BIG`（修复 MDIO DONE 位读取）
  - 补 `ENABLE_LTSSM_BIT`（upstream 遗留 TODO，不置位 LTSSM 永远停在 DETECT）
- **PCIe 控制器驱动** `pcie-realtek.c`：
  - probe 里写 `pcie_misc(0x18000504)=0x41bf0000`（原厂 PLL 配置，不写则访问 hostcfg 死锁）
  - 自定义 config read/write 用 `__raw_readl/__raw_writel`（绕开 SWAP_IO_SPACE）
  - IP reset pulse（0x18000600 bit7）+ `hostcfg+0x1008` 写 1→0x81 触发 link training
  - link 状态轮询：`(0x728 & 0x1f) == 0x11` 判 link up

### 2.3 实机验证结果（冷启动）
```
[1.447010] realtek-pcie 18b20000.pcie: PCIEDBG try 0 link last=11 ok=1
[1.454420] realtek-pcie 18b20000.pcie: PCIEDBG hw_init done link_ok=1
```
`iw dev` 显示 `phy#3 / Interface wlan2 / addr 00:e0:4c:81:92:02`；`PCI_ID=10EC:818B`。

---

## 三、软重启掉链（本轮修复的核心问题）

### 3.1 现象
- 冷启动（断电上电）：U-Boot 完整跑一遍 PHY 初始化 → link=0x11，wlan2 正常出现
- 软重启（`reboot` / `wifi reload` 触发）：link 卡在 0x03，10 次 retry 全失败，wlan2 消失，PCIe 总线上无设备
- 用户态无法恢复：没有 devmem；`unbind/bind` 不触发新的 probe（`hw_init enter` 仍只有 1 次）

### 3.2 根因
软重启走 watchdog SOC reset，U-Boot 的 PHY 初始化被跳过/不完整，PHY 处于半初始化中间态；而 OpenWrt 驱动为了保住冷启动的 link 主动跳过了 `phy_init()`，于是软重启后没有任何一方重新校准 PHY。

### 3.3 ⚠️ 修复尝试失败并已回退（2026-12-15 21:42）
曾在 10 次 trigger 全失败后加 `phy_init(pcie->phy)` 重校准分支（`_deploy/add_phy_reinit_fallback.py`）。21:18 固件经 SSH+sysupgrade 刷入后，**软重启时该分支触发，系统彻底挂死**（串口无输出、SSH 断连、Ctrl-C 无响应）。

**根因修正（22:20，重要）**：复核挂死日志 `sysupgrade_boot.log`，PCIe 输出**停在 `reset try 6`，根本没有 "triggers failed"/"re-init PHY" 日志**——说明系统**从未走到 phy_init 分支**！真正挂死原因是 **PCIe retry 循环本身**：软重启后反复 toggle GPIO reset + 写 hostcfg 0x1008 触发，在 try 6-7 附近把总线搞死锁。冷启动第一次就 link up（不进 retry）所以没事。所以之前"phy_init 挂死"的判断是错的。
**结论**：问题不是 phy_init，而是"软重启时 PCIe 反复 reset 会挂死"。已回退该补丁（`_deploy/revert_phy_reinit.py`），重新编译 `sysupgrade-stable.bin`（21:41）。根治要点见下方 3.4。

**软重启掉链的正确方向（2026-12-15 21:50 U-Boot 层研究结论）**：
- ❌ **方案②（改 U-Boot 重走 PHY）经研究不可行**：完整分析原厂 `mtd0_boot.bin`（preloader+U-Boot）和 `mtd1.bin`（U-Boot env）后确认——**U-Boot/Preloader 里根本没有 PCIe 初始化代码**（搜索 `0x18000504`/`0x18b20000`/`0x41bf0000` 等 PCIe 常量全部不存在）。U-Boot 的 bootcmd 只有 `en_wdt=mw b8003268 e7c00000` + 读内核 bootm，无任何 PCIe 操作。PCIe PHY 初始化 100% 在原厂内核里做。所以"改 U-Boot 重走 PHY"实际是从零写一段 PHY 初始化汇编进原厂二进制（无源码、风险极高），不现实。
- ❌ **方向 A（watchdog CPU reset）经复核也不可行**：补丁 835 注释明确记录——`OTTO_WDT_MODE_CPU`(1)/`SOFTWARE`(2) 在这颗芯片上**不会完整复位**，busybox reboot() 会以 "System halted" 卡死，这正是当初改用 SOC reset 的原因。换 reset mode 只会让 reboot 失效，不解决问题。
- ✅ **保守方案（兜底）**：接受"冷启动才 link up"。reboot 后 LAN/系统正常但 WiFi 不恢复；需 WiFi 时断电冷启动。
- 🔬 **根治方向（见 3.4，进行中）**：用户明确要求彻底根治。根因已修正为"软重启 PCIe 反复 reset 挂死 + PHY 残留态"，根治要点是**软重启时一次性把 PHY 复位到冷启动态，而不是反复 reset**。

### 3.3b 根治进展（2026-12-15 23:20，重大修正）
- **"phy_init 挂死"是误判**：把 `phy_init()` 从"10 次 retry 之后"移到"try 0 失败后立即调用"（probe 上下文），实测 `early phy_init ret=0` 成功、系统不挂死。旧版挂死是 retry 10 次把脏总线搞死锁后才轮到 phy_init。
- **但仍未 link up**：phy_init 后 link 从 `03`→`00`（PHY 复位到 DETECT 态），trigger 后不训练。判断缺 IP reset pulse（原厂顺序 IP reset→PHY init→trigger）。正在验证"phy_init 后补 IP reset pulse"。
- **刷机提速**：Linux 侧 `mtd write /tmp/uImage k1` 秒级刷内核（SSH 传文件 + mtd write + reboot），不用串口。⚠️ 切勿 `mtd erase k1` 后不写回。

### 3.4 根治方案（2026-12-15 22:20 制定，待验证）

**核心思路**：冷启动与软重启驱动看到的 pcie_misc 初值相同（都是 409f0000），差异在 PCIe PHY 模拟状态。软重启后反复 PCIe reset 会挂死，所以不能靠 retry；正确做法是**在 reboot 前把 PHY/WiFi 芯片复位到冷启动态**，让软重启等同于冷启动。

**候选方案（按可行性排序）**：
1. **在 watchdog restart（reboot 函数）里加复位序列**：在触发 SOC reset 之前，先拉低 WiFi reset GPIO（gpio1 8 / GPIO40）保持几十 ms，并写 `0x18b21008`（PCIe PHY power ctrl）的 reset bit 复位 PHY。这样 reboot 后 PHY 从干净态起来 = 冷启动效果。改动在 `otto_wdt_restart`，reboot 路径里操作安全（即将重启，不怕挂）。**优先验证此方案**。
2. **U-Boot env 加 mw 复位命令**：在 bootm 前用 `mw` 写 PHY reset 寄存器。但 U-Boot 无 GPIO 命令，只能复位 PHY 不能复位 WiFi 芯片，效果可能不完整。
3. **逆向原厂 3.18 内核 PCIE_reset_procedure**：原厂有 `PCIE_reset_procedure` 函数 + `PCIE reset try` 循环能成功恢复，反汇编它（字符串 VA 0x814fdb90 / 0x81648f44）拿到确切 PHY 复位序列。静态 xref 困难（PIC/GOT），工作量大。

**验证方法**：设备恢复后，先在 U-Boot 里用 `mw` 手动写 PHY reset + GPIO，再 `boot`，观察软重启后 link 是否 =0x11。验证通过再固化到内核 reboot 函数。

**U-Boot 环境变量原文（原厂 mtd1.bin）**：
```
bootcmd=if itest.s ${sw_tryactive} == 2; then run boot_by_commit;else run boot_by_tryactive;fi
boot_by_tryactive=...run en_wdt;run b0/b1...
en_wdt=mw b8003268 e7c00000
b0/b1=setenv bootargs...;spi_nand read ${freeAddr} ${fl_kernel1/2} ...;bootm ${freeAddr}
```
无任何 PCIe/WiFi 初始化。

---

## 四、AP 配置固化

### 4.1 根因（为什么之前配了没生效）
1. 原 `/etc/rc.local` 用 `grep -q "config wifi-device 'radio2'"` 判断是否追加配置，但 radio2 是系统 `wifi detect` 自动生成的（已存在），判断为真 → **追加段从未执行**
2. 自动生成的 radio2 是 `disabled=1` + `country='00'`，hostapd 报 `Invalid country_code '00'` / `Cannot enable IEEE 802.11d without setting the country_code` → `hostapd.add_iface failed`

### 4.2 修复
新增 `package/base-files/files/etc/uci-defaults/60_pt952g_wifi`，首次启动无条件创建/覆盖 radio2：
- `path='18b20000.pcie/pci0000:00/0000:00:01.0'`（实机验证的完整路径）
- `band=2g` / `channel=1` / `htmode=HT20` / `country=CN` / `disabled=0`
- `ssid=PT952G-WiFi` / `encryption=psk2` / `key=12345678` / `network=lan`

在线验证过的等价 uci 命令（当前设备已 commit，但软重启掉链后 wlan2 消失）：
```
uci set wireless.radio2.disabled='0'; uci set wireless.radio2.country='CN'
uci set wireless.default_radio2.ssid='PT952G-WiFi'
uci set wireless.default_radio2.encryption='psk2'; uci set wireless.default_radio2.key='12345678'
uci commit wireless
```

---

## 五、当前状态与待验证项

- **刷机方式升级**：IP 通（1-2ms）时用 SSH 传固件 + `sysupgrade -n`，比串口 YMODEM 快得多。dropbear 无 sftp-server，SCP 不可用，改用 `cat fw.bin | ssh root@192.168.1.1 "cat > /tmp/fw.bin"` + md5 校验。
- **稳定固件**：`_build/firmware/sysupgrade-stable.bin`（2026-12-15 21:41，9.4 MB），含 WiFi AP 固化 + `CONFIG_DEVMEM=y`，**不含**已回退的 phy_init fallback。
- **设备当前状态**：因 21:18 固件的 phy_init fallback 在软重启时挂死，串口/SSH 均无响应，**必须断电冷启动**恢复，然后重刷稳定固件。
- **恢复后需验证**：
  1. 冷启动 `link=0x11`，wlan2 出现
  2. `iw dev` 显示 AP、`ssid=PT952G-WiFi`（WiFi 固化脚本生效）
  3. `/dev/mem` 存在（DEVMEM 生效），`dd` 抓 `0x18023000` LED 寄存器
  4. 手机/电脑能搜到并连上 `PT952G-WiFi`

---

## 六、相关文件
- 原厂日志：`_deploy/vendor_boot2.log`
- PCIe 调试脚本：`_deploy/add_link_retry.py`、`skip_phyinit.py`、`fix_pcie_pll.py`、`fix_pci_config_v2.py`、`add_phy_reinit_fallback.py`
- 补丁：`patches-6.18/835-pt952g-wdt-reboot-fix.patch`（reboot 修复，已验证）
- DTS：`rtl9603_yhtc_pt952g.dts`（pcie0=okay + gen1x1 PHY）
- 固件：`firmware-pt952g/rtlwifi/rtl8192eefw.bin`
- WiFi 固化脚本：`package/base-files/files/etc/uci-defaults/60_pt952g_wifi`
