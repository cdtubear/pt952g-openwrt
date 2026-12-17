#!/bin/sh
set -e
cd /srv/openwrt
echo "=== 1. sync board DTS (pcie0 enabled) ==="
cp /mnt/d/project/laipu/pt952g-openwrt/rtl960x/rtl9603_yhtc_pt952g.dts target/linux/realtek/dts/
echo "pcie0 status: $(grep -A1 '&pcie0 {' target/linux/realtek/dts/rtl9603_yhtc_pt952g.dts | grep status)"

echo "=== 2. sync files overlay (firmware + scripts) ==="
cp -a /mnt/d/project/laipu/pt952g-openwrt/files/. /srv/openwrt/files/
chmod +x /srv/openwrt/files/etc/uci-defaults/* 2>/dev/null || true
ls -la /srv/openwrt/files/lib/firmware/rtlwifi/rtl8192eefw.bin

echo "=== 3. sync watchdog (PHY reset in restart) ==="
cp /mnt/d/project/laipu/pt952g-openwrt/rtl960x/patches/kernel-6.18/files-6.18/drivers/watchdog/realtek_otto_wdt.c target/linux/realtek/files-6.18/drivers/watchdog/
grep -c '18b21008' target/linux/realtek/files-6.18/drivers/watchdog/realtek_otto_wdt.c

echo "=== 4. sync PCIe PHY driver ==="
mkdir -p target/linux/realtek/files-6.18/drivers/phy/realtek
cp /mnt/d/project/laipu/pt952g-openwrt/rtl960x/patches/kernel-6.18/files-6.18/drivers/phy/realtek/phy-rtk-pcie.c target/linux/realtek/files-6.18/drivers/phy/realtek/

echo "=== 5. apply config.seed + defconfig ==="
tr -d '\r' < /mnt/d/project/laipu/pt952g-openwrt/rtl960x/config.seed > .config
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make defconfig > /srv/defconfig-wifi.log 2>&1
echo DEFCONFIG_EXIT=$?
grep -E 'CONFIG_PACKAGE_(wpad-basic-mbedtls|iw)=|CONFIG_PACKAGE_luci=y' .config

echo "=== 6. append WiFi kernel symbols to target config ==="
CFGFILE=target/linux/realtek/rtl960x/config-6.18
tr -d '\r' < "$CFGFILE" > "${CFGFILE}.lf" && mv "${CFGFILE}.lf" "$CFGFILE"
for s in CONFIG_CFG80211 CONFIG_MAC80211 CONFIG_WLAN CONFIG_WLAN_VENDOR_REALTEK CONFIG_RTLWIFI CONFIG_RTLWIFI_PCI CONFIG_RTL8192EE CONFIG_RTLBTCOEXIST CONFIG_FW_LOADER CONFIG_PCIE_REALTEK CONFIG_PHY_RTK_PCIEPHY; do
  if grep -qE "^#? *${s}(=|$)" "$CFGFILE"; then
    sed -i -E "s/^# *${s} is not set$/${s}=y/" "$CFGFILE"
    sed -i -E "s/^${s}=.*$/${s}=y/" "$CFGFILE"
  else
    echo "${s}=y" >> "$CFGFILE"
  fi
done
grep -E 'CONFIG_CFG80211|CONFIG_MAC80211|CONFIG_RTL8192EE|CONFIG_PCIE_REALTEK' "$CFGFILE"

echo "=== 7. build ==="
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-wifi.log 2>&1
echo BUILD_EXIT=$?
