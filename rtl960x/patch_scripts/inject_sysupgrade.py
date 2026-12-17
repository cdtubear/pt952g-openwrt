#!/usr/bin/env python3
"""
Inject PT952G raw-MTD sysupgrade support into OpenWrt's platform.sh.

PT952G has a RAW-MTD dual-bank layout (k0/r0 = bank A stock, k1/rootfs = bank B),
NOT UBI volumes. Upstream's generic nand_do_upgrade() assumes a UBI "ubi"
partition and would create/flash UBI volumes into the wrong place, corrupting
rootfs (observed: "mtdsplit: no squashfs found in rootfs" boot loop).

This script patches platform.sh in-place:
  1. Adds a pt952g_do_upgrade() function that flashes k1/rootfs via mtd write.
  2. Adds a `yhtc,pt952g)` case to platform_do_upgrade().

Run by .github/workflows/build.yml after cloning OpenWrt.
"""
import sys
from pathlib import Path

platform_sh = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(
    "openwrt/target/linux/realtek/base-files/lib/upgrade/platform.sh"
)
text = platform_sh.read_text()

if "pt952g_do_upgrade" in text:
    print("inject_sysupgrade: already patched, skipping")
    sys.exit(0)

FUNC = r'''
# ---- PT952G raw-MTD dual-bank sysupgrade (injected by patch_scripts) ----
# Bank A (k0/r0) is stock firmware and is never touched; OpenWrt always goes
# into bank B (k1/rootfs) as a failsafe-friendly single-slot upgrade.
pt952g_do_upgrade() {
	local tar_file="$1"
	local board_dir kernel root

	board_dir="$(tar tf "$tar_file" | grep -m1 '^sysupgrade-.*/$')" || return 1
	[ -n "$board_dir" ] || { echo "pt952g: no sysupgrade dir in image" >&2; return 1; }
	board_dir="${board_dir%/}"

	# sysupgrade-tar layout: sysupgrade-<board>/{CONTROL,kernel,root}
	kernel="/tmp/pt952g-kernel"
	root="/tmp/pt952g-root"
	tar xOf "$tar_file" "$board_dir/kernel" > "$kernel" || return 1
	tar xOf "$tar_file" "$board_dir/root"   > "$root"   || return 1

	# Boot bank B in TRIAL-BOOT (protected) mode. U-Boot bootcmd:
	#   sw_tryactive == 2 -> boot_by_commit (sw_commit selects bank: 0=A, 1=B)
	#   else              -> boot_by_tryactive (runs en_wdt -> arms HW watchdog,
	#                        sets sw_tryactive=2/sw_active=1, boots bank B)
	# Set sw_commit=0 + sw_tryactive=1 so a fresh sysupgrade keeps the automatic
	# rollback safety net: U-Boot arms the HW watchdog; procd's built-in
	# watchdogd feeds it every 5s (verified 2026-12-16: ubus system watchdog
	# status=running/timeout=30/frequency=5) and pt952g-bootenv resets
	# sw_tryactive=1 once userspace is healthy. If the new image hangs in the
	# kernel (e.g. a PCIe probe deadlock), userspace never feeds the dog ->
	# HW watchdog resets -> U-Boot boot_by_commit sees sw_commit=0 -> boots
	# stock bank A automatically. No power cycle / YMODEM recovery needed.
	#
	# (Previously this wrote sw_commit=1/sw_tryactive=2 = "committed, watchdog
	#  disabled" state. That is why a WiFi image hanging at PCIe probe never
	#  rolled back and had to be recovered via U-Boot YMODEM. Do not do that.)
	fw_setenv sw_commit 0 || return 1
	fw_setenv sw_tryactive 1 || return 1

	# Force the ext4 overlay to be re-created on first boot of the new image.
	# rootfs_data (mtd8) holds the old image's ext4 superblock; after a
	# sysupgrade the squashfs size may change (mtdsplit boundary shifts) or the
	# data may be stale, but the recorded pt952g_ext4_size can stay identical,
	# so 79_pt952g_ext4_overlay would wrongly skip formatting and fstools would
	# fall back to tmpfs (losing all config). Setting done=0 forces one reformat
	# after flashing; normal reboots afterwards keep the flag=1 and persist.
	fw_setenv pt952g_ext4_done 0 2>/dev/null

	# mtd write auto-erases first; squashfs goes at the head of rootfs and the
	# kernel creates rootfs_data (ext4 overlay) from the remaining tail.
	mtd write "$kernel" k1 || return 1
	mtd write "$root" rootfs || return 1

	rm -f "$kernel" "$root"
	sync
	echo "sysupgrade successful"
}
# ---- end PT952G ----

'''

# Insert the function right after the RAMFS_COPY_BIN line near the top.
anchor = "RAMFS_COPY_BIN="
idx = text.find(anchor)
if idx < 0:
    print("inject_sysupgrade: ERROR cannot find RAMFS_COPY_BIN anchor", file=sys.stderr)
    sys.exit(1)
line_end = text.find("\n", idx) + 1
text = text[:line_end] + FUNC + text[line_end:]

# Insert the case into platform_do_upgrade()'s case statement.
case_anchor = "platform_do_upgrade() {"
cidx = text.find(case_anchor)
if cidx < 0:
    print("inject_sysupgrade: ERROR cannot find platform_do_upgrade", file=sys.stderr)
    sys.exit(1)
case_stmt = text.find("case \"$board\" in", cidx)
if case_stmt < 0:
    print("inject_sysupgrade: ERROR cannot find case statement", file=sys.stderr)
    sys.exit(1)
insert_at = case_stmt + len("case \"$board\" in")
text = text[:insert_at] + "\n\tyhtc,pt952g)\n\t\tpt952g_do_upgrade \"$1\"\n\t\t;;" + text[insert_at:]

platform_sh.write_text(text)
print("inject_sysupgrade: patched", platform_sh)
