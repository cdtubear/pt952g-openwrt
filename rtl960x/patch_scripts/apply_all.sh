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
cat "$REPO/rtl960x/config.seed" > "$OW/.config"

# --- 2. files-6.18 overlay (drivers compiled into kernel) -----------------
# These are copied into target/linux/realtek/files-6.18/ and get overlaid into
# the kernel build tree on every `make ... prepare`.
mkdir -p "$KDIR/files-6.18"
cp -a "$REPO/rtl960x/patches/kernel-6.18/files-6.18/." "$KDIR/files-6.18/"

# Remove failed WiFi/PCIe experiment files (user requirement: no on-board WiFi).
rm -f "$KDIR/files-6.18/drivers/phy/realtek/phy-rtk-pcie.c"
rm -f "$KDIR/files-6.18/drivers/pci/controller/pcie-realtek.c"

# --- 3. kernel patches (patches-6.18) ------------------------------------
mkdir -p "$KDIR/patches-6.18"
for p in "$REPO"/rtl960x/patches/kernel-6.18/patches-6.18/*.patch; do
	[ -f "$p" ] || continue
	cp "$p" "$KDIR/patches-6.18/"
done
# 827/828/830 modify generic kernel files (arch/mips, drivers/reset, mtd/nand)
# -> they belong to generic patches, not target patches. Copy to both so the
# build picks them up regardless of upstream layout.
mkdir -p "$OW/target/linux/generic/hack-6.18"
for p in \
	"$REPO/rtl960x/patches/kernel-6.18/827-mips-rtl960x-enable-swap-io-space.patch" \
	"$REPO/rtl960x/patches/kernel-6.18/828-reset-simple-use-raw-accessors.patch" \
	"$REPO/rtl960x/patches/kernel-6.18/830-mtd-nand-ecc-realtek-regmap-big-endian.patch"; do
	[ -f "$p" ] || continue
	cp "$p" "$OW/target/linux/generic/hack-6.18/" || true
done

# --- 4. DSA patch (LAN 4-port) -------------------------------------------
# rtl960x_dsa.patch patches files-6.18/.../rtl960x_dsa.c; we already copied the
# final .c from files overlay, so do NOT apply the .patch as well (conflict).

# --- 5. rtl960x kernel config --------------------------------------------
# config-6.18 is the complete 326-line target kernel config from the golden
# build (contains EXT4/JBD2 for the overlay, DEVMEM, OTTO_WDT, USB PHY etc.).
# Replace the upstream target config with it verbatim.
cp "$REPO/rtl960x/patches/config-6.18" "$KDIR/rtl960x/config-6.18"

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
chmod +x "$OW/files/etc/uci-defaults/"* "$OW/files/etc/hotplug.d/usb/"* 2>/dev/null || true

echo "== apply_all: done =="
