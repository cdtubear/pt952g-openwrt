#!/bin/bash
# 只读诊断：drivers/phy/realtek/phy-rtk-pcie.o 缺失根因。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/10-diag-phy.sh
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
PDIR=/srv/openwrt/target/linux/realtek/patches-6.18
echo "===== 10 diag phy/realtek ====="
echo "--- kernel tree drivers/phy/realtek ---"
ls -la "$K/drivers/phy/realtek/" 2>/dev/null
echo "--- kernel tree Makefile ---"
cat "$K/drivers/phy/realtek/Makefile" 2>/dev/null
echo "--- kernel tree Kconfig ---"
cat "$K/drivers/phy/realtek/Kconfig" 2>/dev/null
echo "--- 821 patch touched files ---"
grep -E '^(diff --git|\+\+\+|---) ' "$PDIR/821-add-realtek-pcie-phy-driver.patch" 2>/dev/null | head -40
echo "--- 822 patch touched files ---"
grep -E '^(diff --git|\+\+\+|---) ' "$PDIR/822-add-realtek-pcie-controller-driver.patch" 2>/dev/null | head -40
echo "--- .config PHY/PCIE/RTK ---"
grep -E 'PHY_RTK|RTK_PCIE|PCIE_RTK|REALTEK_PCIE|CONFIG_PCI=' "$K/.config" 2>/dev/null
echo "--- target files-6.18 overlay phy dir ---"
ls -la /srv/openwrt/target/linux/realtek/files-6.18/drivers/phy/realtek/ 2>/dev/null || echo "(no target files-6.18 phy dir)"
echo "--- disabled patches ---"
ls -1 /srv/disabled-patches
echo "===== 10 done ====="
