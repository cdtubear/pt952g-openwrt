#!/bin/sh
set -e
CFGFILE=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
# add GPIOLIB=y right after KEYBOARD_GPIO if not present
if grep -qE '^CONFIG_GPIOLIB=' "$CFGFILE"; then
  sed -i -E 's/^CONFIG_GPIOLIB=.*$/CONFIG_GPIOLIB=y/' "$CFGFILE"
else
  sed -i '/^CONFIG_KEYBOARD_GPIO=y$/a CONFIG_GPIOLIB=y' "$CFGFILE"
fi
echo "=== target config ==="
grep -E 'CONFIG_GPIOLIB|CONFIG_KEYBOARD_GPIO' "$CFGFILE"
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build10.log 2>&1
echo BUILD_EXIT=$?
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
echo "=== kernel .config after build ==="
grep -E 'CONFIG_GPIOLIB|CONFIG_KEYBOARD_GPIO' "$K/.config"
echo "=== gpio_keys in System.map ==="
grep -i 'gpio_keys' "$K/System.map" 2>/dev/null | head -3
