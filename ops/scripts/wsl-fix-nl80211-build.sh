#!/bin/sh
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
TC=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18
echo '# CONFIG_NL80211_TESTMODE is not set' >> "$TC"
if grep -q NL80211_TESTMODE "$K/.config"; then
  sed -i 's/^CONFIG_NL80211_TESTMODE=.*/# CONFIG_NL80211_TESTMODE is not set/' "$K/.config"
else
  echo '# CONFIG_NL80211_TESTMODE is not set' >> "$K/.config"
fi
grep -i nl80211_testmode "$K/.config"
rm -f "$K/.configured"
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi2.log 2>&1
echo BUILD_EXIT=$?
tail -4 /srv/full-build-wifi2.log
