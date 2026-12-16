#!/bin/bash
# 本地绕过：PT952G 无 PCIe，apply_all.sh 删了 phy-rtk-pcie.c / pcie-realtek.c，
# 但上游 821/822 补丁生成的 Makefile 仍引用对应 .o，导致 No rule to make target。
# 直接在【内核构建树】注释掉缺失对象的编译行（增量编译用；clean/prepare 后会重置，
# 根治需回写 apply_all.sh：禁用 821/822 或关闭 CONFIG_PHY_RTK_PCIEPHY/PCIE_REALTEK）。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/11-fix-phy-pcie.sh
set -euo pipefail
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67

echo "===== 11 fix phy/pcie missing objects ====="

PM="$K/drivers/phy/realtek/Makefile"
if [ -f "$PM" ]; then
  cp -n "$PM" "$PM.bak" || true
  sed -i -E '/phy-rtk-pcie\.o/ s|^([^#])|#\1|' "$PM"
  echo "--- phy/realtek/Makefile after ---"
  cat "$PM"
else
  echo "no phy Makefile"
fi

CM="$K/drivers/pci/controller/Makefile"
if [ -f "$CM" ]; then
  echo "--- pci/controller/Makefile realtek lines before ---"
  grep -nE "realtek|pcie" "$CM" || true
  if grep -q "pcie-realtek.o" "$CM" && [ ! -f "$K/drivers/pci/controller/pcie-realtek.c" ]; then
    cp -n "$CM" "$CM.bak" || true
    sed -i -E '/pcie-realtek\.o/ s|^([^#])|#\1|' "$CM"
    echo "commented pcie-realtek.o (source missing)"
  fi
  echo "--- pci/controller/Makefile realtek lines after ---"
  grep -nE "realtek|pcie" "$CM" || true
else
  echo "no pci controller Makefile"
fi

echo "===== 11 done ====="
