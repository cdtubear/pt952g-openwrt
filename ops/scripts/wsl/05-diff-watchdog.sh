#!/bin/bash
# =============================================================================
# 对比项目 watchdog 覆盖文件 vs 上游内核原版/补丁后版本，决定修复方式。
# 只读：在 /tmp 临时目录操作，不改动 /srv/openwrt 与仓库。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/05-diff-watchdog.sh
# =============================================================================
set -u
OW=/srv/openwrt
REPO=/mnt/d/project/laipu/pt952g-openwrt
KVER=6.18.67
OV="$REPO/rtl960x/patches/kernel-6.18/files-6.18"
PDIR="$OW/target/linux/realtek/patches-6.18"
WDT_REL="drivers/watchdog/realtek_otto_wdt.c"

echo "===== [$(date '+%F %T')] diff watchdog overlay vs upstream ====="

echo "### A. project files-6.18 source files with CRLF"
find "$OV" -type f \( -name '*.c' -o -name '*.h' -o -name '*.dts' -o -name '*.dtsi' \) | while read -r f; do
  if file "$f" | grep -q CRLF; then echo "CRLF: ${f#$OV/}"; fi
done

echo "### B. extract pristine kernel watchdog from dl tarball"
TARBALL="$OW/dl/linux-$KVER.tar.xz"
ls -l "$TARBALL" 2>&1
TMP=$(mktemp -d)
tar -xJf "$TARBALL" -C "$TMP" --wildcards "*/$WDT_REL" 2>/dev/null
ORIG=$(find "$TMP" -name realtek_otto_wdt.c | head -1)
echo "pristine path: $ORIG"
[ -n "$ORIG" ] && file "$ORIG"

echo "### C. apply upstream 034-01 + 034-02 to a temp copy"
WORK="$TMP/work"
mkdir -p "$WORK/drivers/watchdog"
if [ -n "$ORIG" ]; then cp "$ORIG" "$WORK/$WDT_REL"; fi
( cd "$WORK" && patch -p1 --no-backup-if-mismatch < "$PDIR/034-01-v7.2-watchdog-realtek-otto-prevent-PHASE2-underflows.patch" 2>&1 | tail -4 )
( cd "$WORK" && patch -p1 --no-backup-if-mismatch < "$PDIR/034-02-v7.2-watchdog-realtek-otto-enable-clock-before-using-IO.patch" 2>&1 | tail -4 )
UP="$WORK/$WDT_REL"
[ -f "$UP" ] && file "$UP"

echo "### D. project overlay (LF-normalized) vs upstream-patched"
sed 's/\r$//' "$OV/$WDT_REL" > "$TMP/overlay-lf.c"
if [ -f "$UP" ]; then
  echo "diff line count: $(diff -u "$UP" "$TMP/overlay-lf.c" | wc -l)"
  echo "----- diff (upstream-patched  ->  project-overlay) -----"
  diff -u "$UP" "$TMP/overlay-lf.c" | head -140
else
  echo "upstream patched file missing; cannot compare"
fi

echo "### E. project overlay vs pristine kernel (what project changed)"
if [ -n "$ORIG" ]; then
  echo "overlay-vs-pristine diff lines: $(diff -u "$ORIG" "$TMP/overlay-lf.c" | wc -l)"
  diff -u "$ORIG" "$TMP/overlay-lf.c" | head -100
fi

rm -rf "$TMP"
echo "===== diff done ====="
