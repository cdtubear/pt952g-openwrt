#!/bin/bash
# =============================================================================
# PT952G 本地 WSL2 编译环境 - 阶段 2：拉取 OpenWrt 源码到 WSL ext4 (/srv/openwrt)
# 关键：源码必须放在 WSL 的 ext4 虚拟磁盘内（D:\WSL\Ubuntu-D\ext4.vhdx），
#       绝不能放在 /mnt/d（NTFS/9p 会慢 5-10 倍且符号链接/权限出问题）。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/02-fetch-source.sh
# =============================================================================
set -euo pipefail
LOG=/mnt/d/project/laipu/pt952g-openwrt/ops/logs/wsl-fetch.log
mkdir -p "$(dirname "$LOG")"
exec > >(tee -a "$LOG") 2>&1

echo "===== [$(date '+%F %T')] fetch source start ====="
SRC=/srv/openwrt
mkdir -p /srv

if [ -f "$SRC/Makefile" ]; then
  echo "== $SRC already has Makefile; skip clone =="
  if [ -d "$SRC/.git" ]; then git -C "$SRC" log --oneline -1; fi
  echo "===== fetch source SKIP (already present) ====="
  exit 0
fi

clone_via() {
  local url="$1"
  echo "--- try git clone (depth=1): $url"
  if timeout 1200 git clone --depth 1 "$url" "$SRC"; then
    echo "CLONE_OK $url"
    return 0
  else
    echo "CLONE_FAIL $url"
    rm -rf "$SRC"
    return 1
  fi
}

# 1) 直连 GitHub；2) ghfast 镜像；3) gh-proxy 镜像
if clone_via "https://github.com/openwrt/openwrt.git"; then
  :
elif clone_via "https://ghfast.top/https://github.com/openwrt/openwrt.git"; then
  :
elif clone_via "https://gh-proxy.com/https://github.com/openwrt/openwrt.git"; then
  :
else
  echo "== git clone all failed; fallback to codeload tarball =="
  TARBALL=/srv/openwrt-main.tar.gz
  mkdir -p "$SRC"
  OK=0
  for base in \
    "https://codeload.github.com/openwrt/openwrt/tar.gz/refs/heads/main" \
    "https://ghfast.top/https://codeload.github.com/openwrt/openwrt/tar.gz/refs/heads/main" \
    "https://gh-proxy.com/https://codeload.github.com/openwrt/openwrt/tar.gz/refs/heads/main"; do
    echo "--- download tarball: $base"
    if timeout 1200 curl -fL --retry 2 -o "$TARBALL" "$base"; then
      tar -xzf "$TARBALL" -C "$SRC" --strip-components=1
      rm -f "$TARBALL"
      echo "TARBALL_OK $base"
      OK=1
      break
    fi
  done
  [ "$OK" = "1" ] || { echo "FATAL: all source fetch methods failed"; exit 1; }
fi

echo "== verify source tree =="
ls -la "$SRC/Makefile"
if [ -d "$SRC/.git" ]; then git -C "$SRC" log --oneline -1; fi
echo "===== [$(date '+%F %T')] fetch source DONE ====="
