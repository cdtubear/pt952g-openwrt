#!/bin/bash
# =============================================================================
# 修正 07 脚本的误删：恢复被宽泛 grep 误移的 031-01 / 816-01；
# 仅精确禁用 diff 文件头真正针对 drivers/watchdog/realtek_otto_wdt.c 的补丁
# （034-01/02、035、038）。然后 clean + prepare 验证。幂等。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/08-restore-prepare.sh
# =============================================================================
set -euo pipefail

OW=/srv/openwrt
PDIR="$OW/target/linux/realtek/patches-6.18"
DISABLED=/srv/disabled-patches
export FORCE_UNSAFE_CONFIGURE=1
export PATH="$OW/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
mkdir -p "$DISABLED"

echo "===== [$(date '+%F %T')] 08 restore + precise watchdog disable ====="

echo "--- restore wrongly moved non-watchdog patches ---"
for name in \
  "031-01-v7.2-net-mdio-realtek-rtl9300-enhance-documentation-namin.patch" \
  "816-01-v7.3-net-pse-pd-add-Realtek-PSE-MCU-core.patch"; do
  if [ -f "$DISABLED/$name" ]; then
    mv -f "$DISABLED/$name" "$PDIR/$name"
    echo "restored: $name"
  fi
done

echo "--- precisely disable patches whose diff header targets watchdog .c ---"
for p in "$PDIR"/*.patch; do
  [ -e "$p" ] || continue
  if grep -qE '^(---|\+\+\+) [ab]/drivers/watchdog/realtek_otto_wdt\.c' "$p"; then
    mv -f "$p" "$DISABLED/$(basename "$p")"
    echo "disabled: $(basename "$p")"
  fi
done

echo "--- disabled dir final contents ---"
ls -1 "$DISABLED"

echo "--- clean target/linux ---"
cd "$OW"
if make target/linux/clean >/srv/clean-target4.log 2>&1; then
  echo "clean ok"
else
  echo "clean rc=$?; fallback rm"
  rm -rf build_dir/target-mips_24kc_musl/linux-realtek_rtl960x
fi

echo "--- prepare verify (V=s) ---"
if make target/linux/prepare V=s -j1 >/srv/prepare3.log 2>&1; then
  echo "PREPARE_OK"
  tail -12 /srv/prepare3.log
else
  echo "PREPARE_FAIL (last 70 lines):"
  tail -70 /srv/prepare3.log
  exit 1
fi
echo "===== 08 done ====="
