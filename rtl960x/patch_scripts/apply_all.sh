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
cat "$REPO/rtl960x/device.mk" >> "$KDIR/image/rtl960x.mk"
# strip CR so kconfig/defconfig parse every symbol (seed may be CRLF on Windows)
tr -d '\r' < "$REPO/rtl960x/config.seed" > "$OW/.config"

# --- 1b. Argon LuCI theme (not in main luci feed) -------------------------
# Argon is the only user-facing theme. Clone pinned source into package/ so
# defconfig can resolve CONFIG_PACKAGE_luci-theme-argon=y on a fresh tree.
if [ ! -d "$OW/package/luci-theme-argon/Makefile" ]; then
  echo "== cloning luci-theme-argon =="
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

# Remove failed WiFi/PCIe experiment files (user requirement: no on-board WiFi).
rm -f "$KDIR/files-6.18/drivers/phy/realtek/phy-rtk-pcie.c"
rm -f "$KDIR/files-6.18/drivers/pci/controller/pcie-realtek.c"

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
# rtl960x_dsa.patch patches files-6.18/.../rtl960x_dsa.c; we already copied the
# final .c from files overlay, so do NOT apply the .patch as well (conflict).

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
for s in CONFIG_EXT4_FS CONFIG_EXT4_FS_POSIX_ACL CONFIG_EXT4_FS_SECURITY \
         CONFIG_JBD2 CONFIG_MBCACHE CONFIG_CRC16; do append_cfg "$s"; done
# watchdog-based real hardware reboot
for s in CONFIG_REALTEK_OTTO_WDT CONFIG_WATCHDOG_CORE; do append_cfg "$s"; done
# GPIO LEDs + reset button + serial console.
# NOTE: CONFIG_KEYBOARD_GPIO sits inside `if INPUT_KEYBOARD` and depends on
# CONFIG_GPIOLIB. This kernel's target config shipped only GPIOLIB_LEGACY=y
# and no INPUT_KEYBOARD, so gpio-keys was silently dropped by Kconfig (no
# reset key input device). All three parents must be enabled.
for s in CONFIG_GPIOLIB CONFIG_INPUT_KEYBOARD CONFIG_LEDS_GPIO CONFIG_KEYBOARD_GPIO CONFIG_INPUT_EVDEV CONFIG_DEVMEM; do append_cfg "$s"; done

disable_cfg() {
  local sym="$1"
  if grep -qE "^${sym}=" "$CFGFILE"; then
    sed -i -E "s/^${sym}=.*$/# ${sym} is not set/" "$CFGFILE"
  fi
}
# On-board PCIe WiFi is deliberately disabled: its driver sources
# (phy-rtk-pcie.c / pcie-realtek.c) are removed above, so the enabling
# symbols MUST be turned off or the kernel build fails with
#   No rule to make target 'drivers/phy/realtek/phy-rtk-pcie.o'
for s in CONFIG_PCIE_REALTEK CONFIG_PHY_RTK_PCIEPHY; do disable_cfg "$s"; done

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

echo "== apply_all: done =="
