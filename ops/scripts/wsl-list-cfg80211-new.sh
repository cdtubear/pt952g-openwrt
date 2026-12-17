#!/bin/sh
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
# list all bool/tristate config symbols under cfg80211/mac80211 Kconfig menus
echo "=== net/wireless Kconfig symbols ==="
grep -E '^config ' "$K/net/wireless/Kconfig" 2>/dev/null | awk '{print $2}'
echo "=== mac80211 Kconfig symbols ==="
grep -E '^config ' "$K/net/mac80211/Kconfig" 2>/dev/null | awk '{print $2}'
echo "=== currentlyset in .config ==="
grep -E 'CONFIG_(NL80211|CFG80211|MAC80211)' "$K/.config" | head -30
