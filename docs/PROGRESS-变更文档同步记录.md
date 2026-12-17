# PT952G 变更—文档同步台账

## 📌 当前总览（2026-12-17 18:45，读本文档先看这里）

- **设备状态**：✅ **正常运行**，4G 棒（ZTE `19d2:0581` RNDIS）稳定连接：eth1=`192.168.10.100`、wwan up、**经带电 USB HUB**。当前固件 `ops/build/openwrt-pt952g-4g-exfat.bin`（md5 `2b27d3c3`，build-id `ad5935cc`）。ext4 overlay 保留；5gpanel 网页已删；WiFi/PCIe 已移除；双 U 盘（exFAT+vfat）自动挂载读写正常。
- **✅ U 盘/SD 卡支持（18:45）**：HUB 上插的 SD 卡（`346d:5678` Speed SD 3.1，62.9GB）是 **exFAT** 格式，原固件无 exFAT 驱动→内核见 `/dev/sdb1` 但挂载不了。补齐：`config.seed` 加 `kmod-fs-exfat`+`blkid`；`hotplug.d/block/10-usb-mount` 自动挂载 exfat/vfat/ext4 分区到 `/mnt/usb-<dev>`；`init.d/pt952g-usb-mount` 开机兜底（block 事件早于脚本就绪时补挂）。**实测**：开机自动挂 `/dev/sdb1`→`/mnt/usb-sdb1`（exfat rw，58.6G），miui zip 4.15GB 等文件全读到，写入测试成功且跨刷机保留，4G 不受影响。
- **✅ 双 U 盘 vfat 支持（18:55）**：第二个 U 盘（`048d:1234` Disk 2.0，Armbian boot 分区）是 vfat，初缺驱动挂载报 `No such device`。补 `kmod-fs-vfat`+`nls cp936/cp950/utf8`（固件 ko：fat/vfat/nls_*）。实测两个盘开机自动挂载、读写含中文文件名全通过：exFAT 盘 58.6G、vfat 盘 382M（`/mnt/usb-sdb1`、`/mnt/usb-sdc1`）。注：U 盘另一 btrfs 分区（Armbian rootfs）未挂载，如需可加 `kmod-fs-btrfs`。
- **⚠️ 公网仍不通（18:20 全量测试确认）**：棒子 WebUI API 查得 SIM IMSI=`460113426164491`（联通卡已识别）、`modem_main_state=modem_init_complete`，但 **`network_type=No Service`、`ppp_status=ppp_disconnected`**——棒子搜不到移动信号/未注册网络。属 SIM/信号侧问题，非适配问题（光猫侧路由/DNS/NAT 全对）。详见 `docs/test-reports/2026-12-17-4G插卡后全量测试报告.md`（27 项实测）。
- **✅ 删除 5G 随身 WiFi 网页（18:10）**：用户要求删掉 5G 面板。删除整个 `luci-app-5gpanel` package（菜单/JS tab 版/socat 转发服务/uci-defaults/ACL）+ `config.seed` 的 `luci-app-5gpanel`/`socat` + `ops/scripts/wsl-add-5gpanel.sh`。4G 棒无 Web 管理页需代理，socat 仅服务 5gpanel 故一并删。固件 squashfs 验证：5gpanel 残留 0、socat 残留 0、LuCI/Argon/zh_cn 保留。
- **✅ 新增开机 WWAN 绑定兜底 `pt952g-wwan-bind`（18:10）**：刷机后发现 eth1 在开机 22.9s 注册早于 netifd/hotplug 就绪，hotplug "add" 事件丢失 → wwan 无 device（NO_DEVICE）。加轻量兜底服务（rc.local 启动，轮询 90s 检测 usbnet→绑定+ifup，**不 rebind/reset USB 控制器**，避免重蹈 5G 守护脚本 rebind 打断设备的覆辙）。**验证**：刷机后开机 uptime=70s，兜底日志 `bound wwan to eth1 (boot fallback)` → wwan up、eth1 IP、网关通，全程无手动干预。
- **✅ WWAN 从 5G 换成 4G 棒（17:57，用户决策）**：User 放弃 Unisoc 5G 棒（断电冷启动后 USB 接口 100% 不激活，PORTSC CCS=0，rebind/HCRESET/PHY replay/port-reset/force-disconnect 全部无效——设备固件层面问题，host 软件够不到），改插 ZTE 4G 棒（`19d2:0581` ZTE RNDIS + usb-storage MMC）。
  - **4G 棒裸连（直连 EHCI）会每 3-12 秒自复位**：枚举→register eth1→拿到 IP→disconnect 循环。排除软件因素（守护脚本、usb-storage、up 频率、DHCP 触发均无关）。
  - **解法：带电 USB HUB**。插上自带电源的 USB HUB 后（拓扑 `1-1.4.1`），棒子稳定：实测 40 秒掉线计数=0、IP 持续、wwan up。**验证了历史记录第718-722行的结论**（带电 HUB 下 RNDIS 棒能被 netifd 持住而稳定）。
  - **重要清理**：删除 5G 专用的 `pt952g-wwan-watch` 守护脚本（其 EHCI rebind 逻辑对 4G 有害，会打断设备模式切换）+ rc.local 启动行。4G 完全靠标准 hotplug（`10-wwan`/`10-wwan-net`，已支持 eth1）+ netifd `wwan` DHCP 接口自动连接。**重启实测**：uptime=34s 时 eth1 已拿 IP、wwan up、守护脚本残留=0——无需守护脚本。
  - **公网说明**：4G 棒路由/DNS 配置正确（default via 192.168.10.1 dev eth1），但公网不通（DNS 超时、ping 公网丢包）——**棒子自身无移动数据服务**（SIM/信号侧问题），非 OpenWrt 适配问题。链路层已无未知项。
- **✅ WiFi/PCIe 彻底移除（16:35）**：用户放弃 WiFi。移除 kmod-rtl8192ee/rtlwifi/iw/wpad + firmware、内核 `CONFIG_PCIE_REALTEK`/`CONFIG_PHY_RTK_PCIEPHY` 改 not set、DTS `&pcie0`/`&pcie0_phy` disabled、apply_all 删除所有 PCIe/WiFi 注入逻辑并新增 `disable_cfg()` 强制关闭。**收益**：消除 PCIe link 随机失败 + 偶发启动死锁，固件 11MB→9.7MB。**验证**：启动无 PCIe/WiFi 打印、lsmod WiFi=0、PCI 设备空。
- **5G 守护脚本调试教训（留档）**：深挖发现 EHCI HSE 锁死可软件恢复（`usbpoke w 21214 8` 清 HSE → `w 21210 2` HCRESET，`hcreset TIMEOUT→OK`），但 5G 棒设备侧 USB PHY 不上电（PORTSC CCS=0），所有 host 信号无效——确认设备固件层面问题。另修正过守护脚本 rebind 打断设备 30 秒模式切换的 bug（ENUM_WINDOW=40s），但换 4G 后该脚本整体删除。
- **存储设计说明（用户问）**：`/overlay` 15.3M（SPI-NAND Flash，持久化配置/软件包）vs `/tmp` 120.6M（RAM tmpfs，临时文件）——嵌入式标准设计，Flash 小而持久、RAM 大而快，合理。需大空间用 extroot。
- **IPv6 说明（用户问）**：WWAN RNDIS 只给 IPv4，无 DHCPv6-PD 前缀可委派，LAN 下游客户端无法获公网 IPv6（只能 link-local/ULA）。属设备侧限制。

---

## 📌 历史总览（2026-12-17 16:05）

- **设备状态**：✅ **正常运行**，当时固件 `ops/build/openwrt-pt952g-final.bin`（md5 `9fb46c53`），ext4 overlay + 5gpanel tab 版 + 5G 守护脚本全部固化。
- **✅ ext4 overlay 持久化已修复（16:05）**：此前 flag 存 mtd8 size，sysupgrade 后 size 不变但数据打乱 → 跳过格式化 → tmpfs。**最终方案**：env flag 改存 overlay BUILD_ID（config.seed+preinit 脚本 md5，apply_all 写入 `/etc/pt952g-overlay-build-id`），新固件 bid 不同强制格式化一次、正常 reboot bid 相同保留数据；sysupgrade 另加 `fw_setenv pt952g_ext4_done 0` 双保险。**验证**：刷机首启 `(re)format mtd8 bid=49620958b651` → ext4 挂载成功；断电重启 `ext4 overlay ready (bid=...), keeping data` → 标记 `/etc/persist_final.txt` 跨重启保留。
- **✅ 5gpanel tab 切换版已固化进固件**：此前它只在 overlay（tmpfs 重置后丢失/旧版）。根因：我多次 `make` 没同步 package，编译树里是旧 `5gpanel.js`。已手动同步 tab 版（cbi-tabmenu + lazy iframe）进编译树并编进 squashfs，断电重启后验证 `grep cbi-tabmenu` = 1。
- **🎉 5G 随身 WiFi 自动连接（守护脚本）**：`files/etc/init.d/pt952g-wwan-watch` 编进 squashfs，开机 S95 自启 + rc.local 双保险。开机 15s 后每 5s 轮询：无 usbnet 则 unbind/bind EHCI 模拟重插；usb0 出现则自动绑 wwan+ifup。**验证**：多次 reboot 自动连上（192.168.9.2 + 网关通）；但 16:05 这次断电后 5G 模块进入深度僵死，rebind x6 未唤醒（硬件偶发，需物理重插——软件已尽力，非守护脚本缺陷）。
- **⚠️ 偶发死锁**：一次软 reboot 后设备挂死（ping/串口全无），物理断电恢复。与历史 PCIe link 偶发死锁一致（此次断电后 link=0x36ba611 成功）。非 ext4/5gpanel 改动引入。
- **编译流程修复**：apply_all.sh 重跑时 device.mk 重复追加导致 `empty variable name` 编译失败 → 改为幂等 + device.mk 补末尾换行；argon clone 兼容已存在目录。

---

## 📌 历史总览（2026-12-17 14:50）

- **设备状态**：✅ **正常运行**（当时刷的是 PCIe fix3 固件，md5 `1e7a73b5`，基于 v5.1 + PCIe 时序增强）。ext4 overlay 持久化仍有效。
- **⚠️ WiFi PCIe link 稳定性未根治（14:50 验证结论）**：PCIe link 训练成功/失败呈**随机性**——冷启动有时 `link=0x3dfab11`（成功，芯片枚举 10ec:818b + phy0 注册）、有时 `link=0x4abc43/0xb5bc43`（失败，低5位0x03），软 reboot/sysupgrade 后必失败。已做驱动时序增强（fix3：PERST# 100ms + retry 间 200ms + 6次 retry + 1s 轮询，commit `e7d69ce`），能提升但无法保证成功率。判断为**硬件信号完整性/时序裕度问题**（非纯代码 bug）；WiFi 芯片热复位不可靠，只有物理断电能复位。
- **`wifi up` 未成功创建 wlan0**：PCIe link UP 时执行 `wifi up` 返回 RC=0 但 `iw dev` 空、`wifi status` 返回 `{}`、无 wlan0.conf；曾观察到执行后设备重启（uptime 归零）。根因未最终定位（疑似 mac80211/efuse 大端字节序问题），待 PCIe link 稳定后再抓崩溃日志。
- **历史固件**：ext4 v5.1 `016352fb`；PCIe fix/fix2/fix3 在 `ops/build/`。

---

## 📌 历史总览（2026-12-17 13:00）

- **设备状态**：✅ **正常运行**，ext4 overlay 持久化固件 v5.1 已刷入并验证通过（md5 `016352fb`）。
- **✅ ext4 overlay 持久化已彻底解决**：jffs2 `error -77` / tmpfs overlay / 配置重启丢失 全部解决。写入标记 `/etc/v51_test.txt` → reboot → 标记保留 = 持久化铁证。方案：preinit `79_pt952g_ext4_overlay` v5.1 用 U-Boot env flag（`pt952g_ext4_done`+`pt952g_ext4_size` 绑定 mtd8 分区大小）判断是否需要格式化；ext4 编译进内核（`CONFIG_EXT4_FS=y`）。
- **已完成**：USB host 驱动缺失回归修复（5G "网络设备不存在"真因）、5G RNDIS 数据链路打通（usb0+DHCP+网关通）、PCIe/WiFi 硬件层打通、LAN 打通、IP 5.1 迁移、ext4 overlay 持久化。
- **5G 冷启动晚到**：设备物理特性，软件 4 种手段实测无解，冷启动后需物理重插一次——非 bug，不修。
- **🚫 按需求不做**：GPON 光口 / OMCI / VoIP 三项均不实施，开源调研结论存档。
- **GitHub 仓库**：已清理 fork 残留（13 项 EN7526FU/EcoNet）+ 67 项调试产物，已脱离 fork 网络（`fork:false`），独立仓库 `cdtubear/pt952g-openwrt`。
- **PC 刷机前提**：以太网静态 IP `192.168.5.100/24` + 关 Windows 防火墙；设备 SSH 可用时走 SSH wget，否则串口 wget（PC 起 `python -m http.server 8899`）。

### 🏁 ext4 攻坚结案：检测方法迭代（关键教训）
让 preinit 只在"首次/分区变化"时格式化 mtd8 一次，尝试了 5 种方法：
1. **v2 `dd` 读 superblock magic**：❌ mtdblock8 读出全 0（该 NAND 不可靠）→ 每次启动都格式化 → 配置全丢。
2. **v3 `mount -t ext4 -o ro` 探测**：❌ ext4 当时是模块 `=m`，preinit 未加载；改内建后探测仍失败。
3. **v4 先 modprobe 再探测**：❌ 探测依旧失败（preinit 阶段 mtdblock 挂载探测不可用）。
4. **v5 单纯 env flag**：❌ sysupgrade 会改变 mtd8 分区大小（0x01040000→0x01080000），flag 残留但 ext4 数据失效 → 误判跳过 → 退回 tmpfs。
5. **✅ v5.1 env flag 绑定分区大小**：flag 存 `pt952g_ext4_done=1`+`pt952g_ext4_size=<size>`，两者都匹配才跳过格式化；分区大小变化自动重新格式化一次。**验证：标记跨 reboot 保留。**

最终产物：`ops/build/openwrt-pt952g-ext4-v51.bin`（md5 `016352fb`）= ext4 内建内核 + v5.1 脚本 + mkfs.ext4。

---

## 🔴 最新发现（2026-12-17 03:05）：5G 随身 WiFi「网络设备不存在」根因 = USB 主机驱动未编译

- **纠正此前判断**：不是「5G 比 OpenWrt 启动慢」的时序问题，而是**当前固件根本没有编译 USB 主机控制器驱动，usb0 永远不可能生成**——所以 LuCI 接口页报「网络设备不存在」。
- **三方铁证**：
  1. 冷启动日志 `ops/tmp/v6cold_log.txt`（02:52 抓）：只有我们 clk 驱动的 `rtl960x-usb: phy run done`（PHY 初始化在 clk 层手动做），**完全没有** `usbcore` / `ehci-platform` / `ohci-platform` / `hub` / `rndis_host` 打印——USB 主机控制器驱动没加载。
  2. 实时 SSH（192.168.5.1）：`/sys/bus/usb/devices` 目录不存在；`lsmod | grep usb` 空；`/lib/modules/6.18.67/` 无任何 usb/ehci/ohci/rndis/cdc 模块；`/etc/modules.d/` 与 `modules-boot.d/` 无 USB 加载脚本。
  3. 编译侧：`/srv/openwrt/.config` 有 `CONFIG_PACKAGE_kmod-usb-core=y` / `kmod-usb-net-rndis=y`，但 **`kmod-usb2`（EHCI/OHCI host controller）遗漏**、`kmod-usb-ohci is not set`；内核 `.config` 为 `# CONFIG_USB_SUPPORT is not set`；`build_dir/.../drivers/usb/*.ko` = 0 个。
- **这是回归**：对照 `ops/logs/dmesg_now.txt`（12-16 15:24，内核编译时间戳与现在完全相同 `#0 SMP Wed Dec 16 00:07:22 2026`）：当时 USB 是完整的（`usbcore` + `ehci-platform 18021200.usb` + `ohci-platform 18020200.usb` + `hub 2-0:1.0` + `rndis_host` + `cdc_ether`）。说明是后来为修 WiFi KLIB / PCIe / IP 迁移反复 `make` 时，`kmod-usb2` 从顶层配置丢失，之后所有 rootfs 都没有 USB host 驱动。
- **修复（已完成，USB host 打通）**：
  - 备份 `/srv/openwrt/.config` → `.config.before-usbfix-12170300`。
  - **真正的第二层根因**：`target/linux/generic/config-6.18:7919` 有 `# CONFIG_USB_SUPPORT is not set`（上游 generic 默认显式关 USB 父菜单），顶层 `CONFIG_USB_SUPPORT=y` 是包层符号不会转成内核符号。补 `CONFIG_KERNEL_USB_SUPPORT=y`（会被 kernel-defaults.mk:119 的 awk 转成内核 `CONFIG_USB_SUPPORT=y`）+ `CONFIG_PACKAGE_kmod-usb2=y` + `kmod-usb-ohci=y` 三者缺一不可。
  - **编译踩坑链（已解决）**：①kmod 选择没合并进内核 `.config`（stamp 缓存）→ 清 `.config*` 中间文件；②vermagic 不匹配 Error 67（旧 kmod `3d9c4b24` vs 新内核）→ 清所有 `.kmod-*_installed` stamp + 旧 ipk；③启用 USB 后暴露 NEW 选项 `PHY_RTK_RTD_USB2PHY` 导致 syncconfig 非交互失败 → `yes "" | make -C $K oldconfig` 喂默认值。最终 `make -j2` BUILD_RC=0。
  - 产物 `ops/build/openwrt-pt952g-usbfix.bin`（10,301,695 B，md5 `1fabae0c`），含 `usbcore/ehci-hcd/ehci-platform/ohci-*/rndis_host/cdc_ether` 14 个 .ko + 模块加载脚本；DSA/PCIe WiFi 补丁经重编验证仍在。
  - **03:17 SSH sysupgrade 保留配置刷入成功**（md5 一致、config saved、device back online，仅有的 10054/banner 异常是重启瞬间正常断链）。
  - **验证（03:30）**：`usbcore`/`ehci-platform 18021200`/`ohci-platform 18020200` 全部加载、`USB 2.0 started`、`/sys/bus/usb/devices/` 出现 `usb1/usb2/1-0:1.0/2-0:1.0`（此前为空）、`lsmod` 有 usbcore+ehci+ohci+rndis+cdc、协议栈驱动全注册。**USB host 层完全打通**。
- **5G 设备实测打通（重插后）**：用户重插 5G USB 后抓到完整枚举：`usb 2-1: new full-speed (OHCI)` → `usb 2-1: disconnect`（设备自重置）→ `usb 1-1: new high-speed (EHCI)` → `rndis_host 1-1:1.0 usb0: register ... RNDIS device 82:ef:22:8d:0e:17`。手动 `uci set network.wwan.device=usb0` + `ifup` 后：**DHCP 拿到 `192.168.9.2/24`、默认路由 `via 192.168.9.1 dev usb0`、ping 网关 5/5 通、DNS `192.168.9.1`**。→ 5G 数据链路 + RNDIS + DHCP 完全打通。外网 ping 223.5.5.5 不通 + DNS SERVFAIL = 5G 模块自身尚未注册移动网络（设备侧，非适配问题）。
- **wwan 接入 wan 防火墙区**：手动 `uci add_list firewall.@zone[1].network=wwan` + reload，为 LAN 客户端 NAT 转发做准备。**已把此步固化进 `files/etc/uci-defaults/97-pt952g-wwan`（找到 name=wan 的 zone 动态 add_list wwan）**，并同步 WSL。注：此改动尚未重新编译进固件，当前设备靠手动配置。
- **⚠️ 冷启动设备晚到（核心遗留）**：5G 设备纯 USB 供电、一直插着，但 OpenWrt 冷启动后 EHCI PORTSC `21224=00e08404`（bit0 CCS=0 = 无设备连接），总线上只有 root hub，设备不枚举；必须物理重插才出现（先 OHCI full-speed → 自重置 → EHCI high-speed）。印证用户最初判断"5G 启动比 OpenWrt 慢"——设备就绪时机晚于 host 初始化。软件 rebind EHCI 控制器（unbind/bind `18021200.usb`）能重启 host 但设备仍不枚举（因设备此刻真的没驱动 D+）。待做：开机延迟循环检测 usb0，未出现则周期性 unbind/bind ehci+ohci 模拟"重插"触发二次枚举。
- **⚠️⚠️ 软重启死锁（历史问题复现）**：03:05 为验证 hotplug 自动绑定执行 `reboot`（软重启），设备**卡死**：ping 不通、串口 COM16 连续 5 分钟零输出（连发回车也无响应）= 内核死锁。断电冷启动恢复（47.9s LAN 进入 forwarding）。**再次确认：本机只能用冷启动，软重启/reboot 命令不可用**。与历史"软重启掉链"同源（WiFi PCIe 类似）。→ 以后禁止用 `reboot` 验证，改用冷启动。
- **⚠️ tmpfs overlay 持久化问题**：冷启动后 `jffs2 not ready yet, using temporary tmpfs overlay` + `cannot read OOB ... error -77`，导致所有运行时 UCI 改动（wwan device、firewall zone）重启即丢。uci-defaults 固化是绕开此问题的正确方向（每次 tmpfs 初始化都会重跑）。彻底修 jffs2（重刷/擦 mtd8）仍是待办。
- **当前设备状态（01:18 冷启动恢复后）**：OpenWrt USB 修复版固件正常运行，192.168.5.1、LAN 通、USB host 全加载；5G 未枚举（需重插）；wwan 无 device、firewall zone 无 wwan（tmpfs 丢失，除非重插触发 hotplug）。**设备在线、可用、未变砖**。

### ⚠️⚠️ 纠错（09:55）：jffs2 overlay「擦除即可」是错误结论 → 必须上 ext4
- 09:4x 执行 `/sbin/mtd erase rootfs_data`（擦除 mtd8，配置本就未持久化故无损），随后用户要求直接 `reboot`（无法断电）。
- **第一次 reboot（擦除后，空 fs）**：jffs2 在 40s 后台完成格式化并成功挂载，`/proc/mounts` 显示 `/dev/mtdblock8 /overlay jffs2 rw`、overlayfs upperdir=`/overlay/upper`。SSH 连上，写入 `persist_test.txt` + firewall wwan 配置到 `/overlay/upper/etc/config/`，sync。→ **当时误判为「jffs2 修好了、不用 ext4」**。
- **第二次 reboot（写入数据后）**：`mount_root: failed to mount -t jffs2 /dev/mtdblock8 /tmp/overlay: I/O error` + `jffs2: cannot read OOB for EB at 00000000 ... error -77` → 退回 tmpfs；串口验证 `persist_test.txt` = LOST、firewall 退回 `'wan' 'wan6'`、wwan 无 device。**配置全部丢失，持久化失败**。
- **结论**：jffs2 在这颗 SPI-NAND 上**写入数据后再启动必坏**（擦除只管第一次空 fs）。文档旧结论「jffs2 必然 -77，改用 ext4」正确。之前"擦除即可"判断作废。
- **附带发现**：overlay 异常时 dropbear 未启动（SSH banner 空、TCP 22 accept 但不发 banner），但串口 root shell 正常（自动登录）。设备未变砖。
- **当时的下一步（任务#89，✅ 已于 12-17 13:00 完成）**：实现 ext4 overlay——顶层补 `CONFIG_KERNEL_EXT4_FS=y`/`JBD2`/`MBCACHE` + 启用 e2fsprogs + preinit 格式化 mtd8 + fstools `100-mtd-identify-ext4.patch`。**注**：该段提出的 `CONFIG_KERNEL_EXT4_FS` 符号后来证明非法（被 oldconfig 丢弃），最终改用 kmod-fs-ext4 包注入 + generic config `=y` + v5.1 env-flag 检测方案完成，详见文首"ext4 攻坚结案"。

### 🔧 ext4 overlay 攻坚进展（10:00-10:48）
- **配置层根因厘清**：`CONFIG_KERNEL_EXT4_FS` 不是合法 OpenWrt 符号（Config-kernel.in 只有 POSIX_ACL/SECURITY 子选项），`make oldconfig` 会删掉 → ext4 一直没进内核。正确做法两条：①顶层启用 `CONFIG_PACKAGE_kmod-fs-ext4=y`（KCONFIG=`CONFIG_EXT4_FS`+`CONFIG_JBD2`，经 package-metadata 注入）；②`target/linux/generic/config-6.18` 直接改 `CONFIG_EXT4_FS=m` + `CONFIG_USB_SUPPORT=y`（USB 也靠这个持久，因 `CONFIG_KERNEL_USB_SUPPORT` 同样非法）。NEW 选项 `PHY_RTK_RTD_USB2PHY/USB3PHY` 也在 generic config 显式 not set 固化。
- **编译成功（10:15）**：`ops/build/openwrt-pt952g-ext4.bin`（md5 `f2dfb28a`），含 ext4.ko/jbd2.ko、mkfs.ext4、preinit `79_pt952g_ext4_overlay`、USB 驱动、DSA/PCIe/efuse 补丁。
- **刷机路径打通**：PC 以太网设静态 192.168.5.100/24（用户管理员权限）+ 关 Windows 防火墙 → 网络通（设备 ping PC 2ms）。设备 SSH 一度不通（dropbear 缺 host key，因 overlay tmpfs），改走**串口 wget 从 PC HTTP 服务器下载固件**（`ops/build/` 下 `python -m http.server 8899 --bind 0.0.0.0`），md5 校验一致后串口 `sysupgrade` 刷入。
- **首次 ext4 启动（10:17）**：preinit 正确执行（`pt952g: formatting mtd8 as ext4 via /usr/sbin/mkfs.ext4`），但 mkfs 失败 `short write while zeroing block 16380` + `I/O error`。根因：**mtdblock8 虚报容量**（blockdev size=33280 扇区≈16.25MB vs mtd8 实际 0x01040000≈15.86MB），mkfs 按全设备写越过分区尾。
- **手动验证解法（10:20）**：`mtd erase rootfs_data` + `mkfs.ext4 -F -q -L rootfs_data /dev/mtdblock8 16200`（显式 1K 块数）→ RC=0，`mount -t ext4 /dev/mtdblock8 /tmp/ext4test` 成功（见 lost+found）。ext4 方案可行，只差脚本指定块数。
- **修复脚本 v2**：`79_pt952g_ext4_overlay` 改为从 `/proc/mtd` 读 rootfs_data 十六进制 size 动态算块数 `(size/1024)-32`，先 `mtd erase` 再 `mkfs.ext4 ... "$blocks"`。重编 `ops/build/openwrt-pt952g-ext4-v2.bin`（md5 `6f07ed87`），确认修复脚本进 rootfs-cache。
- **v2 刷入后死锁（10:37）**：SSH wget v2（md5 一致）→ sysupgrade（config saved / commencing upgrade）→ **设备死锁**：ping 不通、串口多个窗口（150/120/240/180s）零输出、Ctrl-C / U-Boot 中断 / reset / 等看门狗全部无效。与历史多次"sysupgrade 后死锁"同源（wdtharden 那次看门狗 90s 也不复位）。**当前状态：内核死锁，软件手段全失效，需物理断电恢复（用户暂时无法断电）**。
- **断电恢复后待办**：①冷启动看 v2 是否起来；若仍死锁，退回 USB 修复版 `openwrt-pt952g-usbfix.bin`（已验证 stable）；②若 v2 起来，验证 preinit ext4 格式化 + `/overlay` 挂 ext4 + 配置持久化（写标记重启验证）；③5G 冷启动晚到仍需物理重插（软件无解，已证伪自动重扫）。
- **⚠️ 固化待办**：generic config 的 USB_SUPPORT/ext4/PHY 改动、preinit 修复脚本需写回项目 `rtl960x/patch_scripts/apply_all.sh`（当前只在 WSL 生效，重跑 apply_all 会丢）；PC 静态 IP 192.168.5.100 和关防火墙是本次刷机前提。
- **注意**：①当前 overlay 仍退回 tmpfs（`jffs2 cannot read OOB ... error -77`），但 USB kmod 编在 squashfs rootfs，与 overlay 无关；②刷入新固件后 env 应由 platform.sh 注入保护态 `sw_commit=0/sw_tryactive=1`（待复核）；③bank A 原厂保留、只写 bank B、串口 COM16 保底的刷机原则不变。

---

## 🟢 状态快照（2026-12-17 02:30）：IP 迁移完成 + PCIe/WiFi 硬件层打通

- **IP 迁移（02:30，已验证）**：设备 LAN IP `192.168.1.1 → 192.168.5.1`（1.1 与局域网设备冲突）；PC DHCP 自动获取 `192.168.5.172`（无需管理员权限）；DHCP 池 5.100-5.249。SSH `root@192.168.5.1` 登录验证成功（真实协议，非 ping 假象）。**25 个脚本/配置/文档文件全部替换 192.168.1.x → 192.168.5.x**（`ops/tmp/migrate_ip.py`）；`/srv/openwrt/files/etc/config/{network,dhcp}` 同步；历史留档文档（legacy、stable-backup）加注说明原厂 bank A 历史地址仍是 1.1。
- **🎉 PCIe/WiFi 硬件层打通（02:00，历史突破）**：基于原厂 GPL 源码 `jameywine/GPL-for-GP3000/linux-5.10.x/arch/mips/rtl9607c/pci.c` 的 `rtk_pcie_reset()` 完整移植（补 MDIO reset on pcie_misc 0x504 + MAC reset on IP_SEL 0x600 bit7 + 原厂 revB PHY 参数表 + 整机 retry），并修复 `readl_poll_timeout` 在 SWAP_IO_SPACE 下的字节序误判（v5）。实测：link=0x...11 UP、`10ec:818b` 枚举、rtl8192ee 驱动+固件加载、`ieee80211 phy0` 注册。根因链条：文档 2.2 配方漏了 MDIO/MAC reset 两步 + poll 字节序误判。详见 `docs/PT952G-WiFi逆向分析笔记.md` 第八节。
- **遗留**：① link 冷启动偶发失败（0x03）；② `wifi up` 触发重启 + `jffs2 error -77` overlay 损坏。下一步顺序：修 overlay（重刷 rootfs）→ rtlwifi 大端 efuse 补丁 → 重试 wifi up 抓崩溃。
- **当前设备**：OpenWrt v5 固件（`ops/build/...pcierv5.bin`），LAN 192.168.5.1、Argon 中文、env 保护态。PCIe link 状态取决于最近一次启动方式（冷启动可能 UP）。

---

## 🔧 历史事故与恢复（2026-12-16 18:05，WiFi 固件刷机）

> 这一节记录 WiFi 固件刷机暴露的内核回归及恢复过程；下方 16:40 快照是刷机前的稳定态。

- **事件**：17:32 修好 KLIB 后编译出含 WiFi kmod 的固件，SSH sysupgrade 刷入（保留配置，主题/密码/5G 面板均在）。**但冷启动后 LAN + WiFi 全挂**：DSA `probe -5`（unable to register MDIO bus）、PCIe `phy init -145`；`ip addr` 只剩 lo，PC ping 不通，SSH banner 异常。
- **根因**：全量 `make -j14` 触发内核 prepare，把 files overlay 重拷进 build_dir，冲掉了稳定版 build_dir 里手动改过的 `rtl960x_dsa.c`（`RTL960X_PHYADDRMAX` 3→4、`case 0...4`）——836 补丁此前只在项目目录、从未部署到 `/srv/openwrt`，重编必丢。PCIe `-145` 则是 sysupgrade 把 env 写成 `sw_commit=1/sw_tryactive=2`，走 `boot_by_commit` 跳过 U-Boot PHY 初始化。
- **修复**：修好的 `rtl960x_dsa.c` 作为 files overlay 存入项目并加 `apply_all.sh` 校验；重编 `wifi-lanfix.bin`（kernel md5 `1781bb5a` / root md5 `628fc09c`）。env 已在串口改回 `sw_commit=0/sw_tryactive=1`（保护态 + 冷启动走 tryactive）。
- **重刷**：LAN 不通 → SSH/TFTP 不可用（PC 以太网链路 Down、非管理员无法加 192.168.5.7）。改用 **U-Boot YMODEM**（`ops/scripts/uboot_ymodem_flash.py`，loady→crc32→spi_nand erase/write→readback→crc32），kernel→k1(0x2b80000)、root→rootfs(0x3380000)，2KB 测试已验证协议。银行 A 不动，串口保底。
- **状态（18:38）**：YMODEM 刷 lanfix 完成（kernel/root crc32 一致）→ LAN **完全恢复**（switch.1=192.168.5.1、4 口 DSA、ping/SSH 通）；PCIe 仍 `-145`（冷启动也无效，因 U-Boot 无 PCIe 初始化代码，PHY 全靠内核）。

### 🔁 PCIe 单独修复失败 + 回退（19:35）
- 尝试只给 `phy-rtk-pcie.c` 补 `REGMAP_ENDIAN_BIG` + `ENABLE_LTSSM_BIT`（针对 -145），重编 `wifi-phyfix.bin`（md5 `ae70ea70`）SSH 刷入。
- **结果：内核卡死在 PCIe probe**（串口停在 0.87s 后静默、watchdog 不复位）——只改 PHY、pcie-realtek.c 仍上游原版，时序不匹配死锁。
- **回退完成（20:08）**：断电冷启动靠持续发空格+Ctrl-C 抢到 U-Boot（`9607C/9603C#`，脚本 `ops/tmp/grab_uboot.py`），YMODEM 重刷回 `wifi-lanfix.bin`（kernel crc32 `363b760e` / root `58180289` 一致，31 分钟）→ reset。
- **设备现状（20:09 SSH 核对，已恢复稳定）**：LAN 完全正常（switch.1=192.168.5.1/24、lan1 Link Up、SSH 通）；PCIe probe `-145`（不宕机）；主题 Argon / zh_cn / 时区 CST-8 保留；env `sw_commit=1/sw_tryactive=2`（确认态，无看门狗）。**当前设备可用，等同稳定版 + WiFi kmod 已装但硬件探测失败**。
- **结论**：PCIe WiFi 需完整定制套装（含 pcie-realtek.c 的 PLL/raw config/IP reset/hostcfg 触发），单独改 PHY 会死锁；完整套装历史上软重启挂死，是未攻克项。细节见 `docs/PT952G-WiFi适配方案.md` 7.5 节。

### ⚠️ 回退机制重要修正（21:10）：内核死锁时看门狗也没救回来

- **实测事故**：20:35 用 `/proc/usbpoke` 读 `r 10`（CLK_MANAGE 0x18000010）后设备内核死锁——ping 全不通、SSH/HTTP 接受 TCP 但不响应。**保护态 0/1 + procd watchdog running 的情况下，等 115 秒看门狗都没有复位设备**，最终靠人工断电恢复。
- **结论修正**：之前 20:19 的"回退机制完成"结论**只对"启动失败/用户态挂起"有效，对"内核态死锁"无效**。原因：U-Boot `en_wdt` 启的硬件狗被内核 `CONFIG_WATCHDOG_HANDLE_BOOT_ENABLED` 接管后停掉；procd 喂的是内核重新初始化的软狗，内核死锁时喂狗线程被饿死也没用。真正的内核死锁只能靠硬件狗独立复位，但目前链路断了。
- **教训**：禁止用 `/proc/usbpoke` 读 PCIe 时钟/PLL 寄存器（`r 10` 等）——会内核死锁（20:35 实测，靠断电恢复，未写坏 flash）。在线寄存器探测只限已验证安全的地址。

**加固方案（21:20 实现）→ 实测失败（22:00）**：
- 方案：根因是 `realtek_otto_wdt.c` probe 无条件 `regmap_write(CTRL, OTTO_WDT_CTRL_DEFAULT)`（ENABLE=0）关掉 U-Boot 的硬件狗。补丁改为 probe 读 CTRL，若 U-Boot 已置 ENABLE 则保留狗 + `set_bit(WDOG_HW_RUNNING, &wdev.status)`，让内核 hrtimer 接管喂狗（软中断，不依赖 procd），内核死锁时 hrtimer 停 → 硬件狗复位。依据 `watchdog_dev.c:1102` + dw_wdt/aspeed_wdt 等成熟驱动。已应用 `/srv` + 项目副本，编译 EXIT=0。
- **实测结果：失败**。21:24 用 sysupgrade 刷入 `...wdtharden.bin`（md5 `7b292de8`）后设备**完全宕机**（ping 全不通、串口敲回车无响应、内核日志停在 PCIe probe 0.86s）。**加固本身似乎引入了启动死锁**——且断电冷启动仍卡（固件没变），watchdog 90 秒无任何复位。最终靠断电 + 抢 U-Boot（786 个 `9607C/9603C# <INTERRUPT>`）+ YMODEM 重刷 lanfix 恢复（进行中）。
- **结论**：保留 U-Boot 硬件狗 + WDOG_HW_RUNNING 这条路**不能用在 PT952G**（可能与 PCIe probe 死锁耦合，或 watchdog phase1 中断/时钟在早期未就绪）。放弃此加固。
- **最终现实**：PT952G 的内核态死锁（PCIe probe）**没有可靠的自动回退**——硬件狗方案实测无效。刷高风险固件的保底只有：USB-TTL 在手 + 断电冷启动抢 U-Boot + YMODEM 31 分钟。WiFi 攻坚必须接受这个现实：每次测试前确保 TTL 插着，宕机就人工恢复。
- 源码回滚已完成（22:10）：`/srv` 和项目副本的 `realtek_otto_wdt.c` 补丁已撤销（恢复 `regmap_write(CTRL, OTTO_WDT_CTRL_DEFAULT)` 原版，grep `WDOG_HW_RUNNING`=0），下次编译不会再带坏补丁。加固固件 `ops/build/...wdtharden.bin`（md5 `7b292de8`）标记**废弃勿用**。
- **设备恢复完成（22:52）**：断电 + 抢 U-Boot（786 个 `<INTERRUPT>`）+ YMODEM 重刷 lanfix（kernel `363b760e` / root `58180289` 一致）→ 冷启动完整日志确认正常（procd init、模块加载完成、`Please press Enter`）→ SSH 验证 LAN 正常、Argon/中文、env 改回保护态 `0/1`、zonename 已清。**设备回到稳定可用态（等同稳定版 + WiFi kmod 已装但 PCIe probe -145 不启用）**。

### 📋 后续两项待办（用户 19:46 明确要求）
1. **回退机制修复**：WiFi 宕机没回原厂的根因已查明——`inject_sysupgrade.py` 写死 `sw_commit=1/sw_tryactive=2`（确认态，跳过 U-Boot `en_wdt` 看门狗）。而保护态 `0/1` 需要有人喂狗，当前 rootfs **无 watchdog daemon**（`/dev/watchdog0` 无进程打开，`no-fuser`）→ 直接改 `0/1` 会导致正常系统每 50 秒重启（历史 22:55 坑）。修法：先加喂狗 daemon（`/etc/init.d` 定时 ping `/dev/watchdog0`，且仅在关键服务正常时喂），再把 sysupgrade 改回保护态，实现"卡死自动回原厂"。
2. **WiFi 反编译攻坚（不猜）**：禁止再零敲碎打改 PHY。正确路径：反编译原厂 `ops/backup/stock-20261216/mtd4.bin`(k0 内核)/`mtd5.bin`(r0 含 `rtl8192cd.ko` v3.6.2) 提取权威 PCIe PHY 初始化序列（原厂日志的 `PCIE_reset_procedure`、`0x41bf0000` PLL、MDIO PHY 参数），对照 OpenWrt 上游 `pcie-realtek.c`/`phy-rtk-pcie.c` 与 Realtek SDK 成熟做法，一次性给出完整定制套装。前置依赖：先完成待办 1（有自动回退兜底，避免再次宕机需抢 U-Boot 31 分钟）。

**待办 1 已完成（20:19，回退机制修复验证通过）**：
- **关键发现**：OpenWrt procd **原生内置 `[watchdogd]` 线程在喂狗**（`ubus call system watchdog` → `status=running/timeout=30/frequency=5/magicclose=false`）。之前"OpenWrt 无喂狗、改 0/1 会 50s 重启"是历史旧版本的坑，这版系统不存在。故自写的 `files/etc/init.d/pt952g-watchdog` **冗余、未启用**（保留作备用，不影响系统）。
- **实测保护态稳定**：设备 env 从 `1/2` 切到 `sw_commit=0/sw_tryactive=1` 并 reboot，150 秒串口监控 `U-Boot count=1`（无重启循环），SSH 核对 uptime 持续增长、env 保持 `0/1`（pt952g-bootenv 正确把 tryactive 改回 1）、procd watchdog running、LAN 正常。
- **机制确认**：保护态下 U-Boot `boot_by_tryactive` 执行 `en_wdt` 启用硬件狗，procd 每 5s 喂狗（远快于硬件狗超时）→ 健康系统不复位；内核态卡死（如 PCIe probe 死锁）时 procd 线程被饿死→不喂狗→硬件狗复位→boot_by_commit 见 sw_commit=0→自动回原厂 bank A。无需断电/YMODEM。（卡死回退为 U-Boot 硬件狗确定性行为，历史验证过 en_wdt，未做破坏性实测以免回原厂后需 31 分钟 YMODEM 刷回。）
- **代码修复**：`rtl960x/patch_scripts/inject_sysupgrade.py` 的 env 从 `sw_commit=1/sw_tryactive=2` 改为 `sw_commit=0/sw_tryactive=1`（保护态），python 语法校验通过。**下次 sysupgrade 后自动保持自动回退保护**——这正是之前 WiFi 固件宕机不回原厂的根因（旧脚本写 1/2 关掉了看门狗）。
- **当前设备**：env 已是保护态 `0/1`，系统稳定，LAN 正常。回退兜底已就位，可安全开展 WiFi 反编译攻坚。

---

## ✅ 当前设备状态快照（2026-12-16 16:40，实机 SSH 核对）

> 这一节是权威现状——下方历史章节记录过程，若与此节冲突以此节为准。

| 项 | 当前实际值 |
|---|---|
| 固件 | OpenWrt SNAPSHOT r0-58b362c，内核 6.18.67（编译器 GCC 15.3.0）|
| 主题/语言 | **Argon** / **zh_cn**（简体中文）|
| 时区 | `timezone=CST-8`（北京时间），`zonename` 已删除（避免浏览器 Intl RangeError）|
| LAN | switch.1 = 192.168.5.1/24，4 口（lan1~lan4）全 Link Up 1Gbps + forwarding |
| LAN DHCP | 开（192.168.5.100~249），PC 自动获取 192.168.5.172 |
| 启动槽位 | **trial boot 保护**：`sw_commit=0 / sw_tryactive=1`（启动失败看门狗自动回原厂 bank A，不需断电）|
| 5G 棒 | Unisoc USB 5G 棒，rndis_host → usb0，DHCP 192.168.9.2/24（**棒本身未连公网**：ping 网关通、ping 公网丢包、DNS SERVFAIL，需 SIM/信号侧解决）|
| 5G 管理页 | 网络菜单 → "5G 随身 WiFi"，tab 切换（80/9527），socat 8080→9.1:80、9528→9.1:9527，iframe 高度 `calc(100vh-210px)` 拉满 |
| Web 登录 | root / password（网页 curl 登录 302 验证通过）|
| SSH | root / password（paramiko 单方式认证可用；sysupgrade_ssh.py 多方式回退已修）|
| reboot | ✅ 真硬件 SOC reset，无 System halted |
| sysupgrade | ✅ 保留配置可用（SSH 上传→md5 校验→刷写→正常重启），命令行默认保留；`--no-config` 才清空 |
| 备份 | 原厂 8 分区 `ops/backup/stock-20261216/`（md5 校验）；当前稳定版固件 `ops/build/` |
| 未做 | 板载 WiFi（RTL8192ER PCIe）——历史打通但软重启挂死，准备适配；CPU 调频（硬件不支持）|

### 本轮对齐修正（17:32，KLIB 构建修复）
- **KLIB/backports 构建问题彻底修复**（详见 `docs/PT952G-WiFi适配方案.md` 第七节）：
  - 根因：rtl8192ee 的 `KernelPackage` eval 放在 realtek.mk（Makefile 第 98 行 include，早于 377 行的 `define Build/Compile`），导致该 kmod 捕获 `Build/Compile/Default`（无 KLIB_BUILD），backports 报 "kernel headers are incomplete"。
  - 修复三处：eval 移到 Makefile 的 mac80211 eval 之后；补 `config_package,rtl8192ee` 映射使 `CPTCFG_RTL8192EE=m` 生效；补 `+kmod-rtlwifi-btcoexist` 依赖。
  - 构建脚本 `ops/scripts/wsl-kmod-wifi.sh` 已重写为修复版（幂等，含 KLIB 根因注释）。
  - 验证：`make -j14` EXIT=0 零错误；新 sysupgrade.bin（10,168,575 B，sha256 `a9c85a5...f65eec`）已含 kmod-rtl8192ee/rtlwifi/rtlwifi-pci/rtlwifi-btcoexist/mac80211/cfg80211 + wpad-basic-mbedtls + hostapd-common。
  - **设备尚未刷此固件**（当前仍为稳定版），刷机后需验证 wlan2 / `PT952G-WiFi` AP。

### 本轮对齐修正（16:40）
- 5G 面板 iframe 高度从固定 560px 改为 `calc(100vh - 210px);min-height:600px`（tab 切换版）
- 修时区：设备上曾被改成 `timezone='CST-8\'` + `zonename='UTC'`（非本意）→ 改回 `CST-8` 且删 zonename
- 修启动槽位：设备上曾被提交成 `sw_commit=1/sw_tryactive=2`（失去回退保护）→ 改回 trial boot `0/1`
- 重新绑定 5G：usb0 DOWN + wwan 未绑 → `uci set network.wwan.device=usb0; ifup wwan` 恢复 192.168.9.2

---

## Argon 主题 + 5G 管理菜单 + sysupgrade 认证修复（2026-12-16 16:10）

### 主题：Argon（唯一用户可见主题）
- 克隆 `jerrykuku/luci-theme-argon` v3.2.2（ucode 模板，兼容主线 LuCI）到构建树
- config.seed: material → argon；95-pt952g-theme 脚本注销 Bootstrap/Material 注册项，设 `luci.main.theme=Argon`
- bootstrap 包仍被 luci-light 硬依赖编译进来（约 100KB，无法去掉），但界面不可见
- **实测**：设备上 `uci get luci.main.theme` = `Argon`，网页含 8 处 `luci-static/argon`

### 5G 随身 WiFi 管理菜单（新包 luci-app-5gpanel）
- 菜单：网络 → "5G 随身 WiFi"，页面两个 iframe 指向本地转发端口
- socat 转发：`8080 -> 192.168.9.1:80`（Mobile router 管理页）、`9528 -> 192.168.9.1:9527`（中文高级设置）
- 实测两个端口 curl 200，页面内容正确；5G 棒 usb0 拿到 192.168.9.2
- 注：sysupgrade 保留配置后 net hotplug 没自动绑定 wwan，需手动 `uci set network.wwan.device=usb0; ifup wwan`（下次全新刷机 files 里的 net hotplug 会生效）

### sysupgrade 快路径认证修复（关键）
- **根因**：sysupgrade_ssh.py 的 connect() 同时传 pkey + password → 老 dropbear 认证方式冲突，全部失败
- **修复**：依次单独尝试 password / pubkey / 空密码，任一成功即连
- **实测**：`ssh auth via password` → 固件上传 md5 一致 → `sysupgrade /tmp/fw.bin`（保留配置）→ 正常重启、rootfs 没写坏、设备 back online
- 这彻底打通"中文网页 + sysupgrade 快路径"闭环

### CPU 调频：不可行（已核实，未实现）
- `clk-rtl83xx.c` 的 `rtcl_set_rate()` switch 只处理 RTL838X/RTL839X，RTL960X 落 `return -ENXIO` → 内核无 set_rate 实现
- 设备无 `/sys/devices/system/cpu/cpu0/cpufreq/`；U-Boot env 也无频率项（950/500MHz 是启动固定 PLL）
- 要真正调频需逆向 RTL9607C PLL 寄存器写新驱动——无依据、高风险，按"不猜"原则不做

---

## 5G 随身 WiFi 实测（2026-12-16 15:30）

- **内核识别 ✅**：插拔抓到（ops/logs/usb_insert.log）Unisoc 5G 棒 `1782:4d00`(Gadget Serial)→`1782:4038`(Unisoc Phone)，`rndis_host` 绑定生成 **usb0**
- **OpenWrt 侧配置 ✅**：usb0 DHCP 拿到 `192.168.9.2/24`，默认路由 `via 192.168.9.1`，DNS 192.168.9.1；wwan 接口 ifstatus up
- **但公网不通**：ping 网关 192.168.9.1 通(1.5ms)，ping 223.5.5.5 100%丢包，DNS SERVFAIL → **问题在 5G 棒本身蜂窝网络/SIM（未注册网络/欠费/无信号），OpenWrt 侧已完全正确**
- **自动绑定修复**：原 usb hotplug 触发早于 netdev 就绪，没自动绑定；新增 `files/etc/hotplug.d/net/10-wwan-net`（net add 事件保证 DEVNAME 有效）供下次编译生效；当前设备手动绑定中
- 租约 leasetime=315360000（10年）是棒子未联网时的典型假 DHCP

## 时区 RangeError 修复（2026-12-16 15:28）
- LuCI 把 zonename=Asia/Shanghai 传给浏览器 Intl.DateTimeFormat → 预览浏览器缺 ICU 时区数据报 RangeError
- 修：99-init 不设 zonename（保留 timezone=CST-8 北京时间），当前设备也已 uci delete

## 密码策略与 sysupgrade 保留配置（2026-12-16 15:00，用户决定）

- **密码最终 = `password`，网页登录已确认成功**（2026-12-16 15:20）：
  - **网页 curl 验证**：`POST luci_username=root&luci_password=password` → HTTP 302 登录成功；跟随重定向 → `<title>OpenWrt | 概览</title>` + 状态菜单，登录框消失
  - 用户此前在网页登录失败的两个原因：① curl/脚本 POST 漏了 `luci_username` 字段（LuCI 需要两个字段一起提交）② shadow 的 root 行字段错位（被写成 8 段 `user:hash:20803:99999:7:::`，min/max 错位）
  - **已修 shadow 字段**：`root:$5$pt952gx$CPMe.ba7rSuSKf5y9jyfCot185/3eT.IkOajldIuoEA:0:0:99999:7:::`（标准 9 字段）
  - hash 用 Perl crypt 独立验证 `MATCH: YES`（`$5$pt952gx...` = password）；已固化到 `files/etc/shadow`
  - 登录要点：**用户名 root + 密码 password，两个框都填**
- **sysupgrade 默认改为保留配置**（修正之前用 `-n` 导致密码/主题/SSH 公钥丢失）：
  - `sysupgrade_ssh.py` 默认不带 `-n`（等同 LuCI "Keep settings" 勾选）；加 `--no-config` 才清空
  - 网页 sysupgrade 页面也有"保留配置"勾选框，默认勾选

---

## ✅ 里程碑：中文网页 + Material 美观主题（2026-12-16 14:50）

### 用户新需求
"openwrt需要一个中文的网页，带一个美观的主题"

### 实现（已编译+刷入+验证）
- **config.seed** 加：`CONFIG_PACKAGE_luci=y`、`CONFIG_LUCI_LANG_zh_Hans=y`、`CONFIG_PACKAGE_luci-theme-material=y`（uhttpd 自动带入）
- **`files/etc/uci-defaults/95-pt952g-theme`**：设默认主题 Material + 资源路径 `/luci-static/material` + `luci.main.lang=zh_cn`（简体中文）
- **验证**（sysupgrade 快路径刷入，`ops/logs/luci_boot.log`）：
  - 固件 sysupgrade.bin 7.3MB（root 3.6MB，远小于 24MB 分区）
  - rootfs 实测含 `www/luci-static/material{,-dark,-light}`、`luci-i18n-base-zh-cn`
  - `curl http://192.168.5.1/cgi-bin/luci` → `<title>OpenWrt | 概览</title>`、`用户名/密码/登录`、`luci-static/material` ×4 → **中文 + Material 主题确认**
  - 网页地址：`http://192.168.5.1`，登录用户 `root`，密码 `PT952g@2026`（sysupgrade -n 会重置为空，刷后需重设）
- kernel md5 `414ba0a1`（含 gpio-keys），root md5 `d18d1a63`

### 附带修复：复位键 gpio-keys（P4 之一）
- 实机此前无输入设备；根因：`CONFIG_KEYBOARD_GPIO` 位于 `if INPUT_KEYBOARD` 菜单且依赖 `CONFIG_GPIOLIB`，而 target config 只有 `GPIOLIB_LEGACY=y`，且 CRLF 行尾导致 kconfig 解析失败
- apply_all.sh 修：加 `CONFIG_INPUT_KEYBOARD`+`CONFIG_GPIOLIB`，`tr -d '\r'` 规范化行尾
- 验证：`input: keys as /devices/platform/keys/input/input0`（boot 日志）→ **复位键已被内核识别**
- 无害警告：`gpio-button-hotplug` 加载失败（gpio-keys 已内置），不影响功能

### SSH 快路径备注
- 新固件允许 auth "none"（root 空密码，ssh 命令行可直接进）；设密码后需用密码
- setup_ssh_key.py 部署公钥后需 `/etc/init.d/dropbear restart` 才生效

---

## ✅ 里程碑：reboot + sysupgrade + DHCP + 4LAN 全部实机验证通过（2026-12-16 14:30）

### 用户优先级 P2/P3 完成
- **P2 reboot 真硬件重启 ✅**：OpenWrt shell 执行 `reboot` → `reboot: Restarting system`（无 System halted）→ U-Boot → Linux → OpenWrt。已多次验证。
- **P3 sysupgrade 真刷机 ✅**（`ops/logs/sysupgrade_boot.log`）：
  - SSH 快路径上传固件（`cat > /tmp/fw.bin`，md5 `5adf5caa…` 一致）→ `sysupgrade -n /tmp/fw.bin`
  - `upgrade: Rebooting system...` → 真硬件重启 → U-Boot → `Mounted root (squashfs) on 31:7`（**rootfs 没写坏，无 "no squashfs found" 循环**）→ procd init → 4 LAN 全 up
  - 彻底解决历史"sysupgrade 写坏 rootfs 无限重启"问题（根因：旧的 raw-MTD 布局被错误当 UBI 处理；已改为 `tar xOf | mtd write` 注入 + 正确 U-Boot 槽位）

### 网络 DHCP 根因修复（用户指出：不能用静态 IP 掩盖问题）
- **真正的根因**（`ifstatus lan` 显示 `INVALID_NETMASK`）：
  1. `network.lan` 用 `ipaddr`+`netmask` 分开写 → netifd 报 INVALID_NETMASK，switch.1 拿不到 IP
  2. `dhcp.lan` 写死 `dhcpv4 disabled` → DHCP 服务器没开 → PC 落到 169.254 APIPA
- **修复**：`files/etc/config/network` 改 CIDR `list ipaddr '192.168.5.1/24'`；`files/etc/config/dhcp` 改 `ignore 0 / dhcpv4 server`；`99-init` 不再写 netmask
- **验证**：PC 以太网口 DHCP 自动获取 192.168.5.172，ping 设备 1ms 零丢包（**无需静态 IP**）。已随 sysupgrade 固化进新固件并复验。

### SSH 快路径打通
- dropbear 密码认证在此 musl 上反复失败（crypt hash 不兼容）→ 改用**公钥认证**：`setup_ssh_key.py` 通过串口部署 RSA 公钥，`SSH_KEY_AUTH SUCCESS`
- `sysupgrade_ssh.py` 已支持密钥认证；公钥固化到 `files/etc/dropbear/authorized_keys`（sysupgrade -n 后需重新部署，因 -n 清空 overlay）
- sysupgrade 全流程耗时仅约 1 分钟（SSH 流式传输 vs 串口 YMODEM 20 分钟）

### 待验证（P4）
- USB 4G 棒上网、LED 灯、复位键
- jffs2 overlay tmpfs（配置持久化）——注意 sysupgrade -n 会清空配置，属预期

---

## ✅ 里程碑：4 个 LAN 口全部修复（2026-12-16 14:05）

### 根因与修复（board 实机 boot8 验证）
- **根因 1 — PHY 地址上限**：upstream 新 DSA 驱动 `RTL960X_PHYADDRMAX=3`，但 PT952G 有 4 个 PHY（addr 1~4），PHY4 被 MDIO 读回调 `-EINVAL` 拒绝 → MDIO 总线注册 `-EIO`(-5)。黄金版旧 DSA 是 `=4`。
  - 修复：`836-net-dsa-rtl960x-pt952g-phy4-and-port4.patch` 把 `PHYADDRMAX` 改回 4。
- **根因 2 — port4 千兆口 phylink**：新 DSA `get_caps` 只 `case 0 ... 3`，port4(lan1) 报 `empty supported_interfaces`(-22)，lan1 接口不创建。
  - 修复：同补丁把 `case 0 ... 3` 改 `case 0 ... 4`。
- **根因 3 — L2 表 FDB -ENOSPC**：`otto_table` 消费者用 switch0 syscon regmap，SWAP_IO_SPACE 下字节序反了 → L2 表命令写错。`832` 只补偿了 DSA 自身，没补偿 syscon。
  - 修复：board DTS 加回 `&switch0 { big-endian; }`（此前撤销是因为当时 SWAP 未启用；827 修好后重建已恢复 SWAP，加 big-endian 不再破坏 SPI）。
- **实机结果（boot_openwrt8_port4big.log）**：lan1~lan4 全部 PHY 注册成功、全部 `Link is Up 1Gbps`、全部进入 forwarding；FDB -ENOSPC 消失；kernel md5 `d801081a…`，root `0d930a87…`。
- 3 处修复都已固化到仓库补丁 + `apply_all.sh`；已全量重编并刷入 bank B（trial boot env：sw_commit=0 / sw_tryactive=1）。

### 遗留（网络连通性最后一环）
- 设备 `switch.1` 手动配 `192.168.5.1/24` 后接口 UP，但 netifd 未自动配 IP（overlay 是 tmpfs，配置未持久化）。
- **PC 侧接设备的"以太网 4"（Realtek USB GbE）IP 变成 169.254.64.33（APIPA），192.168.5.2 丢失** → PC ping 不通设备。改静态 IP 需管理员权限，当前工具受限，需用户配合。

---

## ✅ 里程碑：OpenWrt 启动成功 + reboot 真硬件重启验证通过（2026-12-16 13:15）

### 状态
- **OpenWrt 已启动**：`OpenWrt SNAPSHOT r0-58b362c`，串口 root shell（无密码）可用
  - `spi-nand spi0.0: ESMT SPI NAND was found.`（256MiB / 128KiB block / 2048 page / 64 OOB）→ 831 补丁生效
  - `VFS: Mounted root (squashfs) on 31:7` → procd init 正常
  - 内核：`8cf78ece…`（build7，含 827 SWAP + 831 ESMT ID + 832 DSA 大端 regmap）
- **reboot 真硬件重启 ✅**：`procd: - reboot -` → 直接硬复位回 U-Boot → 重新引导 Linux 6.18.67 → 回到 OpenWrt
  - 无 `Reboot failed -- System halted`；uptime 重置为 2min（`ops/logs/boot_openwrt6_reboot.log`）
  - watchdog 路径：`/dev/watchdog0` 存在，procd watchdog 在喂；restart handler 用 SOC mode
- **trial boot 回退保护已生效**：
  - 刷机 env 改为 `sw_commit=0 / sw_tryactive=1`（U-Boot boot_by_tryactive 会启看门狗再引导 bank B）
  - OpenWrt `/etc/init.d/pt952g-bootenv` 每次启动成功把 `sw_tryactive` 置回 1（已实测 `fw_printenv` = 0/1）
  - 失败 → 看门狗/restart 复位 → U-Boot `boot_by_commit` → `sw_commit=0` → **自动回原厂 bank A**，无需断电
  - 新增 `files/etc/fw_env.config`（mtd1/mtd2，env 0x4000，扇区 0x20000）+ `/etc/config/ubootenv`
- **设备当前**：OpenWrt 运行中（串口 shell）

### 待解决（下一步）
- ⚠️ **DSA 交换机 probe 仍 -5**：`unable to register MDIO bus ...:user_mii`（`eth0` 在但没 IP、无 lan 口）
  - 已排除：DSA 自身 regmap 字节序（832 补丁已在；switch0 syscon 改大端会破坏 SPI，已撤）
  - 疑似 PHY MDIO 读失败（`rtl960x_phy_ocp_read` poll busy?）但 dmesg 无 "failed to read PHY" 打印，待继续定位
- ⚠️ overlay 是 tmpfs：`jffs2 not ready yet, using temporary tmpfs overlay`，`jffs2 ... error -77`；需 ext4 overlay（fstools 100 patch 在，缺 ext4 初始化流程/镜像）
- 待验：4 LAN、USB 4G 棒上网、LED、按键、sysupgrade

---

## 🟠 实机启动排障：SWAP_IO_SPACE → NAND 芯片 ID → syscon 字节序（2026-12-16 11:30）

### 启动失败序列（固件已刷入 bank B，k1=mtd6，root=mtd7）
| 内核 md5 | 启动结果 | 根因/处理 |
|---|---|---|
| `6a7ca565…`（首版，无 SWAP） | `spi-nand probe -145` | 827 补丁 fuzz 打到了 RALINK 块 → `CONFIG_SWAP_IO_SPACE` 未启用 → regmap BIG 端序反 |
| `f03a5f5c…`（SWAP 修好） | `spi-nand unknown raw ID c80a7f7f7f` → `-122` | 芯片是 **ESMT F50L2G41LB**（原厂日志 `C80A/Mode0 1x256MB`），主线 `esmt.c` 表无 `0x0a` 条目 |
| `c413f23a…`（加 ESMT 表 + DTS switch0 big-endian） | `spi-nand probe -145`（首次操作超时），switch 仍 `-5` | 待验证：syscon big-endian 让 pinctrl-rtl9607c 真正写 SPI pinmux（`IO_MODE_SPI`）→ 反而 SPI 首次访问超时；已撤销 DTS big-endian，改为给 DSA 驱动单独加大端 regmap 补丁（832） |

### 新增补丁
- `831-mtd-spinand-esmt-add-F50L2G41LB.patch`：往 `drivers/mtd/nand/spi/esmt.c` 的 `esmt_c8_spinand_table` 加 `F50L2G41LB`（ID `0x0a 0x7f 0x7f 0x7f`，method OPCODE_ADDR，2048 页 / 64 OOB / 2048 块 / 40 坏块）
- `832-net-dsa-rtl960x-big-endian-regmap.patch`：`drivers/net/dsa/rtl960x/rtl960x_dsa.c` 弃用 `syscon_node_to_regmap()`，改 `devm_platform_ioremap_resource` + 自建 `REGMAP_ENDIAN_BIG` regmap（与黄金版旧 DSA 驱动做法一致）
- `apply_all.sh`：内核补丁改为通配 `rtl960x/patches/kernel-6.18/*.patch` 全部复制到 `generic/hack-6.18/`；删除仓库里残留的 `phy-rtk-pcie.c` 实验文件

### 操作记录
- 原厂→OpenWrt 刷机走 `flash_stock_to_openwrt.ps1`（串口 + HTTP wget + `flash_erase` + `cat` + md5 校验 + `nv setenv sw_commit 1 / sw_tryactive 2`）
- 内核 panic 后需断电重启 + U-Boot 抢提示符：`uboot_boot_stock.ps1`（`setenv sw_commit 0; saveenv; reset` 回原厂 bank A）
- 抓 U-Boot 必须在断电前启动脚本监听（U-Boot 窗口仅 1–2 秒）
- 日志：`ops/logs/boot_openwrt1.log`（-145）/`boot_openwrt2.log`（unknown raw ID）/`boot_openwrt3.log`（-145）/`boot_stock_again.log`

---

## 🟢 切回本地 WSL 编译 + 刷机原则 + 刷机脚本重建（2026-12-16 09:40）

> 用户：本地重装了 WSL → 改用本地编译；并补充刷机原则：**reboot 修好前提下优先 SSH/sysupgrade 刷写（快），串口是保底**；优先修 reboot 再 sysupgrade；重建刷机脚本 + 编译固件。

### 本地编译进展（WSL Ubuntu-D，/srv/openwrt）
- **target/linux 编译根因已找到并修复**：`apply_all.sh` 删了 `phy-rtk-pcie.c`/`pcie-realtek.c`（放弃WiFi），但 config 里 `CONFIG_PCIE_REALTEK=y` / `CONFIG_PHY_RTK_PCIEPHY=y` 仍开着 → `No rule to make target 'drivers/phy/realtek/phy-rtk-pcie.o'`。**修复**：apply_all.sh 加 `disable_cfg()` 把这两个符号设为 not set（并在 /srv/openwrt 直接生效）。`make target/linux/compile` 通过（EXIT=0）。
- 全量 `make -j14` 第一次失败在 `package/install`：WSL 继承 Windows PATH（带相对路径 `Files/WorkBuddy/...`）→ `find -execdir` 报 insecure。**修复**：`env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14`（文档旧教训，必须清洗 PATH）。重跑中。
- 实验残留（之前排查时留下，保持不变）：4 个 upstream watchdog 补丁被移到 `/srv/disabled-patches`（因为 files-6.18 overlay 的 watchdog.c 已是打了补丁的版本，再打补丁会冲突）；`rtl960x_dsa.c` 用仓库 overlay 的黄金版（1475 行，含 4 口 LAN 修复）。

### 刷机原则（用户确认）
1. **只写银行 B**（k1=mtd6、rootfs=mtd7），**绝不动银行 A**（k0=mtd4、r0=mtd5 原厂）—— 出问题断电即回原厂
2. 刷机前先全量备份（`ops/backup/stock-20261216/`，已验证）
3. **reboot 修好后：优先走 SSH/sysupgrade 刷写（快）**；串口/原厂系统是保底
4. **先修/验 reboot，再验 sysupgrade**（reboot 是快路径的前提）
5. 当前设备是原厂固件在线（串口 CUAdmin/CUAdmin）→ 首次刷 OpenWrt 走：串口 + HTTP(wget) 下载 → `flash_erase /dev/mtdN 0 0` + `cat fw > /dev/mtdN` → `nv setenv sw_commit 1` / `sw_tryactive 2` → 断电/reboot 进 OpenWrt
6. 在 OpenWrt 里：**不用 `reboot -f` 热重启**（会卡死 SPL）——直到 reboot 修复验证通过

### 刷机脚本（重建于 ops/scripts/）
| 脚本 | 用途 |
|---|---|
| `split_sysupgrade.py` | 从 sysupgrade.bin(tar) 拆出 `kernel.bin`(→mtd6) + `root.bin`(→mtd7)，输出 md5 |
| `flash_stock_to_openwrt.ps1` | **首次刷机**：原厂 3.18 → OpenWrt。起 HTTP 服务 + 串口登录 + wget + flash_erase + cat 写 mtd6/mtd7 + md5 校验 + `nv setenv` 槽位（`-Reboot` 可选） |
| `sysupgrade_ssh.py` | **快路径**（OpenWrt 下首选）：paramiko SSH，`cat > /tmp/fw.bin` 上传（dropbear 无 sftp）+ md5 校验 + `sysupgrade -n` + 等设备回来 |
| `probe_nv.ps1` / `serial_*.ps1` | 串口探测/调试辅助 |

---

## 🔴 编译失败追踪（2026-12-16 08:50 更新）

- **run #18/#19/#20**：Build exit 2。错误在 `tools/*`（host 工具）阶段 → cache 污染。
- **run #21（1e7d5a8，全新无缓存编译）**：Build 跑了 31 分钟仍失败，错误变为 **`target/linux failed to build`**（走得更深，暴露真正错误）。全新编译证明不是 cache 问题。
- **根因推断**：apply_all.sh 用完整 326 行 `config-6.18` **替换**上游 target config，该快照来自旧内核，含失效符号 → target/linux 编译失败。
- **修复（run #22，09165d5）**：config 改为**增量追加**方式——保留上游 config 为基础，只 append 黄金版必需的 delta 符号（EXT4/JBD2/MBCACHE/CRC16、OTTO_WDT/WATCHDOG_CORE、LEDS_GPIO/KEYBOARD_GPIO/INPUT_EVDEV/DEVMEM）。Build 加 `V=s` 输出详细编译命令。错误提取改为优先抓 `error:`/undefined/No such file。
- 待 run #22 结果。若仍失败，V=s 日志应能给出确切错误行。

---

## 🔴 编译失败追踪（2026-12-16 04:15，已被上面更新取代）

- **run #18（5ea329c）失败**：Build exit 2。
- **run #19（25ae007，简化 LED DTS + 去 PATH 覆盖）仍失败**：Build exit 2（20:06→20:20）。**证明 LED DTS 和 PATH 不是根因**。
- **根因分析（确定）**：#17（caf8a56，**成功**）的旧 build.yml **只 overlay DTS+device.mk+config.seed，不打任何 files-6.18 驱动/内核补丁/不替换 config-6.18**。#18/#19 用新 apply_all.sh overlay 全套 → 编译失败。**问题出在 overlay 的驱动/补丁/config 之一**。
- **run #20（e05077d）已触发**：改 build.yml 把编译错误行输出为 `::error::` annotation + 上传 `pt952g-build-error-digest` artifact，下次失败可拿到确切错误行。
- 待 run #20 结果定位后精修。

**备份补记**：mtd8(osgi 48M) 备份成功 md5=`1ab78c0c7843caa9859034b06937894e`（与原厂一致）。mtd9(app 128M) 两次 tftp 传均未生成文件，放弃——纯数据分区，不影响刷机恢复。最终备份 8/9 分区，清单 `ops/backup/stock-20261216/md5-summary.txt`。

---

## 🔴 编译失败与修复（2026-12-16 04:00，已被上面更新取代）

- **run #18（5ea329c，新补丁版）失败**：Build 步骤 `exit code 2`，编译 21 分钟后失败（19:00→19:21）。补丁应用/defconfig/download 全部成功，问题在编译阶段。
- **对照**：run #17（caf8a56，旧 build.yml 无新补丁）**成功**（27分钟）→ 确认是新改动引入。
- **可疑改动**：① DTS 的 LED 节点用了 `function`/`color`/`function-enumerator` + `#include <dt-bindings/leds/common.h>`（该头文件在 realtek target 路径未验证）；② build.yml 的 Build 步骤设了 PATH 覆盖（可能移除 staging_dir/host/bin）。
- **修复**：① LED 节点改为最兼容写法（只用 label + gpios + default-state），去掉 common.h include；② 去掉 Build 步骤的 PATH 覆盖；③ build.yml 加失败时输出 build log 最后 60 行 + error 行到日志，便于下次定位。
- 待重新推送编译验证。

---

## 📁 项目目录与运维约定（2026-12-16 03:20，用户明确）

> **用户要求：本光猫所有操作产生的文件都放在 `pt952g-openwrt` 文件夹下，且文档/操作/文件三者要对得上。**

**目录结构（新增 `ops/`）**：
| 路径 | 用途 |
|---|---|
| `ops/scripts/` | 所有运维脚本（备份、登录、tftp、刷机、验证） |
| `ops/backup/stock-20261216/` | 全量原厂备份（mtd1~mtd9 分区镜像 + md5） |
| `ops/logs/` | 所有操作日志（backup.log 等） |
| `rtl960x/patch_scripts/` | 编译期补丁脚本（apply_all.sh / inject_sysupgrade.py） |

**每次操作规范**：脚本放 `ops/scripts/`、日志放 `ops/logs/`、备份放 `ops/backup/`；操作完立即更新本台账，保证文档记录的路径与实际文件一致。

**当前优先级（用户 2026-12-16 03:13 重排）**：
1. **P1 全量备份**（✅ 主体完成 03:56）——刷机前保险，备份当前原厂所有 mtd 分区
2. **P2 编译完成后先验证 reboot 真重启 + sysupgrade 真刷机**——用户最在意的稳定性
3. **P3 再验证其他**——USB 上网 / 4 LAN / LED / 按键

**P1 备份结果（2026-12-16 03:56，已校验）**：
| 分区 | 大小 | md5 | 校验 |
|---|---|---|---|
| mtd1 env | 128K | f48b48ab6a14faea7ba461f6bfc17661 | ✅ 设备/PC 一致 |
| mtd2 env2 | 128K | 27e7fa7491a8dff4cd4975dd4652f9b2 | ✅ |
| mtd3 config | 11M | 10234c1d9517ee6f5caf570e3bcb5479 | ✅ |
| mtd4 k0 | 8M | 11c0f34640f130e83f5e4a79ed4d4fb6 | ✅ 原厂内核 |
| mtd5 r0 | 24M | 3d6ea1666d610b39e9f394ff08be85b8 | ✅ 原厂 rootfs |
| mtd6 k1 | 8M | 11c0f34640f130e83f5e4a79ed4d4fb6 | ✅ |
| mtd7 r1 | 24M | 3d6ea1666d610b39e9f394ff08be85b8 | ✅ |
- 清单：`ops/backup/stock-20261216/md5-summary.txt`
- mtd4-7 md5 与昨天还原时写入的原厂值完全一致 → 当前设备是干净原厂双 bank
- mtd8(osgi)/mtd9(app) 数据分区备份中（只读、从未改动，优先级低）
- 注意：mtd0(boot) Linux 下读不出（NAND 裸区 ECC ERROR），从未被 OpenWrt 刷写，无需备份；如需可在 U-Boot 下 `spi_nand read.raw`

**备份方法（已验证可靠）**：原厂 busybox tftp 是交互式的，`tftp -p -l` 参数形式会卡进 `tftp>` 提示符。正确做法：
```
# 设备上
cat /dev/mtdN > /tmp/mtdN.bin
printf 'connect 192.168.5.2\nbinary\nput /tmp/mtdN.bin mtdN.bin\nquit' | tftp
md5sum /dev/mtdN    # 与 PC 侧 Get-FileHash 对比校验
```
PC 侧跑 `ops/scripts/tftp_recv_server.py`（UDP 69，接收 PUT）。设备 br0=192.168.5.1，PC=192.168.5.2。登录原厂：`CUAdmin/CUAdmin`；串口有 `drop_vm_cache`/`Unknown host` 循环刷屏，登录前先连发 Ctrl-C 打断。

---

## 🟢 新方案：GitHub Actions 云端编译精简版（2026-12-16 02:50）

> 用户新需求：不本机编译，走 GitHub Actions；功能集 = USB 随身 WiFi 上网 + 4 LAN 路由 + LED + 原厂按键；**放弃板载 WiFi**；修好 sysupgrade；reboot 要真重启。

**本轮代码变更（全部已落地，待 Actions 编译验证）**：
| 文件 | 变更 |
|---|---|
| `.github/workflows/build.yml` | 重写：拉 OpenWrt → `apply_all.sh` 打全套补丁 → 编译 → artifact。加编译后校验（sysupgrade 注入/WDT config 必须存在）。去 WiFi。 |
| `rtl960x/patch_scripts/apply_all.sh`（新） | 一次性应用：DTS/device.mk/config.seed、files-6.18 驱动覆盖、内核 827/828/830 patch、config-6.18 替换、fstools ext4 patch、sysupgrade 注入、rootfs files 覆盖。删除失败的 PCIe 驱动。 |
| `rtl960x/patch_scripts/inject_sysupgrade.py`（新） | **sysupgrade 核心修复**：PT952G 是 raw-MTD（k1/rootfs 独立分区，非 UBI），注入 `pt952g_do_upgrade()` 用 `tar xOf | mtd write k1/rootfs` + `fw_setenv sw_commit=0/sw_tryactive=1`，替代错误的 `nand_do_upgrade`。已本地测试注入逻辑正确。 |
| 删除 `900-sysupgrade.patch` / `835-wdt.patch` | 旧 900 补丁路径带 `srv/openwrt/` 前缀从未生效；835 修复已内嵌在 files 的 watchdog.c，双重改同一文件会冲突。 |
| `rtl960x/rtl9603_yhtc_pt952g.dts` | 去 PCIe/WiFi（pcie0/pcie1 disabled）；bootargs 加 `reboot=cold`；加 gpio-leds（power + LAN1-4，映射基于 pinctrl 源码推断，需实机验证）；保留 GPIO 复位键。 |
| `files-6.18/.../realtek_otto_wdt.c` | `disable_irq`→`disable_irq_nosync`（restart 原子上下文）；保留 SOC reset + REGMAP_ENDIAN_BIG。上游 watchdog@3260 节点已 enable + reset-mode=soc，配合 reboot=cold 实现真硬件复位。 |
| `device.mk` | DEVICE_PACKAGES 加 `kmod-ledtrig-netdev/usbdev/timer`、`uboot-envtools`（sysupgrade 的 fw_setenv 需要）。 |
| `files/etc/uci-defaults/{97-wwan,98-leds,99-init}`、`files/etc/hotplug.d/usb/10-wwan`（新/改） | 重建丢失的 WWAN 脚本（RNDIS 3 秒 open 修复：hotplug 自动 ifup）、LED netdev trigger、精简 LAN/DHCP 初始化。 |

**待验证**：Actions 云端编译是否通过；LED 引脚↔面板灯映射需实机确认。

---

## 📥 后续：文件取回 + 黄金版重建可行性评估（2026-12-16 02:42）

- **文件取回**：清空回收站后，从 GitHub `a46b806` 重新克隆回 `D:\project\laipu\pt952g-openwrt`（53 文件、14 文档齐全）。`_backup`/`_build`/`_deploy` 不在 git 里，不可取回。
- **黄金版定义**：第30版 = commit `0be9632`（2026-12-15 03:33，"上网棒零掉线、自动拿租约"）。最终归档 `a46b806` 混入了失败的 PCIe/WiFi 实验补丁。
- **第30版 vs HEAD 差异**：HEAD 多用 1182 行失败实验——`phy-rtk-pcie.c`、`realtek_otto_wdt.c`、`835-wdt-reboot-fix.patch`、DTS 里 `pcie0=okay` + gen1x1、DSA +4 行。黄金版可从 `0be9632` 精确 checkout 重建。
- **重建可行性**：编译材料（config-6.18/DTS/device.mk/全部驱动/补丁/openwrt.config）在 git 里齐全；编译环境文档 `pt952g-build-env.md` 完整记录了从零 8 步。**但 WSL 已卸载、`_deploy` 搭建脚本（wsl-setup/bootstrap/run8 等，从未进 git）已随删除丢失且回收站清空**，需按文档重写脚本 + 重装 WSL + 重拉 OpenWrt 源码（约 11G 下载 + 半小时以上全量编译）。**可行，但工作量大**。

---

## 🔴 项目终止 / 设备已还原原厂（2026-12-16 01:35）—— 最终结论

> **用户决定：放弃 OpenWrt 适配，设备全部还原原厂。** 这是本项目的最终状态，以下所有 OpenWrt 相关工作均为历史归档。

**决策背景**：用户在评估了两条路径后明确表示——"原厂的核心价值是路由/WiFi/各种功能都能稳定使用，OpenWrt 的问题是都不太稳定，就连重启都会导致宕机，让我失去信心"，并要求"放弃适配 OpenWrt，将设备全部还原到原厂吧"。

**关键事实链（实证，非猜测）**：
1. 路径 X（原厂 + 注入 usbnet 模块）不可行：原厂 3.18.24 内核无 usbnet/rndis/cdc_ether 驱动；无编译头文件/符号 CRC（无 config.gz、autoconf.h、Module.symvers）；3.18 源码仓库被 DMCA 下架，全网不可得。
2. 路径"适配 3.18 的 OpenWrt"不存在：OpenWrt 用 3.18 的是 Chaos Calmer 15.05（无 RTL9607C 支持）；支持 RTL9607C 的是 6.12/6.18（无 3.18）——两条线时间上错开。
3. 调研同设备/同芯片：全网无 PT952G 的 OpenWrt 适配；上游 RTL9607C 只支持 3 台设备且 WiFi 普遍未支持；社区 2025 年才开始适配，仍早期。

**还原执行（2026-12-16 01:30-01:35，全部在线 SSH 完成，无需串口）**：
- 诊断：k0/mtd4、r0/mtd5 md5 与原厂一致（从未被改）；env/mtd1、env2/mtd2、k1/mtd6、r1/mtd7 被 OpenWrt 改。
- 当前 OpenWrt 跑在 initramfs（cmdline 无 root=、overlay 在 /tmp/root），写 mtd 不影响运行系统。
- 用 `mtd write <file> <label>`（label 名如 u-boot-env/k1/rootfs，非 mtdN）写回 4 个分区，md5 全部校验一致。
- reboot 后串口确认原厂 3.18.24 / luna SDK V3.1.0 正常启动，br0/VoIP/OSGi/inetd/login 就绪；ping 1ms、HTTP80=302、串口 `Password:` 提示符。

**同步更新的文档**：README.md（顶部终止状态块）、本台账（顶部最终结论）。此前 WiFi/LED/完整计划/LAN 方案等专项文档保留为历史归档。

---

## ★★ 历史目标澄清（2026-12-16 00:55，已被上面最终结论取代）
> "我们的最终目标是，在原厂固件的基础上，设备的 USB 能够连随身 WiFi 进行上网，原厂的固件的那些功能都要。"

**即：以原厂固件为主体（LAN/WiFi/LED/GPON 全部保留），只补 USB 随身 WiFi 上网能力。**
这不是"OpenWrt 复刻原厂"，而是"原厂 + USB WAN"。此前几十轮在 OpenWrt 上折腾 PCIe WiFi 修复的方向与此不符，应停止。

**关键技术现实（已实锤）**：
- 原厂内核 3.18.24 **没有 usbnet/rndis/cdc_ether/cdc_ncm 任何驱动**（rootfs 模块列表 + stockboot.log 只有 usb-storage/uas 为证）。
- 原厂内核是闭源/无 SDK（GPL 源码曾被下架），无法像 OpenWrt 那样重新配置编译加模块。
- 因此"原厂 + USB WAN"的路径只有两条：
  - **路径 X（给原厂内核注入 usbnet 模块）**：需原厂 3.18 内核源码 + 匹配 toolchain 编译 rndis_host/cdc_ether 的 .ko，再塞进原厂 rootfs 并 modprobe。可行性取决于能否拿到可编译的原厂 3.18 内核源码/头文件（当前 `/tmp/stock.vmlinux` 是 raw 非 ELF，无符号）。**未验证，难度高**。
  - **路径 Y（回到 OpenWrt，把原厂体验补齐）**：OpenWrt 侧 USB WAN 早已打通（第 30 版，随身 WiFi 自动拿 IP），LAN 也通，缺的只是板载 WiFi AP 和 LED。板载 WiFi 冷启动可用（`link=0x11`/wlan2），软重启掉链可记录为已知限制（需 WiFi 时冷启动）。**这是当前最接近"日常可用"的路径**。

**待用户决策**：走 X（原为本 + 注入驱动，风险高）还是 Y（OpenWrt + 补体验，已有基础）。

---

> 建立：2026-12-15 21:20
> **用户指示（2026-12-16 00:50，最高优先级）**："直接参考原厂是怎么做的，不要一直猜，原厂都没问题，我们要做的只是基于原厂进行适配 OpenWrt，能够日常使用就行。"
> **→ 工作原则**：任何驱动改动必须有原厂 3.18 内核 / 原厂二进制 / 实测寄存器为依据，禁止凭猜测改时序参数。优先复刻原厂序列，目标是"日常可用"，不追求完美根治而反复折腾硬件。
> 目的：落实"**每次做了变更，所有相关文档必须同步更新**"的要求。任何代码/配置/固件变更后，先更新本台账，再更新对应专项文档，最后回复用户。

---

## 一、规则（每次变更必做）

1. **改代码/配置/固件 → 更新台账**：在下方"变更记录"追加一行，写清变更内容、涉及文件、同步更新了哪些文档。
2. **同步更新专项文档**：按下表"变更类型 → 必改文档"清单，逐一更新，不留过期结论。
3. **清理过期结论**：旧状态不要直接删除，改为"历史状态"或加时间戳标注，避免误导（本项目的经验：过期结论曾导致多次走弯路，如"WiFi 挂 USB"、"LAN 不通"、"reboot 必死"）。
4. **回复用户时列出**：本次改了哪些代码、更新了哪些文档。

### 变更类型 → 必改文档对照表

| 变更类型 | 必改文档 |
|---|---|
| PCIe / WiFi / 无线配置 | `PT952G-WiFi适配方案.md`、`README.md`、本台账 |
| LAN / DSA / 交换机 / GMAC | `PT952G-LAN攻关方案.md`、`README.md`、本台账 |
| LED / pinmux / /dev/mem | `PT952G-LED驱动方案.md`、`README.md`、本台账 |
| 内核 config / 补丁 / 编译流程 | `pt952g-build-env.md`、`README.md`、本台账 |
| 编译产物 / 固件版本 | `README.md`（顶部状态块）、本台账 |
| 涉及多个子系统 | `PT952G-完整适配计划.md` 也要更新（含"实际完成记录"章节） |

---

## 二、变更记录（最新在上）

### 2026-12-16 00:25 — 关键恶化：冷启动也失败，WiFi 芯片疑锁死

- 回退到稳定版驱动（retry 10 次，无 phy_init）+ proc 调试后，00:19 断电冷启动**仍然 link=03**（try 0-9 全失败）。即回退软件也无法恢复——硬件状态变了。
- 读寄存器（当前失败态）：`hostcfg 0x728=004abc43`（LTSSM=03 POLLING）、`0x000=819610ec`、`pcie_misc 0x504=41bf0000`、`PHY 0x008=00000081`。对比软重启失败态 `0x728=00cfb600`、`0x504=41bf2000`——都卡在 link down。
- **判断**：PCIe 链路卡在 POLLING（发 Polling 收不到对端响应），强烈指向 **RTL8192ER endpoint 芯片锁死**，反复 PCIe reset + 短时断电可能让它进入坏状态。
- GPIO sysfs 被驱动占用无法手动复位；`/proc/usbpoke` 可用但未验证 GPIO 地址。
- 已试：仅加长 WiFi reset GPIO（assert 20→500ms / deassert 100→2000ms），其余不动 → **仍 link=03，10 次 try 全失败**。软件层面所有手段（early phy_init / IP reset / 加长 reset / 回退稳定版）全部无效。
- **结论**：RTL8192ER endpoint 已锁死（冷启动、软重启都 link=03，卡 POLLING）。疑似某次 PCIe hot reset 中途断电导致芯片进入持久坏态。唯一恢复手段：**长时间断电（≥60 秒）让芯片彻底放电**。若无效则为硬件损坏。
- 当前 k1 = `uImage-longreset`（含加长 reset + proc 调试），已刷入。长时间断电恢复后若 link=0x11，需评估是否回退 reset 延时。

---

### 2026-12-16 00:05 — 根治实验失败并回退，转数据驱动诊断

**实验过程**（均在 Linux 侧秒级刷内核迭代）：
1. early phy_init（try 0 失败立即 phy_init）→ `ret=0` 不挂死，但 link=00
2. + IP reset after phy_init → 仍 link=00
3. + 加长 WiFi reset（assert 100ms / deassert 1500ms / poll 3s）→ 仍 link=00
4. **关键恶化：00:02 断电冷启动也失败了（link=00）**——说明实验补丁破坏了原本 try 0 就 link=0x11 的冷启动路径。

**回退**：用 `pcie-realtek.c.before_earlyphy`（干净稳定版）恢复，重新加 `/proc/pciedbg` 调试接口（proc_ops 正确版）。编译中。目标：恢复冷启动 link=0x11 + 保留寄存器 dump 能力做冷热对比。

**已抓到的软重启失败态寄存器**（`/proc/pciedbg`，存 `reg_softfail.txt`）：
```
hostcfg 0x000=819610ec  0x728(link)=00cfb600  0x1008=00000081  0x80c=000001ff
PHY 0x000=00000030  0x008=00000081
pcie_misc 0x504=41bf2000
```
待冷启动成功态对比。

**教训**：early phy_init 虽不挂死，但会破坏冷启动。根治方向需基于冷热寄存器差异，不能盲目改 PHY 时序。

---

### 2026-12-15 23:20 — 根治突破：early phy_init 不挂死 + Linux 侧秒级刷机

**重大进展**：
1. **Linux 侧可直接 `mtd write` 刷内核**：`/dev/mtd6`(k1) 可写，`mtd write /tmp/uImage k1` 秒级完成（比串口 25 分钟快得多）。注意：误执行 `mtd erase k1` 会擦掉内核，必须立即写回（已用 `uImage-new` 恢复，magic 27051956 正确）。
2. **刷新根因判断**：之前"phy_init 挂死"是误判。新内核把 `phy_init()` 放在 **try 0 失败后立即调用**（probe 上下文），实测 `early phy_init ret=0` 成功、系统不挂死（SSH 通）。挂死是旧 fallback 放在 10 次 retry 之后导致的时序问题。
3. **但仍未 link up**：phy_init 后 link 从 03 变 00（PHY 被复位到 DETECT 态），`0x1008` trigger 后仍不训练。判断是 phy_init 内部复位了 PHY 后缺少 IP reset pulse（原厂顺序：IP reset → PHY init → trigger）。已加 IP reset after phy_init 补丁，编译验证中。

**当前 pcie 驱动状态**（`pcie-realtek.c`）：
- retry 从 10 次减到 4 次（避免脏 PHY 上反复 toggle 死锁）
- try 0 失败后立即 `phy_init()` + IP reset pulse（待验证）
- 冷启动 try 0 就 link up，不受影响

**刷机方式固化**：内核更新 = 编译 → `cat uImage | ssh "cat >/tmp/x"` → `mtd write /tmp/x k1` → `reboot -f`（SSH），全程几分钟。rootfs 不用动（配置已固化在 uci-defaults）。

**LED 诊断结论**：`/dev/mem` 读 MMIO 物理地址（0x18023000）报 `Bad address`——用户态无法访问，即使 DEVMEM=y。LED 寄存器 dump 必须写 builtin 内核驱动经 sysfs，待 PCIe 根治后处理。

**同步文档**：✅ 本台账

---

### 2026-12-15 21:55 — 修复 sysupgrade 刷坏的 rootfs（串口重刷）

**背景**：断电重启后设备循环重启（40 秒 3 次），内核报 `mtdsplit: no squashfs found in "rootfs"`。根因：21:42 的 `sysupgrade` 把固件当 UBI 处理（日志 "Volume ID 1 ... rootfs_data"），只写了 k1 两次，**没正确写 mtd7 rootfs**，导致 squashfs magic 丢失。确认不是供电问题（用户确认供电正常）。

**修复**：从 21:41 的 `sysupgrade-stable.bin` 提取 kernel（5,068,703B）+ root（4,325,380B，magic `hsqs` 正确），用 `flash3.ps1 -ColdBoot` 串口 YMODEM 分别重刷：
- kernel → `0x2b80000`（k1，8MB）
- rootfs → `0x3380000`（rootfs，24MB）
- 21:55:45 抢到 U-Boot 开始传输；22:16:36 **kernel 刷完且 crc 校验一致（51629d22）**；22:36:20 **rootfs 刷完且 crc 校验一致（3a2a6f30）**；`ALL DONE`（22:36）。刷机数据层面完全成功。
- 但刷完后启动异常：22:46 重新上电后抓到一次内核日志跑到 51.9 秒（lan3 forwarding，rootfs 修复成功无 "no squashfs"），随即又回 preloader；之后 22:52 起设备彻底静默——180 秒 spam 串口 0 字节、ping 100% 丢包、ARP 无条目，完全离线。
- **根因新发现（22:55）**：原厂 U-Boot env 有启动看门狗回退机制 `boot_by_tryactive`：`sw_tryactive != 2` 时会 `run en_wdt`（`mw b8003268 e7c00000` 启动 watchdog），原厂系统有服务喂狗，OpenWrt 没有 → 每 ~50 秒 watchdog 超时重启。已写 `fix_wdt_simple.ps1` 想抢 U-Boot 设 `sw_tryactive=2`（走 boot_by_commit 不启 watchdog），但设备已彻底离线无法抢。待重新上电后重试。
- 关键 env：`sw_active=0`、`sw_commit=0`、`sw_tryactive=2`（当前备份值，但可能运行时被改成 0/1）、`en_wdt=mw b8003268 e7c00000`。

**重要教训**：**这个板子不要用 sysupgrade！** `platform_do_upgrade` 对 `yhtc,pt952g` 虽设置 `CI_KERNPART=k1`/`CI_ROOTPART=rootfs`，但 `nand_do_upgrade` 走了 UBI 路径写坏 rootfs。刷机一律用串口 YMODEM（`flash3.ps1` 分别刷 kernel+rootfs）。

**同步文档**：✅ 本台账、✅ `README.md`（刷机章节警示）、✅ `pt952g-install.md`（若涉及）

---

### 2026-12-15 21:50 — U-Boot 层可行性研究（结论：无 PCIe 代码，方向调整）

**用户诉求**：改 U-Boot 层重走 PHY 初始化，根治软重启掉链。

**研究发现**（分析原厂 `mtd0_boot.bin` 786KB + `mtd1.bin` env）：
- U-Boot/Preloader 里**完全没有 PCIe 初始化代码**：搜索 `0x18000504`/`0x18b20000`/`0x41bf0000`/`0x18023010` 等常量全部无命中。
- U-Boot bootcmd 只有 `en_wdt=mw b8003268 e7c00000` + `spi_nand read` + `bootm`，无 PCIe/WiFi 操作。
- 结论：PCIe PHY 初始化 100% 在原厂内核做；"U-Boot 层重走 PHY"= 从零写 PHY 初始化汇编进原厂二进制（无源码），不现实。

**方向调整**：改 watchdog reset mode（补丁 835 当前强制 `OTTO_WDT_MODE_SOC`）→ 实验 `OTTO_WDT_MODE_CPU`，让软重启走更接近冷启动的路径。待设备恢复后实验。

**设备现状**：断电重启后一度抓到 preloader DDR 校准 + 两遍 Linux 启动（link=0x11 成功），但随后串口静默、SSH 拒绝——疑似 DC 供电接触不良导致反复重启/停摆（历史同类问题）。需用户检查供电。

**同步文档**：✅ 本台账、✅ `PT952G-WiFi适配方案.md`（U-Boot 结论章节）

---

### 2026-12-15 21:42 — 紧急回退：phy_init fallback 挂死系统

**背景**：21:18 固件通过 SSH 传输 + `sysupgrade -n` 系统内刷机成功（比串口快得多，1-2ms 通）。但 sysupgrade 后的**软重启**触发了 phy_init fallback，系统**彻底挂死**（串口无输出、SSH 断连、Ctrl-C 无响应）。

**根因**：软重启（watchdog SOC reset）后 PHY 处于中间态，此时在 Linux 里调 `phy_init()` 写 MDIO 寄存器会挂死总线（命中历史死路"probe 阶段访问 PHY 寄存器挂死"）。结论：**软重启掉链无法在 OpenWrt 内核层用 phy_init 安全修复**。

**回退动作**：
- `_deploy/revert_phy_reinit.py` 移除 `pcie-realtek.c` 里的 phy_init fallback 块（size 8880→7750）
- 重新编译：`_build/firmware/sysupgrade-stable.bin`（21:41，9.4MB），保留 WiFi 持久化 + DEVMEM，去掉挂死补丁
- 设备当前卡死，**必须断电冷启动**才能恢复；恢复后需重刷稳定固件

**软重启掉链的正确方向**（待后续）：不能碰 Linux PHY。可选：① 接受"只冷启动"（reboot 后 WiFi 需重新断电）；② 在 U-Boot 层修软重启 PHY 初始化。

**同步更新的文档**：
- ✅ 本台账
- ✅ `docs/PT952G-WiFi适配方案.md`（软重启掉链章节改为"失败回退记录"）
- ✅ `README.md`（顶部状态块 + 死路清单）
- ✅ `docs/PT952G-完整适配计划.md`（状态更新）

**经验**：① IP 通时优先 SSH+sysupgrade 刷机（md5 校验 + 传 /tmp），远快于串口；② dropbear 无 sftp-server，SCP 不可用，改用 `cat fw | ssh "cat > /tmp/fw.bin"`；③ 顶层 `.config` 必须用 `CONFIG_KERNEL_*` 前缀才会转成内核符号。

---

### 2026-12-15 21:20 — 本轮：PCIe 软重启修复 + WiFi 持久化 + DEVMEM + 固件编译

**背景**：用户"上电了，所有问题都要解决，LED 还需驱动"。串口诊断发现：冷启动 WiFi 硬件正常（link=0x11/wlan2/hostapd），但 radio2 配置 `disabled=1`+`country=00`（hostapd 报 Invalid country_code）；执行 `wifi reload` 触发软重启后 PCIe 掉链（link=0x03/wlan2 消失）；LED `/sys/class/leds/` 为空。

**代码/配置变更**：
| 文件 | 变更 |
|---|---|
| `files-6.18/drivers/pci/controller/pcie-realtek.c` | 加 `phy_init()` fallback：10 次 trigger 全失败后重新校准 PHY 再训练（修软重启掉链；冷启动不触发） |
| `package/base-files/files/etc/uci-defaults/60_pt952g_wifi`（新增） | 无条件创建 radio2 AP 配置：完整 PCIe path / disabled=0 / country=CN / SSID PT952G-WiFi / WPA2 key |
| `.config` | `CONFIG_KERNEL_DEVMEM=y`（关键：顶层必须用 KERNEL_ 前缀才会转成内核符号） |
| `target/linux/generic/config-6.18` | `CONFIG_DEVMEM=y`；关 `CONFIG_IO_STRICT_DEVMEM` |

**编译产物**：`_build/firmware/sysupgrade-devmem.bin`（21:18，9,400,575 B），含全部修复 + CONFIG_DEVMEM=y。
**编译坑**：WSL 里 `make` 的 `find -execdir` 因 PATH 含 WorkBuddy sandbox shim 路径而失败 → 编译时先 `export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`。

**用户决策**：
- LED 路径：选"烧写时带诊断抓寄存器"（不切原厂、不额外断电）
- 烧写时机：选"编译完就准备烧写"

**设备现状**：软重启掉链中（wlan2 消失），等待断电烧写。

**同步更新的文档**：
- ✅ `README.md`（顶部状态块、第2节运行状态、7.1 LAN结案、7.2 LED/WiFi、第8节文档索引、第9节待办、死路清单第6条）
- ✅ `docs/PT952G-WiFi适配方案.md`（全文重写为打通状态）
- ✅ `docs/PT952G-LED驱动方案.md`（更新日志 + 路径决策 + 诊断准备）
- ✅ `docs/PT952G-完整适配计划.md`（加最新状态速览 + 第六节实际完成记录）
- ✅ `docs/PT952G-LAN攻关方案.md`（加结案状态块）
- ✅ `docs/pt952g-build-env.md`（坑清单第2条补 WorkBuddy sandbox shim 的 PATH 污染变体）
- ✅ 本台账

**待验证（烧写后）**：冷启动 link=0x11 + wlan2；AP 广播 PT952G-WiFi；软重启 phy_init fallback 恢复 link；`/dev/mem` 抓 LED 寄存器。

---

### 2026-12-15 早期 — LAN 打通 / reboot 修复 / PCIe 初通（历史补记）

- LAN：`PHY_PATCH_DONE` 假设推翻，字节序/时钟层修复 → `PT952G-LAN攻关方案.md` 结案块
- reboot：补丁 835（watchdog regmap 大端 + 强制 SOC reset）→ `README.md`
- PCIe 初通：DTS pcie0=okay + gen1x1 PHY、PLL 0x41bf0000、raw config、LTSSM → `PT952G-WiFi适配方案.md`

---

## 三、文档清单与最后同步时间

| 文档 | 主题 | 最后同步 |
|---|---|---|
| `README.md` | 总览 / 状态 / 分区 / 编译 / 刷写 / 已知问题 | 2026-12-15 21:20 |
| `docs/PROGRESS-变更文档同步记录.md` | 本台账 | 2026-12-15 21:20 |
| `docs/PT952G-WiFi适配方案.md` | WiFi / PCIe | 2026-12-15 21:20 |
| `docs/PT952G-LED驱动方案.md` | LED | 2026-12-15 21:20 |
| `docs/PT952G-完整适配计划.md` | 三大项总计划 | 2026-12-15 21:20 |
| `docs/PT952G-LAN攻关方案.md` | LAN（已结案） | 2026-12-15 21:20 |
| `docs/pt952g-build-env.md` | 编译环境 | 2026-12-15 21:20（坑清单补 PATH 污染变体） |
| `docs/pt952g-usb-progress.md` | USB 进度归档 | 2026-12-15 03:52（本轮未涉及） |
| `docs/pt952g-openwrt-install.md` | 安装维护手册 | 2026-12-14 21:04（本轮未涉及） |
| `docs/pt952g-usb5g-plan.md` | USB 5G 方案 | 2026-12-15 00:43（本轮未涉及） |
| `docs/pt952g-openwrt-feasibility.md` | 可行性评估快照 | 2026-12-14 20:57（历史快照） |
| `docs/legacy-en7526fu-bringup.md` | 历史误判文档，勿参考 | 2026-12-14 20:56（归档） |
| `docs/原厂寄存器对照操作流程.md` | 原厂寄存器对照流程 | 2026-12-15 04:52（本轮未涉及） |

### 本地编译产出的固件（2026-12-16 09:57）
- `ops/build/openwrt-realtek-rtl960x-yhtc_pt952g-squashfs-sysupgrade.bin`（6.5MB）
- `ops/build/openwrt-realtek-rtl960x-yhtc_pt952g-initramfs-kernel.bin`（6.2MB）
- split 结果：kernel.bin 3.7MB（uImage `27 05 19 56`）、root.bin 3.0MB（squashfs）
- 镜像内确认：`/lib/upgrade/platform.sh` 含 `pt952g_do_upgrade` 注入（env: sw_commit=1 / sw_tryactive=2）
- 另修：删除仓库里过时的 `rtl960x_dsa.c` overlay（2874 行差异，旧版用 priv->page 与 upstream 新 dsa.h 不匹配），改由 upstream 新 DSA 生效（与之前实验 13-fix-dsa-upstream.sh 一致）
