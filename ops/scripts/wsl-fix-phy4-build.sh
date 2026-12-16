#!/bin/sh
F=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67/drivers/net/dsa/rtl960x/rtl960x_dsa.c
sed -i 's/^#define RTL960X_PHYADDRMAX\t\t3$/#define RTL960X_PHYADDRMAX\t\t4/' "$F"
grep -n 'RTL960X_PHYADDRMAX' "$F" | head -3
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 target/linux/compile > /srv/kernel-fix-phy4.log 2>&1
echo KERNEL_EXIT=$?
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-fix-phy4.log 2>&1
echo FULL_EXIT=$?
ls -la /srv/openwrt/bin/targets/realtek/rtl960x/
