#!/bin/sh
# Root-fix for the endless "(NEW) option" syncconfig failures: take the
# kernel's own fully-resolved .config (olddefconfig) and use it as the target
# config, so every symbol has an explicit value and no interactive prompt.
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
TC=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
cd "$K"
echo "=== olddefconfig on current .config (has our WiFi symbols) ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make olddefconfig > /srv/kcfg-olddef.log 2>&1
echo OLDDEF_EXIT=$?
grep -E 'CONFIG_RTL8192EE|CONFIG_CFG80211=y|CONFIG_MAC80211=y|CONFIG_PCIE_REALTEK' .config
# verify no NEW prompts remain by running syncconfig once
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make syncconfig > /srv/kcfg-sync.log 2>&1
echo SYNCCONFIG_EXIT=$?
grep -c '(NEW)' /srv/kcfg-sync.log

echo "=== install resolved config as target config ==="
cp .config "$TC"
cp .config /srv/config-wifi-resolved.full
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi-final.log 2>&1
echo BUILD_EXIT=$?
tail -4 /srv/full-build-wifi-final.log
