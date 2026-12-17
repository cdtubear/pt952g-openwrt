#!/bin/sh
# Direct approach: keep OpenWrt target config ORIGINAL (so its kconfig merge
# stays sane), and instead edit the kernel build .config directly, resolve
# with olddefconfig, then touch .configured so OpenWrt skips re-configuring.
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
TC=/srv/openwrt/target/linux/realtek/rtl960x/config-6.18

# 1) restore original target config (from git in openwrt tree)
cd /srv/openwrt
git checkout -- target/linux/realtek/rtl960x/config-6.18 2>/dev/null || \
  cp /srv/config-before-luci.bak target/linux/realtek/rtl960x/config-6.18
echo "target config restored: $(grep -c CFG80211 $TC) cfg80211 lines"

# 2) ensure kernel .config has WiFi symbols, then resolve all deps
cd "$K"
for s in CFG80211 MAC80211 WLAN WLAN_VENDOR_REALTEK RTLWIFI RTLWIFI_PCI RTL8192EE RTLBTCOEXIST PCIE_REALTEK PHY_RTK_PCIEPHY; do
  scripts/config --enable "$s"
done
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make olddefconfig > /srv/kcfg-direct-olddef.log 2>&1
echo OLDDEF=$?
grep -E 'CONFIG_RTL8192EE|CONFIG_CFG80211=y|CONFIG_MAC80211=y|CONFIG_PCIE_REALTEK' .config

# 3) mark configured so OpenWrt doesn't re-run kconfig; then build kernel
touch .configured
cd /srv/openwrt
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi-direct.log 2>&1
echo BUILD_EXIT=$?
tail -5 /srv/full-build-wifi-direct.log
