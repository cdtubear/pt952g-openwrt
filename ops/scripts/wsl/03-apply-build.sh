#!/bin/bash
# =============================================================================
# PT952G 本地 WSL2 编译 - 阶段 3：套补丁 -> feeds -> defconfig -> make -> 拷产物
# 等价于 .github/workflows/build.yml 的 Apply patches / Defconfig / Build 步骤，
# 但源码在 WSL ext4 (/srv/openwrt)，仓库在 /mnt/d（只读覆盖层来源）。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/03-apply-build.sh
# 可选: JOBS=12 覆盖并发数；FORCE_FEEDS=1 强制重跑 feeds
# =============================================================================
set -euo pipefail

# WSL 内以 root 编译：GNU 工具(tar/coreutils 等)的 configure 默认拒绝 root，
# 需 FORCE_UNSAFE_CONFIGURE=1 绕过（OpenWrt CI 用非 root runner，无此问题）。
export FORCE_UNSAFE_CONFIGURE=1

REPO=/mnt/d/project/laipu/pt952g-openwrt
OW=/srv/openwrt
JOBS="${JOBS:-12}"
LOGDIR=/mnt/d/project/laipu/pt952g-openwrt/ops/logs
FWOUT=/mnt/d/project/laipu/pt952g-openwrt/ops/firmware
mkdir -p "$LOGDIR" "$FWOUT"

exec > >(tee -a "$LOGDIR/wsl-build.log") 2>&1

echo "===== [$(date '+%F %T')] apply+build start  JOBS=$JOBS ====="
[ -f "$OW/Makefile" ] || { echo "FATAL: $OW/Makefile missing; run 02-fetch-source.sh first"; exit 1; }

# 1) 应用 PT952G 补丁（标记文件保证幂等，避免 device.mk 被重复追加）
if [ ! -f /srv/.pt952g-applied ]; then
  echo "--- apply_all.sh ---"
  cd "$REPO"
  sh rtl960x/patch_scripts/apply_all.sh "$OW"
  touch /srv/.pt952g-applied
  echo "--- patches applied ---"
else
  echo "--- patches already applied (marker /srv/.pt952g-applied present), skip ---"
fi

# 2) feeds（CI 在 apply 前执行；本地在 defconfig 前补齐）。标记幂等，FORCE_FEEDS=1 可强制重跑。
cd "$OW"
if [ ! -f /srv/.feeds-done ] || [ "${FORCE_FEEDS:-0}" = "1" ]; then
  echo "--- feeds update -a ---"
  ./scripts/feeds update -a
  echo "--- feeds install -a ---"
  ./scripts/feeds install -a
  touch /srv/.feeds-done
else
  echo "--- feeds already installed (marker /srv/.feeds-done), skip; FORCE_FEEDS=1 to rerun ---"
fi

# 3) defconfig（config.seed 已由 apply_all 拷为 .config）
echo "--- make defconfig ---"
make defconfig

# 4) 编译：清洗 PATH，避免继承 Windows /mnt/c 与 WorkBuddy shim（文档坑 #2）
export PATH="$OW/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
echo "--- make -j$JOBS  (full log: /srv/build.log) ---"
set +e
make -j"$JOBS" 2>&1 | tee /srv/build.log
RC=${PIPESTATUS[0]}
set -e
cp -f /srv/build.log "$LOGDIR/wsl-make.log" 2>/dev/null || true
echo "make rc=$RC (full make log: $LOGDIR/wsl-make.log)"
if [ "$RC" -ne 0 ]; then
  echo "===== BUILD FAILED, last 60 lines of /srv/build.log ====="
  tail -60 /srv/build.log
  exit "$RC"
fi

# 5) 收集产物到 Windows 侧 ops/firmware
echo "--- build artifacts ---"
ls -lh "$OW/bin/targets/realtek/rtl960x/" | tee "$LOGDIR/wsl-artifacts.txt"
cp -f "$OW/bin/targets/realtek/rtl960x/"*sysupgrade.bin "$FWOUT/" 2>/dev/null || true
cp -f "$OW/bin/targets/realtek/rtl960x/"*initramfs-kernel.bin "$FWOUT/" 2>/dev/null || true
echo "--- copied to $FWOUT ---"
ls -lh "$FWOUT"
echo "===== [$(date '+%F %T')] BUILD DONE ====="
