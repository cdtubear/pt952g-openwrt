# PT952G LAN 数据面攻关方案

> **📌 状态（2026-12-17 11:10）**：LAN 数据面 ✅ 已完成并稳定，无新增待办。该方案已结案，下文为攻关记录。
> 生成：2026-12-15 04:00
> **最后更新：2026-12-15 21:20（LAN 已确认打通）**
> 依据：`README.md`（03:52）、`docs/pt952g-usb-progress.md` 第九~十四节、git 历史（最新 `85ab3c9`）
> 目标：让 4 个 LAN 口能收发帧 → 下游设备可拿到 IP → 完成「USB 5G WAN + LAN 下游 NAT」最终形态

---

## ★ 结案状态（2026-12-15 21:20）：LAN 数据面已打通 ✅

> 以下正文是当时的攻关计划（假设 A `PHY_PATCH_DONE` 等），**实际结论是该假设不成立**，问题已在字节序/时钟配置层解决。

- 实机证据（21:18 串口）：
  ```
  ifstatus lan → "up": true, "l3_device": "switch.1"
  lan3 carrier=1
  lan3 rx_packets=3587 / tx_packets=3110   ← 双向均有帧，不再是零帧
  ```
- 实际修复：并非 `PHY_PATCH_DONE`。运行时置位 `m 3000114 1 1` 反而让 lan3 掉链（carrier 1→0），证明假设 A 错误并已回滚（见 `rtl960x_dsa.c.before_patchdone`）。真正的修复是 `CONFIG_SWAP_IO_SPACE` 全局字节翻转后，GMAC/交换机/SPI-NAND 等驱动统一改用 `__raw_*` 或 `REGMAP_ENDIAN_BIG`，使 PHY MDIO 与数据通路正常。
- 下文第三~六节的验证步骤仅作历史排查记录，**无需再执行**。

---

## 一、现状速览（先对齐事实，避免用过期信息决策）

| 子系统 | 状态 | 证据 |
|---|---|---|
| 系统底座 | ✅ 可用 | NAND B bank 启动、ext4 overlay、LuCI、复位键 |
| **USB 主机 + 4G/5G 棒** | ✅ **已打通**（第 30 版，设备当前在跑） | `rndis_host` 注册 `eth1`，冷启动零掉线、自动拿 `192.168.10.100/24`，网关 RTT 0.9ms |
| **LAN 数据面** | ❌ **唯一卡点** | 链路 Up（100M/Full），但交换机端口**双向零帧**：`rx_packets=0`，PC 发 DHCP 但设备 `logread` 无 DISCOVER |
| 网页/SSH 刷机 | ⏸ 依赖 LAN 通 | U-Boot 无 ping/TFTP，唯一通道串口（优化后约 13 分钟/次） |
| 公网上网 | ⏸ 非链路问题 | 当前 4G 棒自身无数据服务；链路已无未知项，换有服务的棒/卡即可验 |

**一句话**：硬件已排除（原厂固件下 DHCP+ARP 双向通），问题 100% 在我们这套 OpenWrt 的 `rtl960x_dsa` 驱动/板级初始化里。

### 版本与设备状态
- 设备实机：**第 30 版**（内核 crc32 `90e89742` / rootfs `ea2fd8e0`），稳定，未被污染
- 第 31 版：只做了取证、**未出镜像**
- 工作区干净（只有未跟踪的 `.idea/`）

---

## 二、卡点根因假设（按可信度排序）

### 假设 A（最强）：`PHY_PATCH_DONE` 从未置位 ★★★★★
- `rtl960x_dsa.c` 第 64-65 行定义了 `WRAP_GPHY_MISC(0x114)` / `PHY_PATCH_DONE(BIT(0))`
- 第 1064 行有注释明确写："PHY_PATCH_DONE enables PHY control via SoC... must be set before the PHYs are probed"
- 但**全驱动没有任何一处代码去写这一位**
- 第 31 版实机读 `0x3000114`（= 基址 `0x1b000000` + `0x114`）= `0x00000000`，证实该位从未置起
- **决定性验证只需一条命令**：`m 3000114 1 1` 置位后看 LAN 是否恢复

### 假设 B：L2 表 `hit_bit` 导致 `-ENOSPC` ★★★
- 每个端口报 `failed to add FDB entry: -ENOSPC`，连交换机自身 MAC 都装不进 L2 表
- 来源 `drivers/soc/realtek/otto_table.c` 写表后 `hit_bit` 未置位
- 与 rx=0 未必同因，但如果 L2 学习表完全不可用，转发也会失效

### 假设 C：CPU tag insert/aware 或端口 MAC / MII mux 未初始化 ★★★
- 第 10 版已排除：VLAN、帧长、端口能力寄存器、STP、dnsmasq、插错口
- 剩余候选：CPU tag 的 insert/aware 配置、用户端口 MAC enable、MII/RGMII mux 选择

---

## 三、推荐方案：最小验证优先，逐层收敛

核心原则（沿用项目已有教训）：
1. **先 overlay 验证、后回填镜像**——配置/脚本类改动写 `/etc/...`（掉电不丢），串口几秒生效，不付 13 分钟刷机成本
2. **一次串口会话只发一条 usbpoke 命令**——避免第 31 版把串口打死的陷阱
3. **判断设备状态只认串口日志/真实流量**——`ping 192.168.5.1` 本机假应答不可信

### 阶段 1：安全验证 `PHY_PATCH_DONE`（5 分钟，不动镜像）

**前置**：设备断电冷启动（不能用 `reboot -f`），停在 `root@OpenWrt:~#`，确认串口正常。

1. **先打防护补丁**（可选但强烈建议，避免重演事故）：把 `/proc/usbpoke` 的 `r` 命令个数钳到 64，`n>64` 返回 `-EINVAL`。这一步需要重编内核（13 分钟），若想省时间可跳过，但必须严格遵守"只读单值"纪律。
2. **用掩码写置位**（比裸 `w` 安全）：
   ```
   echo "m 3000114 1 1" > /proc/usbpoke
   ```
   回显应为 `00000000 -> 00000001`。
   > ⚠️ 只用 `m` 或 `w`，**不要用 `r`**；若必须读，只能 `r 3000114 1`（显式带个数 1），且单独一条命令、单独一次会话。
3. **立刻验证数据面**：
   - 电脑侧：`dhcpcd` 或 `udhcpc` 重新要 IP（或持续 ping 192.168.5.1）
   - 设备侧：`cat /sys/class/net/lan3/statistics/rx_packets`（多刷几次看是否增长）
   - 设备侧：`logread | grep DHCPDISCOVER`（看是否收到）
4. **判定**：
   - ✅ rx_packets 开始增长、收到 DHCPDISCOVER → 假设 A 成立，进入阶段 2 固化
   - ❌ 无变化 → 假设 A 不成立，进入阶段 3

### 阶段 2：固化到驱动（若阶段 1 成功）

在 `rtl960x_dsa.c` 的 `rtl960x_setup_user_mdio()` 之前（PHY probe 前）补一段：
```c
/* SoC takes over PHY control; must be set before PHYs are probed */
ret = regmap_update_bits(priv->regmap, RTL960X_WRAP_GPHY_MISC,
                         RTL960X_PHY_PATCH_DONE, RTL960X_PHY_PATCH_DONE);
if (ret)
        return ret;
```
- 具体 regmap 变量名按驱动实际的 `priv->regmap` / `priv->regmap_core` 核对后再写
- 按项目流程：改 build_dir → 回写 `files-6.18` → 导出补丁 → `run8.sh` 编译 → `flash4.ps1` 烧写
- 烧写后冷启动，重复阶段 1 的验证步骤确认固化生效

### 阶段 3：若 `PHY_PATCH_DONE` 无效，按顺序验证 B/C

| 顺序 | 动作 | 预期 | 失败后 |
|---|---|---|---|
| 3.1 | 查 `otto_table.c` 的 `-ENOSPC`：dump L2 表状态、`hit_bit` 处理 | 若能装进 MAC，转发应恢复 | 转 3.2 |
| 3.2 | 核对 CPU tag insert/aware：对照原理图/原厂，检查 `rtl960x_dsa.c` 的 tag 配置 | CPU port 应正确打/解 tag | 转 3.3 |
| 3.3 | 用户端口 MAC enable + MII/RGMII mux：用 usbpoke 读/写对应寄存器 | 端口 MAC 应处于 enable | 转阶段 4 |
| 3.4 | 抄原厂寄存器：从 `mtd3.bin`（config 分区）找账号，或原厂内核 + 自写读寄存器程序 dump 交换机寄存器，与 OpenWrt 逐项对照 | 找到差异项 | 转阶段 4 |

> 参考：第 10 版已有 `/proc/usbpoke` 读写示例（偏移相对 `0x18000000`，交换机基址 `0x1b000000` 要加 `0x3000000`），可直接复用。

### 阶段 4：若驱动侧久攻不下（备选路线）

- **换用原厂 SDK 的 DSA 驱动**：厂商 GPL 包 `jameywine/GPL-for-GP3000` 里若有交换机驱动源码，移植过来（工作量中等）
- **绕开 DSA**：用 Realtek 自家 `rtl960x` 交换机的裸寄存器操作，在 OpenWrt 里手动配 VLAN/端口转发（工作量大，但可控）
- **带外管理兜底**：在镜像里加 `r8152`/`asix`/`smsc95xx` USB 网卡驱动，用 USB 网卡做管理口，先把网页/SSH 刷机通道打通（阶段 12 已提），再慢慢调 LAN

---

## 四、配套优化（可与主线并行）

1. **构建树改动导出成补丁**：`uci-defaults`、`hotplug`、12 个 `.ko`、`config-6.18`、`usb.mk`、`.config` 尚未 git 化，尽快固化，避免环境丢失
2. **修 `usbpoke` 防护**：`r` 个数钳到 64 + 加 `r1 <偏移>` 单读命令（第 14.4 节待办）
3. **`init.d/usbmodem` 模块顺序**：`cdc_mbim`/`qmi_wwan` 在 `cdc-wdm` 之前加载报 `Unknown symbol`，调整顺序
4. **网页/SSH 刷机**：LAN 通后立即启用 `sysupgrade`（7.4 MB 十几秒），彻底告别串口 13 分钟

---

## 五、风险与回退

| 风险 | 规避 |
|---|---|
| `usbpoke` 把串口打死 | 只用 `m`/`w`，`r` 必须带个数 1；一次会话一条命令；死了就断电冷启动 |
| 内核 panic / 起不来 | 原厂双 bank 完好（k0/r0 从未写），U-Boot `setenv sw_commit 0` 或回写 mtd1/mtd2 即可回退 |
| 刷机中断 | 用独立进程 `Start-Process ... -WindowStyle Hidden`，避免被新消息打断（第 29 版教训） |
| overlay 丢失 | 所有验证有效的配置及时回填镜像/导出补丁 |
| `reboot -f` 卡死 | 永远断电冷启动 |

---

## 六、下一步（最小动作）

1. 断电冷启动设备，确认停在 `root@OpenWrt:~#`
2. 串口执行 **一条命令**：`echo "m 3000114 1 1" > /proc/usbpoke`
3. 电脑侧重试 DHCP，设备侧看 `rx_packets` / `logread | grep DHCPDISCOVER`
4. 把结果发我，据此进入阶段 2（固化）或阶段 3（继续排查）

> 这一步 5 分钟、不改镜像、可立即回退（断电即恢复原值），是当前性价比最高的验证。
