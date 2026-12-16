#!/bin/sh
set -e
# sync DTS (with &switch0 big-endian) into build tree
cp /mnt/d/project/laipu/pt952g-openwrt/rtl960x/rtl9603_yhtc_pt952g.dts /srv/openwrt/target/linux/realtek/dts/rtl9603_yhtc_pt952g.dts
grep -n 'big-endian' /srv/openwrt/target/linux/realtek/dts/rtl9603_yhtc_pt952g.dts | head -2
# patch DSA caps port range 0..3 -> 0..4 in build tree
F=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67/drivers/net/dsa/rtl960x/rtl960x_dsa.c
sed -i 's/^\tcase 0 \.\.\. 3:$/\tcase 0 ... 4:/' "$F"
grep -n 'case 0 ... 4\|RTL960X_PHYADDRMAX' "$F" | head -4
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 target/linux/compile > /srv/kernel-fix2.log 2>&1
echo KERNEL_EXIT=$?
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-fix2.log 2>&1
echo FULL_EXIT=$?
ls -la /srv/openwrt/bin/targets/realtek/rtl960x/*.bin
