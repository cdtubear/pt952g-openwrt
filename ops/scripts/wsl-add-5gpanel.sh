#!/bin/sh
set -e
cd /srv/openwrt
echo "=== copy local luci app ==="
cp -a /mnt/d/project/laipu/pt952g-openwrt/rtl960x/packages/. /srv/openwrt/package/
chmod +x /srv/openwrt/package/luci-app-5gpanel/root/etc/init.d/* 2>/dev/null || true
echo "=== apply config.seed ==="
tr -d '\r' < /mnt/d/project/laipu/pt952g-openwrt/rtl960x/config.seed > .config
echo "=== defconfig ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make defconfig > /srv/defconfig-5gpanel.log 2>&1
echo DEFCONFIG_EXIT=$?
echo "=== package selection ==="
grep -E 'CONFIG_PACKAGE_luci-app-5gpanel|CONFIG_PACKAGE_socat|CONFIG_PACKAGE_luci-theme-argon|CONFIG_PACKAGE_luci-theme-bootstrap' .config
