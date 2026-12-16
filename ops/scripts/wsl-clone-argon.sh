#!/bin/sh
set -e
cd /srv/openwrt/package
if [ -d luci-theme-argon ]; then
  echo "argon dir exists, pulling"
  cd luci-theme-argon && git pull --ff-only 2>&1 | tail -3 && cd ..
else
  echo "cloning argon"
  git clone --depth 1 https://github.com/jerrykuku/luci-theme-argon.git luci-theme-argon 2>&1 | tail -5
fi
echo "=== version ==="
grep -E 'PKG_VERSION|PKG_RELEASE|PKG_SOURCE|PKG_PROVIDES' luci-theme-argon/Makefile | head -8
echo "=== package name / deps ==="
grep -E 'define Package/|DEPENDS' luci-theme-argon/Makefile | head -10
echo "=== ucode template? ==="
ls luci-theme-argon/ucode/template/themes/argon/ 2>/dev/null | head -5 || echo "no ucode template"
