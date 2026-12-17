# 本地编译环境（WSL2 + OpenWrt 源码树）

> **📌 状态（2026-12-17 11:10）**：编译环境地址仍有效（WSL `Ubuntu-D` / `/srv/openwrt`）。当前编译树已含 USB host 修复 + ext4 支持（`config.seed` 已固化 kmod-usb2/core/ohci/kmod-fs-ext4/e2fsprogs）。权威进度见 `PROGRESS-变更文档同步记录.md`。

> 记录时间：2026-12-14。所有数字都是在 `DESKTOP-19OFO0L` 这台机器上实测的，不是模板值。
> 一句话：**编译全部在 Windows 本机的 WSL2 `Ubuntu-D` 里做，源码树放 `/srv/openwrt`，Windows 侧只负责串口和烧写。绝对不要在 `/mnt/d` 上编译。**

---

## 一、实测环境

| 项 | 实测值 |
|---|---|
| 主机 | `DESKTOP-19OFO0L`，Windows，PowerShell 7.6.4，**当前账户不是管理员** |
| WSL 发行版 | `Ubuntu-D`（Ubuntu 24.04 "noble"），日常用 `wsl -d Ubuntu-D -u root` 进 |
| WSL 内核 | `5.10.16.3-microsoft-standard-WSL2` |
| CPU / 内存 | 14 核 / 19 GB（`make -j14`） |
| 虚拟磁盘 | `/` 共 251 GB，已用 14 GB |
| host gcc | `13.3.0`（Ubuntu 13.3.0-6ubuntu2~24.04.2） |
| 交叉工具链 | `staging_dir/toolchain-mips_24kc_gcc-15.3.0_musl/bin/mips-openwrt-linux-musl-{gcc,objdump,nm,strip}` |
| 源码树 | `/srv/openwrt`，分支 `master`，**没有配置 remote**（纯本地提交） |
| 版本号 | `bin/targets/realtek/rtl960x/version.buildinfo` = `r0-128fe6f` |
| 镜像内核 | Linux 6.18.67，MIPS 24kc，大端 |
| 镜像包数 | 115 个 `CONFIG_PACKAGE_*=y`（luci / firewall4 / dnsmasq 等） |

磁盘占用：`build_dir` 9.6 GB、`staging_dir` 766 MB、`dl` 515 MB。

**为什么不用 Windows 编译**：OpenWrt 构建依赖符号链接、区分大小写、Unix 权限，在 NTFS 上跑不通；退一步即使放 `/mnt/d`，9p 文件系统也会慢 5–10 倍。所以源码树必须留在 WSL 的 ext4 里，产物再用 `/mnt/d/...` 拷出来。

---

## 二、一次性搭建（三个脚本，顺序执行）

脚本都在 `D:\project\laipu\_deploy\`，从 Windows 侧调用：

```powershell
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/wsl-setup.sh
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/wsl-bootstrap.sh
```

**1）`wsl-setup.sh` —— 换源 + 装依赖**

把 apt 源换成阿里云（`mirrors.aliyun.com`，noble / noble-updates / noble-backports / noble-security），然后装：

```
build-essential clang flex bison g++ gawk gcc-multilib g++-multilib gettext git
libncurses-dev libssl-dev python3-setuptools python3-pip python3-dev rsync swig
unzip zlib1g-dev file wget curl ccache time bc libelf-dev dosfstools mtools
xz-utils bzip2 gzip perl patch diffutils
```

**2）`wsl-bootstrap.sh` —— 拉源码 + 套设备定义**

- 下载 `https://codeload.github.com/openwrt/openwrt/tar.gz/refs/heads/main`，解到 `/srv/openwrt`（`--strip-components=1`）
- 覆盖 `target/linux/realtek/dts/rtl9603_yhtc_pt952g.dts` ← 本仓库 `rtl960x/rtl9603_yhtc_pt952g.dts`
- 把本仓库 `rtl960x/device.mk` 追加到 `target/linux/realtek/image/rtl960x.mk`
- `cp rtl960x/config.seed .config` 后 `make defconfig`

下载不通时用 `_deploy/wsl-fetch-openwrt.sh`：依次探测 codeload → `gh-proxy.com` → `ghfast.top` → `raw.kkgithub.com`，谁先下到 >3 MB 就用谁。

**3）打补丁**（前三步完成后，源码树才是当前这份）

| 补丁 | 位置 | 作用 |
|---|---|---|
| `patches/rtl960x_dsa.patch` | `target/linux/realtek/files-6.18/drivers/net/dsa/rtl960x/rtl960x_dsa.c` | 4 个 LAN 口打通：`PHYADDRMAX` 3→4、GPHY 退出 power-down、强制 CPU 口能力（+36 / −217 行） |
| `patches/config-6.18` | `target/linux/realtek/rtl960x/config-6.18` | 追加 `EXT4_FS(+POSIX_ACL/SECURITY)`、`JBD2`、`MBCACHE`、`CRC16` 等，ext4 overlay 必需 |
| `patches/100-mtd-identify-ext4.patch` | `package/system/fstools/patches/` | 让 fstools 把 `rootfs_data` 认成 ext4（jffs2 在这颗 SPI-NAND 上必 `error -77`） |
| `patches/827-mips-rtl960x-enable-swap-io-space.patch` | `arch/mips/Kconfig` → `MACH_REALTEK_RTL` | 加 `select SWAP_IO_SPACE`，USB 控制器才认（**这是 USB 打通的关键**） |
| `patches/828-reset-simple-use-raw-accessors.patch` | `drivers/reset/reset-simple.c` | `readl/writel` → `__raw_*`，抵消 SWAP 对复位控制器的影响 |
| `patches/830-mtd-nand-ecc-realtek-regmap-big-endian.patch` | `drivers/mtd/nand/raw/realtek/ecc-realtek.c` | ECC 引擎 regmap 加 `REGMAP_ENDIAN_BIG`；不做的话 `spi-nand probe ... -145` → 挂不上根文件系统 panic（有既有 022 补丁改同一文件，所以只能做成 patch，不能放 files） |
| `files-6.18/.../rtl960x_dsa.c` | `target/linux/realtek/files-6.18/` | 交换机自建 regmap + `REGMAP_ENDIAN_BIG`（否则 SWAP 后 MDIO 超时） |
| `files-6.18/.../rtl960x_gmac.c` | 同上 | GMAC 两个 `regmap_config` 加 `REGMAP_ENDIAN_BIG` |
| `files-6.18/drivers/usb/host/{ehci,ohci}-platform.c` | 同上（新增覆盖层） | USB2 PHY 上电序列回放（2.5 s delayed work）+ 控制器等 PHY 的 completion |
| `files-6.18/drivers/clk/realtek/clk-rtl83xx.c` | 同上（新增覆盖层） | PHY 回放的实现体：门控写入、36 条 `u2phy_data`、`/proc/usbpoke`、`rtl960x_usb_phy_wait` |

> 以上 7 项在仓库镜像目录 [`rtl960x/patches/kernel-6.18/`](../rtl960x/patches/kernel-6.18/) 里有一份完整拷贝（含各自的 README），换机器复现时直接 `cp`/`rsync` 过去即可。
> 注意：`target/linux/realtek/files-6.18/` 下的文件在每次 `make ... prepare` 时**覆盖**进内核树，所以驱动改动必须改这里（改 `build_dir` 里的副本下次会被冲掉）；`arch/mips/Kconfig` 这类内核核心文件才走 `patches-6.18/`。
> `_deploy/applypatch8.py` 是早期把改动直接写进 `build_dir` 的脚本，现已固化为上面的 `files-6.18` 覆盖层；`_deploy/reinject_phy.py` 可在 prepare 后把 PHY 块重新注入（应急用）。

---

## 三、编译

```powershell
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/run8.sh
```

`run8.sh` 实际做的事（很短，全文）：

```bash
python3 /mnt/d/project/laipu/_deploy/applypatch8.py
cd /srv/openwrt
setsid nohup env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  make -j14 > /srv/build8.log 2>&1 < /dev/null &
```

- 日志 `/srv/build8.log`
- 只看内核时用 `_deploy/buildusb2.sh`（同样结构，日志 `/srv/build_usb2.log`）
- 时长：**只改内核/驱动（增量）几分钟量级**；首次全量（14 线程）半小时以上
- 产物：`bin/targets/realtek/rtl960x/openwrt-realtek-rtl960x-yhtc_pt952g-squashfs-sysupgrade.bin`（7.47 MB，tar 包）、`...-initramfs-kernel.bin`（7.10 MB）

**取 kernel 并自检**：

```powershell
wsl -d Ubuntu-D -u root bash /mnt/d/project/laipu/_deploy/getk5.sh
```

`getk5.sh` 把 sysupgrade tar 解开、`cp .../kernel` 到 `_build/firmware/uImage`，打印 md5、大小、crc32，并检查二进制里是否含 `rtl960x-usb` / `utmi wait timeout` 两个字符串——防止拿错旧产物去烧。

当前 uImage：**3 794 221 字节，crc32 `063b1a04`**。

---

## 四、五个真踩过的坑

1. **PowerShell 会吞 `$`**。`wsl bash -lc "...$VAR..."` 里变量先被 PowerShell 展开，`$(seq 1 40)` 会报“`seq` 不是 cmdlet”。→ 所有逻辑写成 `_deploy/*.sh`，再 `wsl bash /mnt/d/.../x.sh`。
2. **PATH 必须清洗**。WSL 会继承 Windows 的 PATH，实测里面有三十多条 `/mnt/c/...`，构建时 host 工具会抓到 Windows 的 exe，报各种莫名错误。→ `env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make ...`。
   - **2026-12-15 21:18 新变体**：WorkBuddy 宿主还会往 PATH 注入 `.../sandbox-center-runtime-kit/shim/safe-bin`，`package/install` 阶段的 `find -execdir` 检测到该不可信路径会直接报 "insecure ... with the -execdir action" 并 `Error 1`（表现为 `package/install` 失败但无其他错误细节）。解决：编译前先 `export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`（见 `PROGRESS-变更文档同步记录.md` 21:20 条）。
3. **必须 root**。`/srv` 属于 root，产物属主是 root。
4. **后台编译要用 `setsid nohup ... &` 加 `</dev/null`**。否则终端会话（或调用它的工具进程）一结束，`make` 就被连带杀掉，日志停在半截。
5. **`-Werror=missing-prototypes`**。内核里新增导出函数（如 `rtl960x_usb2_phy_bringup()`、`rtl960x_usb_phy_wait()`）必须先写原型声明，否则整个 build 失败。

另外两条硬件相关的限制会反过来影响编译流程：设备上 **`reboot -f` 会热复位卡死 SPL**，只能拔电冷启动；**U-Boot 阶段没有网络**（不初始化交换机芯片），所以升级只能串口 YMODEM，改一次内核约 10 分钟。

---

## 五、从零复现（8 步）

1. `wsl --install -d Ubuntu-24.04`，确认能用 `wsl -d <发行版> -u root` 进（本机发行版名叫 `Ubuntu-D`）
2. `wsl-setup.sh` 装依赖
3. `wsl-bootstrap.sh` 拉源码、套 dts/device.mk/config
4. 打 `rtl960x/patches/` 下三个补丁 + `applypatch8.py`
5. `run8.sh` 编译，`tail -f /srv/build8.log` 盯日志
6. `getk5.sh` 取 uImage，核对大小与 crc32
7. `flash2.ps1 -ColdBoot` 串口 YMODEM 烧到 `0x2b80000`
8. 断电上电，`bootnew.ps1` 抓启动日志

---

## 六、仓库里哪些是活的、哪些是死档案

**当前有效（改了会直接影响设备）**

- `rtl960x/rtl9603_yhtc_pt952g.dts` —— 3623 字节，当前在用的设备树（含 4 口 DSA、复位键 GPIO 549、串口）
- `rtl960x/device.mk` —— 镜像尺寸约束：`KERNEL_SIZE 8m`、`IMAGE_SIZE 24m`、`BLOCKSIZE 128k`、`PAGESIZE 2048`、`kernel-lzma`、`sysupgrade-tar`；`DEVICE_PACKAGES` 里带 USB 上网棒需要的 `kmod-usb-net` / `-rndis` / `-cdc-ncm` / `-cdc-ether` / `kmod-usb-serial(-option)` / `kmod-usb-storage` / `usb-modeswitch`
- `rtl960x/rtl9603_yhtc_pt952g.dts` —— USB 节点中断是 `GIC_SHARED 17`（hwirq 24）。改这里之后**内核 `vmlinux` 不变**，只有末尾内嵌的 DTB 变，所以 uImage 大小不变但 crc 会变；验证方法：解 lzma 取尾部 FDT，`dtc -I dtb -O dts` 看 `interrupts = <0x00 0x11 0x04>`
- `rtl960x/config.seed` —— 4 行：`TARGET_realtek` / `_rtl960x` / `DEVICE_yhtc_pt952g` / `CCACHE`
- `rtl960x/patches/` —— DSA、内核 config、fstools 三个补丁

**死档案（EN7526FU 误判期留下，已于 2026-12-17 从仓库删除）**

- 曾有 `dts/en7526f_youhua_pt952g.dts`、`openwrt.config`、`device_snippet.mk`、`patches/econet-eth/*`、`patches/kernel/916/917-*`、`patches/openwrt/pr*.patch`、`docs/legacy-en7526fu-bringup.md`
- 这些对应 `econet/en751221` 平台，与真机 RTL9607C 无关；因 fork 脱离已全部清理，不再出现在仓库中。

---

## 七、相关文档

- `../README.md` §4 编译
- `pt952g-openwrt-install.md` 安装与维护手册
- `pt952g-usb-progress.md` 工程进度归档