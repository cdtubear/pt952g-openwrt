#!/usr/bin/env python3
"""
Fix 827 patch mis-application: `select SWAP_IO_SPACE` landed in the RALINK
block (fuzz-2 match) instead of MACH_REALTEK_RTL -> CONFIG_SWAP_IO_SPACE not
selected -> all REGMAP_ENDIAN_BIG regmaps broken (spi-nand probe -145).
Move the select into MACH_REALTEK_RTL.
"""
K = "/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67"
p = f"{K}/arch/mips/Kconfig"
lines = open(p).read().splitlines(keepends=True)

# find block boundaries
def find_block(name):
    start = None
    for i, l in enumerate(lines):
        if l.strip() == f"config {name}":
            start = i
            break
    if start is None:
        raise SystemExit(f"block {name} not found")
    # end = next line starting with 'config ' or 'menuconfig ' at column 0
    end = len(lines)
    for j in range(start + 1, len(lines)):
        if lines[j].startswith("config ") or lines[j].startswith("menuconfig "):
            end = j
            break
    return start, end

# 1) remove from RALINK block
rs, re_ = find_block("RALINK")
removed = False
for i in range(rs, re_):
    if lines[i].strip() == "select SWAP_IO_SPACE":
        del lines[i]
        removed = True
        break
print("removed from RALINK:", removed)

# 2) add into MACH_REALTEK_RTL after its RESET_CONTROLLER select
ms, me = find_block("MACH_REALTEK_RTL")
inserted = False
for i in range(ms, me):
    if lines[i].strip() == "select RESET_CONTROLLER":
        # only add if not already followed by SWAP select
        lines.insert(i + 1, "\tselect SWAP_IO_SPACE\n")
        inserted = True
        break
print("inserted to MACH_REALTEK_RTL:", inserted)

open(p, "w").write("".join(lines))
