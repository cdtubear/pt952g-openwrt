#!/bin/bash
# =============================================================================
# 精确禁用所有修改 drivers/watchdog/realtek_otto_wdt.c 的上游补丁。
# 原因：项目 files-6.18 提供了该驱动的完整覆盖版（regmap + PT952G 强制 SoC
# 硬复位），与上游 034/035/038 等补丁改同一文件，补丁阶段必然冲突。
# watchdog 是上游已注册驱动（Makefile/Kconfig 已存在），files 覆盖替换 .c 即可编译。
# 仅操作 /srv/openwrt 构建树，幂等。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/07-disable-watchdog.sh
# =============================================================================
set -euo pipefail

OW=/srv/openwrt
PDIR="$OW/target/linux/realtek/patches-6.18"
DISABLED=/srv/disabled-patches
export FORCE_UNSAFE_CONFIGURE=1
export PATH="$OW/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
mkdir -p "$DISABLED"

echo "===== [$(date '+%F %T')] 07 disable watchdog-conflict patches ====="
mapfile -t HITS < <(grep -l "realtek_otto_wdt" "$PDIR"/*.patch 2>/dev/null || true)
for p in "${HITS[@]}"; do
  [ -z "$p" ] && continue
  mv -f "$p" "$DISABLED/$(basename "$p")"
  echo "moved out: $(basename "$p")"
done
echo "--- remaining 034/035/038 in patches dir ---"
ls "$PDIR" | grep -E '^03[458]' || echo "(none)"

echo "--- clean target/linux ---"
cd "$OW"
if make target/linux/clean >/srv/clean-target3.log 2>&1; then
  echo "clean ok"
else
  echo "clean rc=$?; fallback rm"
  rm -rf build_dir/target-mips_24kc_musl/linux-realtek_rtl960x
fi

echo "--- prepare verify (V=s) ---"
if make target/linux/prepare V=s -j1 >/srv/prepare2.log 2>&1; then
  echo "PREPARE_OK"
  tail -15 /srv/prepare2.log
else
  echo "PREPARE_FAIL (last 70 lines):"
  tail -70 /srv/prepare2.log
  exit 1
fi
echo "===== 07 done ====="
