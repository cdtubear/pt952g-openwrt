#!/bin/sh
# ============================================================================
# RTL8192EE (PT952G on-board WiFi) via OpenWrt standard kmod/backports path.
#
# This is the FIXED version. Root cause of the old "KLIB / kernel headers are
# incomplete" failure (diagnosed 2026-12-16):
#
#   mac80211's custom Build/Compile (which passes KLIB_BUILD/KLIB via MAKE_OPTS)
#   is defined at Makefile line ~377. All KernelPackage evals must therefore be
#   *after* that define. The old script put `$(eval $(call KernelPackage,
#   rtl8192ee))` inside realtek.mk, which is included at line 98 -- BEFORE the
#   define. So that one kmod captured Build/Compile/Default (no KLIB_BUILD) and
#   backports aborted with "Your kernel headers are incomplete/not installed".
#
#   Three fixes were applied and are reproduced below:
#     1. KernelPackage/rtl8192ee eval lives in Makefile AFTER the mac80211 eval
#        (line ~400), NOT in realtek.mk.
#     2. realtek.mk has a `config-$(call config_package,rtl8192ee) += RTL8192EE`
#        mapping and rtl8192ee in PKG_DRIVERS, so CPTCFG_RTL8192EE=m is set in
#        the backports allnoconfig and rtl8192ee.ko actually gets built.
#     3. DEPENDS includes +kmod-rtlwifi-btcoexist, because rtl8192ee.ko links
#        against btcoexist.ko (RTLBTCOEXIST); without it packaging fails with
#        "missing dependencies: btcoexist.ko".
#
# Verified 2026-12-16: full build EXIT=0, sysupgrade.bin contains all six
# wireless kmods + wpad-basic-mbedtls + hostapd-common.
# ============================================================================
set -e
cd /srv/openwrt

MK=package/kernel/mac80211/Makefile
F=package/kernel/mac80211/realtek.mk

# 1) clean any legacy/broken patching from previous attempts
#    - remove misplaced eval from realtek.mk if present
sed -i '\#^$(eval $(call KernelPackage,rtl8192ee))$#d' "$F"
#    - remove any eval from Makefile (we re-add at the correct spot below)
sed -i '\#^$(eval $(call KernelPackage,rtl8192ee))$#d' "$MK"

# 2) PKG_DRIVERS: add rtl8192ee (idempotent, append a continuation line)
if ! grep -qE '^\s+rtl8192ee\s*$' "$F"; then
  python3 - <<'PY'
p='package/kernel/mac80211/realtek.mk'
s=open(p).read()
old='\trtw89-8922ae rtw89-8922au\n'
new='\trtw89-8922ae rtw89-8922au \\\n\trtl8192ee\n'
assert old in s
open(p,'w').write(s.replace(old,new,1))
PY
fi

# 3) config- mapping so CPTCFG_RTL8192EE=m is emitted in backports .config
if ! grep -q 'config_package,rtl8192ee' "$F"; then
  sed -i '/config-$(call config_package,rtl8821ae)/a config-$(call config_package,rtl8192ee) += RTL8192EE' "$F"
fi

# 4) KernelPackage define + description (no eval here!)
if ! grep -q 'define KernelPackage/rtl8192ee' "$F"; then
cat >> "$F" <<'EOF'

define KernelPackage/rtl8192ee
  $(call KernelPackage/mac80211/Default)
  TITLE:=Realtek RTL8192EE/RTL8192ER PCIe 2.4G support
  DEPENDS+= +kmod-rtlwifi-pci +kmod-rtlwifi-btcoexist
  FILES:=$(PKG_BUILD_DIR)/drivers/net/wireless/realtek/rtlwifi/rtl8192ee/rtl8192ee.ko
  AUTOLOAD:=$(call AutoProbe,rtl8192ee)
endef

define KernelPackage/rtl8192ee/description
 Kernel support for Realtek RTL8192EE/RTL8192ER PCIe wireless (PT952G on-board WiFi)
endef
EOF
fi
# ensure btcoexist dep even if an old define exists
sed -i 's/^  DEPENDS+= +kmod-rtlwifi-pci$/  DEPENDS+= +kmod-rtlwifi-pci +kmod-rtlwifi-btcoexist/' "$F"

# 5) THE CRITICAL FIX: eval after the mac80211 KernelPackage eval
grep -q 'eval.*KernelPackage,rtl8192ee' "$MK" || \
  sed -i '/^$(eval $(call KernelPackage,mac80211))$/a $(eval $(call KernelPackage,rtl8192ee))' "$MK"

echo "=== sanity checks ==="
echo "eval in Makefile:   $(grep -c 'eval.*KernelPackage,rtl8192ee' $MK) (want 1)"
echo "eval in realtek.mk: $(grep -c '^$(eval $(call KernelPackage,rtl8192ee))$' $F) (want 0)"
echo "config mapping:     $(grep -c 'config_package,rtl8192ee' $F) (want 1)"
echo "btcoexist dep:      $(grep -c 'kmod-rtlwifi-btcoexist' $F) (want >=1)"

# 6) config.seed: ensure kmod packages selected
SEED=/mnt/d/project/laipu/pt952g-openwrt/rtl960x/config.seed
tr -d '\r' < "$SEED" > /tmp/seed.wifi
grep -q 'CONFIG_PACKAGE_kmod-rtl8192ee=y' /tmp/seed.wifi || \
  sed -i '/CONFIG_PACKAGE_iw=y/i CONFIG_PACKAGE_kmod-rtl8192ee=y\nCONFIG_PACKAGE_kmod-rtlwifi=y\nCONFIG_PACKAGE_kmod-rtlwifi-pci=y' /tmp/seed.wifi
cp /tmp/seed.wifi "$SEED"

# 7) defconfig + full build
tr -d '\r' < "$SEED" > .config
env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make defconfig > /srv/defconfig-kmod-wifi.log 2>&1
echo "DEFCONFIG=$?"
grep -E 'CONFIG_PACKAGE_(kmod-rtl8192ee|kmod-rtlwifi-btcoexist|kmod-rtlwifi-pci|iw|wpad-basic-mbedtls)=' .config

env PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin make -j14 > /srv/full-build-kmod-wifi.log 2>&1
echo "BUILD_EXIT=$?"
echo "KLIB_ERRORS=$(grep -c 'kernel headers are incomplete' /srv/full-build-kmod-wifi.log || true)"
tail -5 /srv/full-build-kmod-wifi.log
