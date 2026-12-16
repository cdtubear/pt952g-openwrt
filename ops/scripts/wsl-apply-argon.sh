#!/bin/sh
set -e
cd /srv/openwrt
echo "=== sync files (theme script etc) ==="
cp -a /mnt/d/project/laipu/pt952g-openwrt/files/. /srv/openwrt/files/
chmod +x /srv/openwrt/files/etc/uci-defaults/* 2>/dev/null || true
echo "=== apply config.seed (argon) ==="
tr -d '\r' < /mnt/d/project/laipu/pt952g-openwrt/rtl960x/config.seed > .config
echo "=== feeds refresh so argon Makefile is visible ==="
./scripts/feeds update luci >/dev/null 2>&1 || true
./scripts/feeds install -a -p luci >/dev/null 2>&1 || true
echo "=== defconfig ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make defconfig > /srv/defconfig-argon.log 2>&1
echo DEFCONFIG_EXIT=$?
echo "=== theme config after defconfig ==="
grep -E 'CONFIG_PACKAGE_luci-theme|CONFIG_LUCI_LANG_zh_Hans|CONFIG_PACKAGE_luci=y' .config
