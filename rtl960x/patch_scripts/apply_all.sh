#!/bin/sh
# Apply all PT952G patches to a freshly cloned OpenWrt tree.
# Called by .github/workflows/build.yml from the repo root; $1 = openwrt dir.
set -e

OW="${1:-openwrt}"
REPO="$(pwd)"   # this repo root (workflow runs from checkout root)
KDIR="$OW/target/linux/realtek"

echo "== apply_all: OpenWrt=$OW repo=$REPO =="

# --- 1. Board DTS, device definition, config seed -------------------------
cp "$REPO/rtl960x/rtl9603_yhtc_pt952g.dts" "$KDIR/dts/"
# Idempotent device definition: only append if not already present. Re-running
# apply_all on an already-patched tree previously appended device.mk twice,
# producing a stitched line ("TARGET_DEVICES += yhtc_pt952gdefine Device/...")
# and `empty variable name` at prereq. (2026-12-17)
if ! grep -q '^define Device/yhtc_pt952g' "$KDIR/image/rtl960x.mk"; then
  printf '\n' >> "$KDIR/image/rtl960x.mk"
  tr -d '\r' < "$REPO/rtl960x/device.mk" >> "$KDIR/image/rtl960x.mk"
fi
# strip CR so kconfig/defconfig parse every symbol (seed may be CRLF on Windows)
tr -d '\r' < "$REPO/rtl960x/config.seed" > "$OW/.config"

# --- 1b. Argon LuCI theme (not in main luci feed) -------------------------
# Argon is the only user-facing theme. Clone pinned source into package/ so
# defconfig can resolve CONFIG_PACKAGE_luci-theme-argon=y on a fresh tree.
if [ ! -f "$OW/package/luci-theme-argon/Makefile" ]; then
  echo "== cloning luci-theme-argon =="
  # A previous partial clone may leave a non-empty dir without Makefile;
  # remove it first so git clone does not abort on re-run.
  rm -rf "$OW/package/luci-theme-argon"
  git clone --depth 1 https://github.com/jerrykuku/luci-theme-argon.git \
    "$OW/package/luci-theme-argon"
fi

# --- 1c. local LuCI apps (5G management panel) -----------------------------
if [ -d "$REPO/rtl960x/packages" ]; then
  echo "== copying local LuCI apps =="
  cp -a "$REPO/rtl960x/packages/." "$OW/package/"
fi

# --- 2. files-6.18 overlay (drivers compiled into kernel) -----------------
# These are copied into target/linux/realtek/files-6.18/ and get overlaid into
# the kernel build tree on every `make ... prepare`.
mkdir -p "$KDIR/files-6.18"
cp -a "$REPO/rtl960x/patches/kernel-6.18/files-6.18/." "$KDIR/files-6.18/"

# On-board RTL8192ER WiFi (PCIe port0) re-enabled 2026-12-16:
# keep phy-rtk-pcie.c overlay (the PHY needs the gen1x1/REGMAP_ENDIAN_BIG fix
# to link at 2.5GHz); PCIe config symbols stay enabled in config-6.18.
# Under CONFIG_SWAP_IO_SPACE the PCIe PHY MMIO regmap MUST swap back
# (REGMAP_ENDIAN_BIG) or MDIO DONE polls time out -> phy_init -145 -> no link.
# Also ENABLE_LTSSM_BIT must be set on reset release or LTSSM stays in DETECT.
# These were lost once on 2026-12-16 (pristine overlay) -> PCIe dead; verify:
PHY_OV="$KDIR/files-6.18/drivers/phy/realtek/phy-rtk-pcie.c"
grep -q 'val_format_endian = REGMAP_ENDIAN_BIG' "$PHY_OV" \
  || echo "WARN: PCIe PHY overlay missing REGMAP_ENDIAN_BIG -> phy_init -145"
grep -q 'PHY_RESET_BIT | ENABLE_LTSSM_BIT' "$PHY_OV" \
  || echo "WARN: PCIe PHY overlay missing ENABLE_LTSSM_BIT -> no link"

# Our files-6.18/drivers/watchdog/realtek_otto_wdt.c overlay already contains
# the upstream v7.x otto-wdt changes (PHASE2 underflow fix, clock enable,
# regmap API) PLUS the PT952G fixes (REGMAP_ENDIAN_BIG, SOC reset, nosync).
# The files overlay is copied BEFORE patches are applied, so those upstream
# patches would fail to apply -> drop them from the target patch set.
rm -f "$KDIR"/patches-6.18/034-01-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/034-02-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/035-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/038-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/034-01-v7.2-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/034-02-v7.2-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/035-v7.3-watchdog-realtek-otto-*.patch \
      "$KDIR"/patches-6.18/038-v7.4-watchdog-realtek_otto-*.patch

# --- 3. kernel patches (patches-6.18) ------------------------------------
mkdir -p "$KDIR/patches-6.18"
for p in "$REPO"/rtl960x/patches/kernel-6.18/patches-6.18/*.patch; do
	[ -f "$p" ] || continue
	cp "$p" "$KDIR/patches-6.18/"
done
# 827/828/830/831 modify generic kernel files (arch/mips, drivers/reset,
# drivers/mtd/nand, drivers/spi/nand) -> they belong to generic patches, not
# target patches. Copy to both so the build picks them up regardless of layout.
mkdir -p "$OW/target/linux/generic/hack-6.18"
for p in "$REPO"/rtl960x/patches/kernel-6.18/*.patch; do
	[ -f "$p" ] || continue
	cp "$p" "$OW/target/linux/generic/hack-6.18/" || true
done

# --- 4. DSA patch (LAN 4-port) -------------------------------------------
# The upstream rtl960x DSA driver defaults PHYADDRMAX=3 and caps only ports
# 0..3, but PT952G's four copper GPHYs are mdio 1..4 on ports 1..4. Without
# this the switch probe fails (-5, "unable to register MDIO bus ...user_mii")
# and LAN never comes up. We ship the FIXED rtl960x_dsa.c in the files overlay
# (PHYADDRMAX=4, "case 0 ... 4"); step 2 copies it over. This was lost once on
# 2026-12-16 when a full kernel rebuild re-copied the pristine upstream file
# -> regression. Do NOT apply the old rtl960x_dsa.patch on top (it targets an
# older driver layout and conflicts). Verify the overlay copy is the fixed one:
grep -q 'RTL960X_PHYADDRMAX.*4' "$KDIR/files-6.18/drivers/net/dsa/rtl960x/rtl960x_dsa.c" \
  || echo "WARN: DSA overlay not fixed (PHYADDRMAX != 4), LAN will fail"

# --- 5. rtl960x kernel config (incremental symbols only) -----------------
# Do NOT replace the whole config-6.18: the golden snapshot was dumped from an
# older upstream tree and contains stale symbols that break current kernels
# ("target/linux failed to build"). Instead keep upstream's config as the base
# and append only the delta symbols the PT952G overlay actually needs.
CFGFILE="$KDIR/rtl960x/config-6.18"
# Normalize line endings: target config may be CRLF; a trailing CR makes
# kconfig treat e.g. "CONFIG_KEYBOARD_GPIO=y\r" as an unknown symbol.
tr -d '\r' < "$CFGFILE" > "${CFGFILE}.lf" && mv "${CFGFILE}.lf" "$CFGFILE"
append_cfg() {
  local sym="$1"
  if grep -qE "^#? *${sym}(=|$)" "$CFGFILE"; then
    # Enable: turn "# X is not set" or "X=<old>" into "X=y"
    sed -i -E "s/^# *${sym} is not set$/${sym}=y/" "$CFGFILE"
    sed -i -E "s/^${sym}=.*$/${sym}=y/" "$CFGFILE"
  else
    echo "${sym}=y" >> "$CFGFILE"
  fi
}
# ext4 writable overlay (jffs2 gives error -77 on this SPI-NAND)
# NOTE: append_cfg writes to rtl960x/config-6.18 (kernel config layer), which
# is the correct layer. Do NOT use CONFIG_KERNEL_EXT4_FS in the top-level
# .config -- that symbol does not exist in OpenWrt Config-kernel.in and gets
# dropped by oldconfig. kmod-fs-ext4 (KCONFIG=CONFIG_EXT4_FS+CONFIG_JBD2) and
# e2fsprogs (mkfs.ext4) are enabled in the top-level .config separately.
for s in CONFIG_EXT4_FS CONFIG_EXT4_FS_POSIX_ACL CONFIG_EXT4_FS_SECURITY \
         CONFIG_JBD2 CONFIG_MBCACHE CONFIG_CRC16; do append_cfg "$s"; done
# USB host: USB_SUPPORT is an upstream generic default that is explicitly
# "# ... is not set"; forcing =y in the subtarget config makes it stick.
# (CONFIG_KERNEL_USB_SUPPORT in top-level .config is NOT a valid symbol.)
append_cfg CONFIG_USB_SUPPORT
# Pin the PHY Kconfig NEW options so non-interactive syncconfig does not hang
# when USB_SUPPORT is enabled (2026-12-17 ext4 build lesson).
for s in PHY_RTK_RTD_USB2PHY PHY_RTK_RTD_USB3PHY; do
  grep -qE "^#? *CONFIG_${s}(=| )" "$CFGFILE" || echo "# CONFIG_${s} is not set" >> "$CFGFILE"
done
# watchdog-based real hardware reboot
for s in CONFIG_REALTEK_OTTO_WDT CONFIG_WATCHDOG_CORE; do append_cfg "$s"; done
# GPIO LEDs + reset button + serial console.
# NOTE: CONFIG_KEYBOARD_GPIO sits inside `if INPUT_KEYBOARD` and depends on
# CONFIG_GPIOLIB. This kernel's target config shipped only GPIOLIB_LEGACY=y
# and no INPUT_KEYBOARD, so gpio-keys was silently dropped by Kconfig (no
# reset key input device). All three parents must be enabled.
for s in CONFIG_GPIOLIB CONFIG_INPUT_KEYBOARD CONFIG_LEDS_GPIO CONFIG_KEYBOARD_GPIO CONFIG_INPUT_EVDEV CONFIG_DEVMEM; do append_cfg "$s"; done

# On-board RTL8192ER 2.4G WiFi (PCIe port0), brought up 2026-12-16.
# WiFi is enabled as OpenWrt kmod packages (kmod-rtl8192ee etc.) selected via
# config.seed - do NOT hand-enable CFG80211/MAC80211 here: the mac80211 kmod
# Makefile opens all needed kernel symbols with the correct =m values, and
# hand-setting =y triggers non-interactive syncconfig "(NEW)" failures.

disable_cfg() {
  local sym="$1"
  if grep -qE "^${sym}=" "$CFGFILE"; then
    sed -i -E "s/^${sym}=.*$/# ${sym} is not set/" "$CFGFILE"
  fi
}
# PCIe/WiFi: CONFIG_PCIE_REALTEK + CONFIG_PHY_RTK_PCIEPHY stay enabled for the
# on-board RTL8192ER. The phy-rtk-pcie.c overlay is present so the kernel
# builds cleanly (no "No rule to make target phy-rtk-pcie.o").
append_cfg CONFIG_PCIE_REALTEK
append_cfg CONFIG_PHY_RTK_PCIEPHY
# CFG80211 exposes new Kconfig symbols; non-interactive syncconfig fails on any
# un-answered "(NEW)" option, so pin optional ones off explicitly.
disable_cfg CONFIG_NL80211_TESTMODE

# --- 5a. PCIe/WiFi fixes: authoritative port from Realtek GPL + v6 --------
# (2026-12-17) Board bring-up uses the full stock rtk_pcie_reset() sequence
# (MDIO reset on pcie_misc + MAC reset on IP_SEL + stock PHY table + raw MMIO
# link poll) -- see docs/PT952G-WiFi逆向分析笔记.md section 8. Copy the
# PCIe controller driver and big-endian rtlwifi efuse patch into the tree.
PCI_DST="$OW/target/linux/realtek/files-6.18/drivers/pci/controller/pcie-realtek.c"
[ -f "$REPO/rtl960x/patches/kernel-6.18/files-6.18/drivers/pci/controller/pcie-realtek.c" ] && \
  cp "$REPO/rtl960x/patches/kernel-6.18/files-6.18/drivers/pci/controller/pcie-realtek.c" "$PCI_DST"
# big-endian efuse fix (big-endian MIPS byte-swaps EEPROM ID -> no beacon)
mkdir -p "$OW/package/kernel/mac80211/patches/rtl"
cp "$REPO/rtl960x/patches/mac80211/999-rtlwifi-efuse-big-endian.patch" \
   "$OW/package/kernel/mac80211/patches/rtl/999-rtlwifi-efuse-big-endian.patch"
# default LAN IP 192.168.5.1 (1.1 conflicts with LAN) - files overlay
cp "$REPO/files/etc/config/network" "$OW/files/etc/config/network"
cp "$REPO/files/etc/config/dhcp" "$OW/files/etc/config/dhcp"

# --- 5b. RTL8192EE kmod definition (not in upstream 6.18) ------------------
# Upstream dropped the rtl8192ee kmod; add it so kmod-rtl8192ee from
# config.seed can be selected and OpenWrt handles all kernel config symbols.
#
# IMPORTANT (KLIB fix, 2026-12-16): the KernelPackage eval MUST be placed in
# mac80211/Makefile AFTER the `define Build/Compile` (~line 377). Putting the
# eval in realtek.mk (included at line 98) makes it capture the default
# Build/Compile without KLIB_BUILD -> backports fails with "kernel headers
# are incomplete". Also need a config- mapping (so CPTCFG_RTL8192EE=m emits
# rtl8192ee.ko) and +kmod-rtlwifi-btcoexist (rtl8192ee.ko links btcoexist.ko).
KMODF="$OW/package/kernel/mac80211/realtek.mk"
MKMF="$OW/package/kernel/mac80211/Makefile"
# remove any legacy misplaced eval first
[ -f "$KMODF" ] && sed -i '\#^$(eval $(call KernelPackage,rtl8192ee))$#d' "$KMODF"
[ -f "$MKMF" ] && sed -i '\#^$(eval $(call KernelPackage,rtl8192ee))$#d' "$MKMF"
if [ -f "$KMODF" ] && ! grep -q 'KernelPackage/rtl8192ee' "$KMODF"; then
  # add to PKG_DRIVERS
  python3 - "$KMODF" <<'PY'
import sys
p=sys.argv[1]; s=open(p).read()
old='\trtw89-8922ae rtw89-8922au\n'
new='\trtw89-8922ae rtw89-8922au \\\n\trtl8192ee\n'
if old in s and '\trtl8192ee\n' not in s:
    s=s.replace(old,new,1)
old2='config-$(call config_package,rtl8821ae) += RTL8821AE\n'
new2=old2+'config-$(call config_package,rtl8192ee) += RTL8192EE\n'
if old2 in s and 'config_package,rtl8192ee' not in s:
    s=s.replace(old2,new2,1)
open(p,'w').write(s)
PY
  cat >> "$KMODF" <<'EOF'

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
# eval in Makefile after mac80211 eval (correct KLIB capture point)
if [ -f "$MKMF" ] && ! grep -q '^$(eval $(call KernelPackage,rtl8192ee))$' "$MKMF"; then
  sed -i '/^$(eval $(call KernelPackage,mac80211))$/a $(eval $(call KernelPackage,rtl8192ee))' "$MKMF"
fi

# --- 6. fstools ext4 identification patch --------------------------------
mkdir -p "$OW/package/system/fstools/patches"
cp "$REPO/rtl960x/patches/100-mtd-identify-ext4.patch" "$OW/package/system/fstools/patches/" || true

# --- 7. Inject PT952G sysupgrade support into platform.sh -----------------
python3 "$REPO/rtl960x/patch_scripts/inject_sysupgrade.py" \
	"$OW/target/linux/realtek/base-files/lib/upgrade/platform.sh"

# --- 8. Rootfs overlay files (uci-defaults, hotplug) ----------------------
# OpenWrt merges <source-root>/files/ into the target rootfs. Copy ours there.
mkdir -p "$OW/files"
cp -a "$REPO/files/." "$OW/files/"
chmod +x "$OW/files/etc/uci-defaults/"* "$OW/files/etc/hotplug.d/usb/"* "$OW/files/etc/init.d/"* 2>/dev/null || true

# --- 9. ext4 overlay build-id --------------------------------------------
# A content hash of the things that determine the rootfs_data layout / overlay
# logic. 79_pt952g_ext4_overlay compares this against the U-Boot env record;
# a mismatch (i.e. a newly flashed image) forces ONE reformat of mtd8, so the
# ext4 overlay never silently falls back to tmpfs after sysupgrade.
BUILD_ID=$(cat "$REPO/rtl960x/config.seed" "$REPO/files/lib/preinit/79_pt952g_ext4_overlay" 2>/dev/null | md5sum | cut -c1-16)
echo "$BUILD_ID" > "$OW/files/etc/pt952g-overlay-build-id"
echo "== apply_all: overlay build-id=$BUILD_ID =="

echo "== apply_all: done =="
