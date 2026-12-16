#!/bin/sh
set -e
CFGFILE=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
# strip CR from all lines (CRLF -> LF): kconfig cannot parse symbols with trailing \r
sed -i 's/\r$//' "$CFGFILE"
# ensure both symbols present
grep -q '^CONFIG_GPIOLIB=y$' "$CFGFILE" || echo 'CONFIG_GPIOLIB=y' >> "$CFGFILE"
grep -q '^CONFIG_KEYBOARD_GPIO=y$' "$CFGFILE" || echo 'CONFIG_KEYBOARD_GPIO=y' >> "$CFGFILE"
echo "=== target config (cat -A) ==="
grep -nE 'KEYBOARD_GPIO|CONFIG_GPIOLIB' "$CFGFILE" | cat -A
# force kernel reconfigure: remove configured stamp
rm -f "$K/.configured" "$K/.config.old"
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build11.log 2>&1
echo BUILD_EXIT=$?
echo "=== kernel .config ==="
grep -nE 'CONFIG_GPIOLIB=y|CONFIG_KEYBOARD_GPIO' "$K/.config"
echo "=== gpio_keys.o ==="
ls -la "$K/drivers/input/keyboard/gpio_keys.o" 2>/dev/null || echo NO
