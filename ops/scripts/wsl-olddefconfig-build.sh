#!/bin/sh
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
cd "$K"
echo "=== running kernel olddefconfig (fills all NEW symbols with defaults) ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make olddefconfig > /srv/kernel-olddefconfig.log 2>&1
echo OLDDEFCONFIG_EXIT=$?
grep -iE 'nl80211_testmode|developer_warnings' .config
cd /srv/openwrt
echo "=== build ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi3.log 2>&1
echo BUILD_EXIT=$?
tail -4 /srv/full-build-wifi3.log
