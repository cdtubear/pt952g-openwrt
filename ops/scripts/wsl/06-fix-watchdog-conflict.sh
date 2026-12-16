#!/bin/bash
# =============================================================================
# 本地 WSL 编译修复：files-6.18 下 watchdog 完整覆盖文件(含 PT952G regmap +
# SoC 硬复位定制) 与上游 034-01/034-02 补丁改同一文件，导致 patch 报
# "different line endings" / hunk FAILED。
# 注意：OpenWrt 补丁扫描会连 *.patch.disabled 一起应用，所以必须把冲突补丁
#       【移出 patches-6.18 目录】，而不是仅改后缀。
# 仅操作 /srv/openwrt 构建树（可重建），不修改 Windows 仓库源文件。幂等。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/06-fix-watchdog-conflict.sh
# =============================================================================
set -euo pipefail

OW=/srv/openwrt
KDIR="$OW/target/linux/realtek"
PDIR="$KDIR/patches-6.18"
FDIR="$KDIR/files-6.18"
DISABLED=/srv/disabled-patches
export FORCE_UNSAFE_CONFIGURE=1
export PATH="$OW/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

echo "===== [$(date '+%F %T')] 06 local fixups ====="
mkdir -p "$DISABLED"

# 1) 把与项目完整覆盖文件冲突的上游 watchdog 补丁移出补丁目录。
#    项目覆盖版已含 034-01 的 PHASE2 修复，并额外做了 regmap 改造与
#    PT952G 强制 SoC 硬复位（disable_irq_nosync + OTTO_WDT_MODE_SOC）。
for p in \
  "034-01-v7.2-watchdog-realtek-otto-prevent-PHASE2-underflows.patch" \
  "034-02-v7.2-watchdog-realtek-otto-enable-clock-before-using-IO.patch"; do
  src=""
  [ -f "$PDIR/$p" ] && src="$PDIR/$p"
  [ -f "$PDIR/$p.disabled" ] && src="$PDIR/$p.disabled"
  if [ -n "$src" ]; then
    mv -f "$src" "$DISABLED/$p"
    echo "moved out of patches dir: $p -> $DISABLED/"
  elif [ -f "$DISABLED/$p" ]; then
    echo "already moved: $p"
  else
    echo "WARN: patch not found: $p"
  fi
done

# 确认 patches-6.18 顶层已无 034-* 残留
echo "--- remaining 034* in patches-6.18 (should be empty) ---"
ls "$PDIR" | grep -E '^034' || echo "(none)"

# 2) files-6.18 覆盖源文件 CRLF -> LF（避免行尾导致 patch/编译异常）
if [ -d "$FDIR" ]; then
  find "$FDIR" -type f \( -name '*.c' -o -name '*.h' -o -name '*.dts' -o -name '*.dtsi' \) -print0 \
    | while IFS= read -r -d '' f; do
      if file "$f" | grep -q CRLF; then
        sed -i 's/\r$//' "$f"
        echo "LF-normalized: ${f#$FDIR/}"
      fi
    done
fi

# 3) 清理失败的 target/linux 内核构建树，强制下次 make 重新 prepare
echo "--- clean target/linux build tree ---"
cd "$OW"
if make target/linux/clean >/srv/clean-target.log 2>&1; then
  echo "make target/linux/clean ok"
else
  echo "make clean rc=$?; fallback rm build dir"
  rm -rf build_dir/target-mips_24kc_musl/linux-realtek_rtl960x
fi

echo "===== 06 fixups done ====="
