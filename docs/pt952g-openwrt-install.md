# PT952G（友华 YHTC）OpenWrt 安装现状与维护手册

> **📌 当前状态（2026-12-17 13:00）**：下文"USB 复位不通过/以太网不通"已全部过时——LAN 12-15 打通、USB host 12-17 修复、PCIe/WiFi 12-17 打通、ext4 overlay 持久化 12-17 解决（v5.1）。设备正常运行。权威进度见 `README.md` 与 `PROGRESS-变更文档同步记录.md`。刷机前提：PC 静态 IP 192.168.5.100 + 关防火墙。

最后更新：2026-12-14 21:00（历史快照）

> **历史状态快照**：系统已经能跑（NAND 银行 B + ext4 overlay + LuCI + 复位键，4 个 LAN 口 DSA 已配），但 **USB 控制器复位不通过**、**以太网数据面不通**这两项还没解决。
> 进度归档见 [`pt952g-usb-progress.md`](pt952g-usb-progress.md)，总览见仓库根 `README.md`。

## 一、现在这台机器是什么

- 芯片：**RTL9607C**（subtype 08，rev A；U-Boot 自报 `RTL9603C` 是同族型号名），MIPS interAptiv 大端，`VPE topology {2,2}`，CPU0 950MHz
- 内存：DDR3 256MB；闪存：SPI-NAND 256MB（128K 擦除 / 2K 页）
- 固件：OpenWrt SNAPSHOT（源码树 + 本地补丁），内核 **6.18.67**，DSA 驱动 `rtl960x`
- 启动：**U-Boot 2011.12.NA-svn5097**（提示符 `9607C/9603C#`）→ 从 NAND 银行 B 的 `k1`(0x2b80000) 读内核 → 从 `mtd7 rootfs` 挂 squashfs
- 分区：
  | mtd | 名称 | 偏移/大小 | 说明 |
  |---|---|---|---|
  | 0 | boot | 0x0 / 0xc0000 | U-Boot |
  | 1,2 | u-boot-env, u-boot-env2 | 0x80000 起，各 0x20000 | 环境变量 |
  | 3 | config | 0x100000 / 0xb00000 | 原厂配置 |
  | 4 | k0 | 0xc00000 / 0x800000 | **原厂内核（从未写入，回退用）** |
  | 5 | r0 | 0x1400000 / 0x1780000 | **原厂 rootfs（从未写入）** |
  | 6 | k1 | 0x2b80000 / 0x800000 | OpenWrt 内核 |
  | 7 | rootfs | 0x3380000 / 0x1780000 | OpenWrt squashfs |
  | 8 | rootfs_data | squashfs 尾对齐后自动切分 | **ext4 overlay（配置持久化）** |
  | 9,10 | osgi, app | 0x4b00000 / 0x7b00000 | 原厂只读 |

## 二、关键机制：ext4 overlay（踩坑记录）

1. 上游 `libfstools` 的 **mtd 卷驱动只识别 jffs2/快照标记**，而内核对 mtdblock 不导出 `PARTNAME`，partname 驱动永远匹配不到裸 MTD 分区 → 即使分区里已是 ext4 也会被判成"无可用文件系统"，overlay 退回 tmpfs。
2. 本机 jffs2 在此 NAND 上必然失败（`jffs2: cannot read OOB ... error -77`，SPI NAND 驱动不提供 OOB 读）。
3. 解决：
   - 补丁 `package/system/fstools/patches/100-mtd-identify-ext4.patch`：`mtd_volume_identify()` 直接读 0x400(F2FS) / 0x438(ext4) 魔数。
   - 内核把 ext4 编成内建：`target/linux/realtek/rtl960x/config-6.18` 里 `CONFIG_EXT4_FS=y`、`CONFIG_JBD2=y`、`CONFIG_FS_MBCACHE=y`，并关闭 `CONFIG_PACKAGE_kmod-fs-ext4`。
   - overlay 分区必须先有文件系统（libfstools 不会格式化）：主机侧 `_deploy/mkrd.sh` 生成 ext4 镜像，设备上 `mtd write` 写入 `/dev/mtd8`。
4. **注意**：`rootfs_data` 的起始偏移 = rootfs 起址 + 对齐后的 squashfs 长度，所以**每次重刷 rootfs，overlay 区域都会被擦掉并换位置**，必须按新偏移重写 ext4 镜像（`cat /proc/mtd | grep rootfs_data` 看实际值）。

## 三、日常使用

- 地址：`http://192.168.5.1`（LuCI），`ssh root@192.168.5.1`
- 账号：`root` / `pt952g123`（**建议自己改**：`passwd`）
- 端口映射（面板丝印 → netdev）：
  - 「1-千兆」= lan1（唯一千兆，**LAN**）
  - 「2-百兆」= lan2（LAN）
  - 「3-百兆」= lan3（LAN）
  - 「4-百兆」= lan4 = **WAN**（VLAN 2 / `switch.2`，DHCP 客户端）
- **没有 `br-lan`**：LAN 是 DSA 端口组 `switch.1`，`192.168.5.1/24` 直接配在 `switch.1` 上
- 包管理：`apk`。离线安装可用 PC 上的本地仓库：`_build/apkrepo`（117 个 apk + `packages.adb`）
- **复位键：已驱动可用**。DTS 里 `keys/reset = <&gpio1 5 GPIO_ACTIVE_LOW>`（`linux,code = KEY_RESTART`，实测 GPIO 549），由 `kmod-gpio-button-hotplug` 接管。行为沿用 `/etc/rc.button/reset`：短按（<1s）重启，长按 ≥5s 恢复出厂。
- **冷启动**：OpenWrt 里 `reboot -f` 会导致热复位后 SPL 卡死、串口全无输出，**必须拔电冷启动**。

### 硬件限制（主线无解，非配置问题）

- **GPON 光口**：原厂是 EPON（`epon_drv/epon_mpcp/omcidrv/slicapi` 等 23 个闭源 .ko），PON MAC 在 SoC 内部，主线零驱动
- **WiFi**：**板上没有 radio**（`/sys/bus/{sdio,pci}/devices` 全空，原厂自己也是 `wlan0: No such device`），做不了 AP
- **LED**：挂在**交换机 LED 引擎**上，不是 SoC GPIO（原厂 `rtk_led_config_set` / `rtk_pon_led_SpecType_set` 全在闭源 SDK），主线 DSA 驱动无任何 LED 代码
- **USB**：硬件存在（片内 EHCI `0x18021200` / OHCI `0x18020200`，共享中断 41），需要原厂私有上电序列。**进展见下一节**
- WAN 只能用百兆口，若需千兆上行可把 lan1 与 lan4 角色对调

### USB 现状（2026-12-14）

不再是"保持 disabled"——已经从厂商 GPL 源码里拿到完整上电序列并写进内核：

- 门控：`IP_SEL(0x18000600)=0x44003887`、`NEW_BSP_IP_SEL(0x1800063c)=0x23000030`
- PHY 回放在 postcore **+2.5 秒**的 delayed work 中执行（更早访问 `0x18140310` 会把总线读死）
- `ehci/ohci_platform_probe` 先阻塞等 PHY 就绪（completion），再复位控制器
- 结果：控制器被内核认到、bus 注册成功、36 条 PHY 参数跑完，但
  - `ehci-platform 18021200.usb: can't setup: -145`（HCRESET 等不到完成）
  - `ohci-platform 18020200.usb: init err (c8300000 0000)`
- 最新两处修正（PHY nibble 寻址、`0x508` 的 USB3_CAP 位）正在验证中

### 以太网数据面问题（2026-12-14 新发现，阻塞项）

- `lan1` 报 `Link is Up - 1Gbps`，对端 PC 网卡也是 `Up 1Gbps`
- 但设备侧 `lan1..lan4` 的 `rx_packets` **全为 0**，`switch.1` 也是 `rx=0`；PC 网卡收包计数在设备发包时完全不动
- 双向 ARP 都不通（`ip neigh` → `probes 6 FAILED`）
- 给 `switch.1` 加 `169.254.64.1/16` 与 PC 的 APIPA 同网段也无效 → 不是 IP 层问题
- 结论：**DSA 的 CPU 口转发 / VLAN 配置有问题**，待查。影响 DHCP、LuCI 网页刷机、下游 LAN

## 四、重刷流程

### 4.1 当前唯一可靠：串口 YMODEM（不依赖网络）

```powershell
# 设备在 U-Boot 提示符时
pwsh -File D:\project\laipu\_deploy\flash2.ps1 -LogFile D:\project\laipu\_deploy\ymodemN.log
# 需要先断电冷启动、由脚本抢提示符时
pwsh -File D:\project\laipu\_deploy\flash2.ps1 -LogFile ... -ColdBoot
```

流程：`loady 0x83000000` → YMODEM 上传（11 KB/s，3.8 MB ≈ 5.5 分钟）→ `crc32` 校验 → `spi_nand erase 0x2b80000 0x800000` → `write` → `read` + `crc32` 回读校验。全程约 10 分钟。

### 4.2 网络刷写（**暂时不可用**）

- **U-Boot `tftpboot`**：U-Boot 阶段不初始化交换机芯片，LAN 口没有链路（`Loading: *T T T`），包发不出去
- **Linux 下 `mtd write` / 网页 sysupgrade**：取决于"以太网数据面"问题是否修好；修好后这是首选通道（7.4 MB 十几秒）

修好后 Linux 侧流程：

```sh
wget -O /tmp/uImage http://<PC>:8000/uImage && mtd write /tmp/uImage k1
wget -O /tmp/rootfs http://<PC>:8000/rootfs && mtd write /tmp/rootfs rootfs
# overlay 按新的 /proc/mtd 偏移用 mkrd.sh 重新生成，再 mtd write 到 rootfs_data
```

### 4.3 寄存器探测（不刷机）

`/proc/usbpoke`（内建于 clk 驱动，`echo` 写进去即可）：

```sh
echo "r 600 8" > /proc/usbpoke                  # 读 0x600 起 8 个字
echo "w 63c 23000030" > /proc/usbpoke
echo "m 63c 18000000 20000000" > /proc/usbpoke  # 掩码改位
echo "p" > /proc/usbpoke                        # 重放 PHY 初始化
```

**警告**：读 `0x18020000` / `0x18140200` / `0x18140314` 及之后会立刻锁死整个 CPU（看门狗不接管，只能断电）。

## 五、回退原厂

原厂双银行完好（k0/r0 从未写入），完整备份在 `_backup/pt952g-stock-20261213/`（mtd0..mtd13 + md5）。

- 方式一（U-Boot）：`setenv sw_commit 0`、`setenv sw_active 0`、`saveenv`、`reset`
- 方式二：把备份的 `mtd1.bin`(u-boot-env) 写回 mtd1、`mtd2.bin` 写回 mtd2，断电重启

## 六、构建

- WSL2 `Ubuntu-D`（Ubuntu 24.04，14 核/19 GB），源码 `/srv/openwrt`（必须 root：`wsl -d Ubuntu-D -u root`）
- 环境搭建、依赖清单、补丁清单、从零复现步骤与踩坑：见 **`pt952g-build-env.md`**
- 脚本：`_deploy/run8.sh`（打补丁 + 后台编译）、`_deploy/getk5.sh`（取 uImage）、`mkrd.sh`（造 ext4 overlay）、`mkrepo.sh`（造 apk 仓库）、`postcfg.sh`（套配置）
- 产物：`bin/targets/realtek/rtl960x/*-sysupgrade.bin` 是 tar 包，内含 `kernel` 与 `root`，用 `tar -xf` 取
- 镜像中 `KERNEL_SIZE` 上限 8 MB、`IMAGE_SIZE` 24 MB（`rtl960x/device.mk`），超了 `check-size` 直接失败