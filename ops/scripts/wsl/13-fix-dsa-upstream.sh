#!/bin/bash
# 本地修复 dsa 版本错配：项目用旧版 rtl960x_dsa.c(priv->page) 覆盖了上游 HEAD
# 自带的新版(regmap)，与同目录上游 rtl960x_dsa.h 不匹配。
# 做法：备份项目旧版 -> target overlay 与内核构建树都恢复为上游 HEAD 版本。
# 仅改 /srv/openwrt 构建树；项目 Windows 源文件保留不动。幂等。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/13-fix-dsa-upstream.sh
set -euo pipefail

OW=/srv/openwrt
K="$OW/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67"
OV="$OW/target/linux/realtek/files-6.18/drivers/net/dsa/rtl960x"
BK=/srv/disabled-overlay/dsa
mkdir -p "$BK"

echo "===== 13 restore upstream rtl960x_dsa.c ====="
TS=$(date +%s)
[ -f "$OV/rtl960x_dsa.c" ] && cp -a "$OV/rtl960x_dsa.c" "$BK/rtl960x_dsa.c.overlay-old.$TS" || true
[ -f "$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c" ] && cp -a "$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c" "$BK/rtl960x_dsa.c.build-old.$TS" || true

cd "$OW"
git checkout HEAD -- "$OV/rtl960x_dsa.c"
echo "--- restored overlay dsa.c md5 ---"
md5sum "$OV/rtl960x_dsa.c"

cp -f "$OV/rtl960x_dsa.c" "$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c"
echo "--- build tree dsa.c md5 ---"
md5sum "$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c"

echo "--- upstream dsa.h struct (expect regmap, no page) ---"
grep -nE "struct rtl960x_dsa|regmap|page" "$K/drivers/net/dsa/rtl960x/rtl960x_dsa.h" | head
echo "--- upstream dsa.c references to priv->page (expect none) ---"
grep -n "priv->page" "$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c" || echo "(no priv->page, good)"
echo "===== 13 done ====="
