#!/bin/sh
# Disable the PCIe WiFi PHY/controller kernel symbols because apply_all.sh
# removes their source files (phy-rtk-pcie.c / pcie-realtek.c) - user wants
# no on-board WiFi. Leaving the symbols =y makes the kernel build fail with:
#   No rule to make target 'drivers/phy/realtek/phy-rtk-pcie.o'
set -e

OW=/srv/openwrt
KD="$OW/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67"

# 1) target kernel config (source of truth)
CFG="$OW/target/linux/realtek/rtl960x/config-6.18"
sed -i 's/^CONFIG_PCIE_REALTEK=y/# CONFIG_PCIE_REALTEK is not set/' "$CFG"
sed -i 's/^CONFIG_PHY_RTK_PCIEPHY=y/# CONFIG_PHY_RTK_PCIEPHY is not set/' "$CFG"

# 2) build_dir kernel .config (what is actually compiled right now)
if [ -f "$KD/.config" ]; then
  sed -i 's/^CONFIG_PCIE_REALTEK=y/# CONFIG_PCIE_REALTEK is not set/' "$KD/.config"
  sed -i 's/^CONFIG_PHY_RTK_PCIEPHY=y/# CONFIG_PHY_RTK_PCIEPHY is not set/' "$KD/.config"
fi

echo "=== target config ==="
grep -nE 'PCIE_REALTEK|PHY_RTK_PCIEPHY' "$CFG" || true
echo "=== kernel .config ==="
grep -nE 'PCIE_REALTEK|PHY_RTK_PCIEPHY' "$KD/.config" || true
echo "done"
