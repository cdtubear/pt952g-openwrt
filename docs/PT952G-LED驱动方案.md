# PT952G LED 驱动方案与进度

> **📌 状态（2026-12-17 11:10）**：LED 驱动 ❌ 仍未完成——`CONFIG_DEVMEM=y` 已开，但 GPIO↔面板灯映射从未抓到，无 `leds-rtl9607c` 驱动。属低优先，未列入当前攻坚。下文方案保留待日后需要时继续。
> 生成：2026-12-15 05:20
> **最后更新：2026-12-16 02:50（新方案：重装 OpenWrt 精简版，gpio-leds 路径）**
> 结论：用户新需求含 LED。基于上游 `pinctrl-rtl9607c.c` 源码（权威）确认了 LED/GPIO 复用机制——**gpio-leds 可行**：DTS 不声明 pledN 功能组时，gpio-leds request GPIO 会自动置 IO_GPIO_EN(0x38) 把引脚切到 GPIO 模式。唯一缺口：**GPIO 引脚↔面板灯的对应映射从未抓到**（须一次原厂对照或实机逐个验证）。

## 🔴 2026-12-16 新方案要点（覆盖下面旧的诊断方案）
- 用户放弃原厂逆向抓寄存器（历史上多次抓数全空），改为在新编译的 OpenWrt 精简版里做 LED。
- 路径：DTS 加 `gpio-leds` 节点（不配 pledN 功能组）+ `CONFIG_LEDS_GPIO=y`（已在 config）+ `kmod-ledtrig-netdev`（已在 device.mk）。
- 引脚映射（来自 pinctrl 源码，仅表示"哪些 pin 支持 LED"，非面板对应）：pled0=GPIO6, pled1=7, pled2=8, pled3=9, pled4=10, pled5=12, pled8=15, pled9=16, pled13=20, pled14=21, pled15=32, pled16=33, pled17=35。
- ⚠️ **待定**：具体哪个 GPIO 接电源/LAN1-4/internet 灯需要实机确认。当前先配置一个最小集（电源灯 + 4 LAN 灯），映射为最可能的推断，需实机验证后修正。

---

## 更新日志

| 日期 | 变更 |
|---|---|
| 2026-12-15 21:20 | 用户选择"烧写时带诊断抓寄存器"路径；在内核启用 `CONFIG_DEVMEM=y` 并关闭 `IO_STRICT_DEVMEM`；准备 `cmd_led_dump.txt`（dd 读 0x18023000 LED 引擎段）；SDK 逆向进展记录 |
| 2026-12-15 05:20 | 初版：探明硬件事实 + 两条实现路径 + 数据源分析 |

---

## 一、探明的硬件事实（已证实）

| 项 | 结论 | 证据 |
|---|---|---|
| LED 实现方式 | Realtek **片内 LED 引擎**（非普通 GPIO） | 原厂 `librtk.so` 有完整 `dal_rtl9607c_led_*` API |
| 引脚复用 | LED/GPIO pinmux，寄存器 `IO_LED_EN=0x18023010`（bits 0-17 对应 LED 0-17） | 内核 `pinctrl-rtl9607c.c:20` + SDK `IO_LED_EN_RTL9607C_FIELDS` |
| 内核 pinmux 支持 | ✅ 已有 `pled0~pled17` 功能组 | `pinctrl-rtl9607c.c:193-205`，pledN→BIT(N)；引脚映射：pled0=pin6, pled1=7, pled2=8, pled3=9, pled4=10, pled5=12, pled8=15, pled9=16, pled13=20, pled14=21, pled15=32, pled16=33, pled17=35 |
| 内核 LED 引擎驱动 | ❌ **没有**（只有外挂 RTL8231 芯片驱动，不适用） | 内核 6.18 `drivers/leds` 无 rtl9607c |
| 内核 GPIO LED | ✅ `CONFIG_LEDS_GPIO=y`，但 LED 脚默认非 GPIO 模式 | config-6.18 |
| 当前设备 | ❌ `/sys/class/leds/` **为空**（0 个 LED），DTS 无 LED 节点 | 2026-12-15 实机确认 |
| 原厂 LED 清单 | power(g/r)、internet(g/r)、lan1-4、pon、los、1G、wlan0/1、usb、fxs1/2 | 原厂 `led` 工具 `led test set ...` |
| upstream 同类板 | RTL9607 的 alphion/bt-pon 板用 **`gpio-leds`**（把 LED 脚配成 GPIO） | `dts/rtl9607_alphion_asee-1447.dts` / `rtl9607_bt-pon_bt-g711ax.dts` |

---

## 二、SDK 逆向进展（已做）

从原厂 `librtk.so`（strip，无 section header）提取到：
- LED 字段表符号（`nm -D`）：`LED_EN_RTL9607C_FIELDS@0x1266f0`、`DATA_LED_CFG@0x1267d8`、`LED_BLINK_RATE_CFG@0x1267a0`、`LED_FORCE_VALUE_CFG@0x1267b8`、`LED_ACTIVE_LOW_CFG@0x1267d0`、`PON_LED_CFG@0x1266b8`、`IO_LED_EN@0x127de0`
- 字段描述符格式：每项含 msb/lsb + field index（如 `0x271`、`0x272`）
- 访问函数：`dal_rtl9607c_led_config_set` 调 `reg_field_set(a0=0x548, a1=0xa0b, ...)`——0x548 是 SDK 寄存器表索引，非 MMIO 地址
- 分析脚本：`_deploy/parse_led_fields.py`、`dis_led_func.py`、`dis_full_led.py`、`find_regtable.py`、`dis_led_regs.py`

**尚未拿到**：SDK register index (0x548 等) → 实际 MMIO 地址的映射。原厂 LED 引擎寄存器实际值历史上从未抓到过（`_deploy/stock_led_regs.log` 不存在，几次抓数都是空的）。

---

## 三、实现路径决策

| 路径 | 做法 | 状态 |
|---|---|---|
| A：SDK 逆向写驱动 | 继续逆向 reg index→MMIO 映射，写 `leds-rtl9607c.c` 平台驱动 | 部分完成（字段表已提取，寄存器映射未拿到） |
| B：原厂寄存器对照 | 切原厂 dump LED 引擎寄存器值，回 OpenWrt 照抄 | 历史抓数失败；且需额外断电切原厂 |
| **C：烧写带诊断抓寄存器（本次选定）** | 在 OpenWrt 内核启用 `/dev/mem`，烧写后用 `dd` 直接读 `0x18023000` LED 引擎段，一次抓全 | ✅ **已就绪，待烧写后执行** |
| D：GPIO 直驱 | 把 LED 脚配成 GPIO + `gpio-leds`（upstream 同类板已验证路径） | 备选项，需先知道引脚-灯对应关系 |

**选择 C 的理由**：不切原厂、不额外断电，和 PCIe 修复一起烧写一次即可抓到权威寄存器值，之后据此写正式驱动。

### 路径 C 的执行准备（已完成）
- 内核 config：顶层 `.config` 加 `CONFIG_KERNEL_DEVMEM=y`；generic config 改 `CONFIG_DEVMEM=y`、关 `CONFIG_IO_STRICT_DEVMEM`
- 已确认编译后内核 `.config` 里 `CONFIG_DEVMEM=y` 生效
- 抓数命令已备：`_deploy/cmd_led_dump.txt`
  ```
  dd if=/dev/mem bs=4 skip=100699140 count=1 | od -An -tx4   # IO_LED_EN 0x18023010
  dd if=/dev/mem bs=4 skip=100699136 count=64 | od -An -tx4   # LED 引擎块 0x18023000 x64
  ```
  （skip 值已核对：`0x18023010/4 = 100699140`）

---

## 四、必须正视的现实：部分灯没有数据源

| LED | 数据源 | 能否真正工作 |
|---|---|---|
| power | 系统电源 | ✅ 可以（常亮/双色） |
| internet | WAN 状态 | ✅ 可以（跟随 wwan） |
| lan1-4 | 网口链路/活动 | ✅ 可以（走交换机引擎，最有用） |
| 1G | 网口速率 | ✅ 可以 |
| wlan0/1 | WiFi 状态 | ✅ PCIe WiFi 已打通，可用 |
| usbhost | USB 设备 | ✅ 可以 |
| **pon** | EPON 光口 | ❌ 光口放弃，无数据源，只能常灭 |
| **los** | EPON 光口 | ❌ 同上 |
| **fxs1/2** | VoIP/POTS | ❌ VoIP 放弃，无数据源 |

真正在意义的灯：power/internet/lan1-4/1G/wlan/usb。pon/los/fxs 按约定常灭。

---

## 五、下一步（待烧写后）

1. 烧写 `sysupgrade-devmem.bin` 后，确认 `/dev/mem` 存在
2. 执行 `cmd_led_dump.txt`，抓 `0x18023000` 段 64 个 word + `IO_LED_EN`
3. 对照原厂字段表（LED_EN/DATA_LED_CFG/BLINK_RATE/FORCE_VALUE/ACTIVE_LOW）解析各灯配置
4. 写 `leds-rtl9607c.c` 平台驱动 + DTS LED 节点，编译烧写验证
5. 若 `/dev/mem` 因故不可用，回退路径 D（GPIO 直驱）或路径 B（切原厂抓数）

---

## 六、相关文件
- 字段提取：`_deploy/parse_led_fields.py`、`dis_led_func.py`、`dis_full_led.py`、`find_regtable.py`、`dis_led_regs.py`
- 抓数命令：`_deploy/cmd_led_dump.txt`、`cmd_stock_led_read.txt`、`stock_grab_all.ps1`
- 历史日志：`_deploy/verify_led_*.log`（均为早期验证，无有效寄存器值）
- pinctrl：`files-6.18/drivers/pinctrl/realtek/pinctrl-rtl9607c.c`
- upstream LED DTS 参考：`dts/rtl9607_alphion_asee-1447.dts`、`rtl9607_bt-pon_bt-g711ax.dts`
