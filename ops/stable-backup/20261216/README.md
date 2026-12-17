# PT952G 稳定版备份（2026-12-16）

> **📌 状态（2026-12-17 11:10）**：此备份仍是最可靠的回退点之一。当前设备宕机待断电（刷 ext4-v2 后死锁），若 v2 验证失败可回退到此处或 `ops/build/openwrt-pt952g-usbfix.bin`（含 USB 修复）。当前进度见 `PROGRESS-变更文档同步记录.md`。

这是**已实机验证通过的稳定版**完整备份——在适配 WiFi 等高风险改动前保存，任何时候可回退到此版本。

## 固件
- `openwrt-realtek-rtl960x-yhtc_pt952g-squashfs-sysupgrade.bin`（8.9MB，md5 `89bc031f75e3f551b86f408e6a89e1f7`）
  - sysupgrade 用（保留配置或 `--no-config` 均可）
- `openwrt-realtek-rtl960x-yhtc_pt952g-initramfs-kernel.bin`（8.5MB，md5 `ebd69432c951fea7a3ee626ec84a1907`）
- `sha256sums` / `md5sums.txt` — 校验清单

## 包含功能（全部实机验证通过）
- 内核 6.18.67，ESMT SPI NAND 识别、squashfs rootfs 挂载
- **reboot 真硬件 SOC reset**（无 System halted）
- **sysupgrade 真正刷机**（SSH 上传→md5→刷写→正常重启，rootfs 没写坏）
- 4 LAN 口（lan1~lan4 全 1Gbps forwarding）+ DHCP 自动发 IP
- 中文 LuCI 网页 + **Argon 主题**（唯一可见主题）
- 网络菜单"5G 随身 WiFi"：tab 切换两个管理页（socat 8080→80 / 9528→9527）
- watchdog 复位键、trial boot 回退保护（`sw_commit=0/sw_tryactive=1`）
- 5G RNDIS 棒（usb0）；CPU 调频不支持（硬件限制）

## 已知未解决
- 5G 棒本身未连公网（ping 网关通、ping 公网丢包）——SIM/信号侧问题，非 OpenWrt
- overlay 是 tmpfs（jffs2 OOB error -77），配置重启后不持久；需 ext4 overlay（未做）
- 板载 WiFi（RTL8192ER PCIe）未启用——历史打通但软重启会挂死，见 docs/PT952G-WiFi适配方案.md

## 恢复方式
1. 从 GitHub 取回本目录固件
2. 网页 sysupgrade（保留配置）或 SSH：`python ops/scripts/sysupgrade_ssh.py <sysupgrade.bin> --password password`
3. 或串口+HTTP：`flash_stock_to_openwrt.ps1`（原厂/OpenWrt 均可，只写 bank B，bank A 原厂不动）
4. 配置快照见 `config-snapshot.txt`（uci show 全量导出）

## 设备登录
- 网页：`http://192.168.5.1`　root / password
- SSH：root / password
- 📌 **IP 迁移（2026-12-17）**：当前 OpenWrt 管理地址已改为 `192.168.5.1`（1.1 与局域网冲突）。本备份是 2026-12-16 旧固件；若**回退到此备份且未保留新配置**，其出厂 IP 仍是历史地址 `192.168.1.1`，回退后请先用串口/arp 确认实际地址。脚本 `ops/scripts/*` 已全部指向 `192.168.5.x`。
