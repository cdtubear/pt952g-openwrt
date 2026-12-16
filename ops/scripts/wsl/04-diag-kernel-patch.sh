#!/bin/bash
# =============================================================================
# 诊断 target/linux 034-01 watchdog 补丁失败（patch 报 different line endings）
# 只读检查，不修改任何文件。运行:
#   wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/04-diag-kernel-patch.sh
# =============================================================================
OW=/srv/openwrt
KDIR="$OW/target/linux/realtek"
P="$KDIR/patches-6.18/034-01-v7.2-watchdog-realtek-otto-prevent-PHASE2-underflows.patch"
KROOT="$OW/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67"
K="$KROOT/drivers/watchdog/realtek_otto_wdt.c"
REPO=/mnt/d/project/laipu/pt952g-openwrt

echo "===== [$(date '+%F %T')] diag kernel patch ====="

echo "### 1. patch file in /srv/openwrt (upstream clone)"
ls -l "$P" 2>&1
file "$P" 2>&1
echo "--- patch first 3 lines od (CR shows as \\r) ---"
head -3 "$P" | od -c | head -8

echo "### 2. git state of patches-6.18 (upstream vs overwritten)"
git -C "$OW" rev-parse HEAD 2>&1
git -C "$OW" status --short -- target/linux/realtek/patches-6.18/ 2>&1 | head -20
echo "--- last commit touching 034-01 ---"
git -C "$OW" log --oneline -1 -- target/linux/realtek/patches-6.18/034-01-v7.2-watchdog-realtek-otto-prevent-PHASE2-underflows.patch 2>&1 | head -3

echo "### 3. kernel target file in build_dir"
ls -l "$K" 2>&1
file "$K" 2>&1
echo "--- kernel lines 108-145 (cat -A, CR shows as ^M) ---"
sed -n '108,145p' "$K" 2>/dev/null | cat -A | head -45
echo "--- reject file ---"
ls -l "$K.rej" 2>&1
sed -n '1,45p' "$K.rej" 2>/dev/null

echo "### 4. project files-6.18 overlay watchdog?"
echo "--- in /srv/openwrt target files-6.18 ---"
find "$KDIR/files-6.18" -name 'realtek_otto_wdt.c' 2>/dev/null -exec sh -c 'echo "FOUND: $1"; file "$1"' _ {} \;
echo "--- in Windows repo overlay source ---"
find "$REPO/rtl960x/patches/kernel-6.18/files-6.18" -name 'realtek_otto_wdt.c' 2>/dev/null -exec sh -c 'echo "OVERLAY: $1"; file "$1"' _ {} \;

echo "### 5. project custom kernel patches dir (copied into patches-6.18)"
ls -l "$REPO/rtl960x/patches/kernel-6.18/patches-6.18/" 2>&1

echo "### 6. patches-6.18 order around 033/034"
ls "$KDIR/patches-6.18/" 2>/dev/null | sort | grep -E '^03[34]'

echo "### 7. kernel version locked by this OpenWrt tree"
grep -E '^LINUX_VERSION' "$OW/include/kernel-version.mk" 2>/dev/null | head

echo "### 8. does upstream git blob of 034-01 differ from working file?"
if [ -f "$P" ]; then
  git -C "$OW" show HEAD:target/linux/realtek/patches-6.18/034-01-v7.2-watchdog-realtek-otto-prevent-PHASE2-underflows.patch > /tmp/034-upstream.patch 2>/dev/null && {
    file /tmp/034-upstream.patch
    if cmp -s /tmp/034-upstream.patch "$P"; then echo "working patch == upstream HEAD blob"; else echo "WORKING PATCH DIFFERS FROM UPSTREAM"; diff -u /tmp/034-upstream.patch "$P" | head -30; fi
  } || echo "patch not in HEAD (maybe added locally)"
fi

echo "===== diag done ====="
