#!/bin/sh
set -e
cd /srv/openwrt
cp .config /srv/config-before-luci.bak
echo "=== apply config.seed (with LuCI) as .config ==="
tr -d '\r' < /mnt/d/project/laipu/pt952g-openwrt/rtl960x/config.seed > .config
echo "=== sync apply_all's target config fixes already in tree; defconfig ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make defconfig > /srv/defconfig-luci.log 2>&1
echo DEFCONFIG_EXIT=$?
echo "=== LuCI config after defconfig ==="
grep -E 'CONFIG_PACKAGE_luci=y|CONFIG_LUCI_LANG_zh_Hans=y|CONFIG_PACKAGE_luci-theme-material=y|CONFIG_PACKAGE_uhttpd=y' .config
echo "=== gpio keys config still present? ==="
grep -E 'CONFIG_INPUT_KEYBOARD=y|CONFIG_KEYBOARD_GPIO=y' /srv/openwrt/target/linux/realtek/rtl960x/config-6.18
