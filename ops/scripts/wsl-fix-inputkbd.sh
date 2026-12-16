#!/bin/sh
set -e
CFGFILE=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
# KEYBOARD_GPIO lives inside `if INPUT_KEYBOARD` menu block -> must enable parent too
for sym in CONFIG_INPUT_KEYBOARD CONFIG_GPIOLIB CONFIG_KEYBOARD_GPIO; do
  grep -q "^${sym}=y$" "$CFGFILE" || echo "${sym}=y" >> "$CFGFILE"
done
echo "=== target config symbols ==="
grep -nE 'INPUT_KEYBOARD|KEYBOARD_GPIO|CONFIG_GPIOLIB=y' "$CFGFILE"
# force kernel reconfig via OpenWrt build system (it regenerates .config from target config)
rm -f "$K/.configured"
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build12.log 2>&1
echo BUILD_EXIT=$?
echo "=== kernel .config ==="
grep -nE 'CONFIG_INPUT_KEYBOARD|CONFIG_KEYBOARD_GPIO|CONFIG_GPIOLIB=y' "$K/.config"
echo "=== gpio_keys.o ==="
ls -la "$K/drivers/input/keyboard/gpio_keys.o" 2>/dev/null || echo NO
