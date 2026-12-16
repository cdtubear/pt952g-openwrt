#!/bin/sh
set -e
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
# append directly to kernel .config then olddefconfig to resolve deps
grep -q '^CONFIG_KEYBOARD_GPIO=y$' "$K/.config" || echo 'CONFIG_KEYBOARD_GPIO=y' >> "$K/.config"
cd "$K"
# use the kernel's own scripts/config to set it, then syncconfig
scripts/config --enable KEYBOARD_GPIO 2>/dev/null || true
make olddefconfig > /tmp/olddefconfig.log 2>&1
echo "=== after olddefconfig ==="
grep -nE 'CONFIG_KEYBOARD_GPIO|CONFIG_GPIOLIB=y|CONFIG_INPUT_KEYBOARD' .config
echo "=== make gpio_keys.o directly ==="
make drivers/input/keyboard/gpio_keys.o 2>&1 | tail -5
ls -la drivers/input/keyboard/gpio_keys.o 2>/dev/null || echo NO
