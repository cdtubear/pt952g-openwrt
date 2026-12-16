#!/bin/bash
# Add ESMT F50L2G41LB (ID c8 0a 7f 7f 7f) to the spinand esmt_c8 table in the
# kernel build tree, and emit a unified-diff patch into the repo/hack dir.
set -e
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
F="$K/drivers/mtd/nand/spi/esmt.c"
REPO=/mnt/d/project/laipu/pt952g-openwrt
PATCH="$REPO/rtl960x/patches/kernel-6.18/831-mtd-spinand-esmt-add-F50L2G41LB.patch"
HACK=/srv/openwrt/target/linux/generic/hack-6.18/831-mtd-spinand-esmt-add-F50L2G41LB.patch

cp "$F" /tmp/esmt.c.orig
python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
if 'F50L2G41LB' in s:
    print('already patched'); sys.exit(0)
anchor = """\tSPINAND_INFO("F50D2G41KA",
\t\t     SPINAND_ID(SPINAND_READID_METHOD_OPCODE_ADDR, 0x51, 0x7f,
\t\t\t\t0x7f, 0x7f),
\t\t     NAND_MEMORG(1, 2048, 128, 64, 2048, 40, 1, 1, 1),
\t\t     NAND_ECCREQ(8, 512),
\t\t     SPINAND_INFO_OP_VARIANTS(&read_cache_variants,
\t\t\t\t\t      &write_cache_variants,
\t\t\t\t\t      &update_cache_variants),
\t\t     0,
\t\t     SPINAND_ECCINFO(&f50l1g41lb_ooblayout, NULL)),
"""
assert anchor in s, 'anchor not found'
entry = anchor + """\tSPINAND_INFO("F50L2G41LB",
\t\t     SPINAND_ID(SPINAND_READID_METHOD_OPCODE_ADDR, 0x0a, 0x7f,
\t\t\t\t0x7f, 0x7f),
\t\t     NAND_MEMORG(1, 2048, 64, 64, 2048, 40, 1, 1, 1),
\t\t     NAND_ECCREQ(1, 512),
\t\t     SPINAND_INFO_OP_VARIANTS(&read_cache_variants,
\t\t\t\t\t      &write_cache_variants,
\t\t\t\t\t      &update_cache_variants),
\t\t     0,
\t\t     SPINAND_ECCINFO(&f50l1g41lb_ooblayout, NULL)),
"""
s = s.replace(anchor, entry, 1)
open(p, 'w').write(s)
print('inserted F50L2G41LB entry')
PY
# generate unified diff with a/ b/ prefixes (kernel -p1 style)
cd /tmp
diff -u esmt.c.orig "$F" | sed -e '1s|.*|--- a/drivers/mtd/nand/spi/esmt.c|' -e '2s|.*|+++ b/drivers/mtd/nand/spi/esmt.c|' > /tmp/esmt.patch || true
{ cat <<'EOF'
From: PT952G bring-up
Subject: [PATCH] mtd: spinand: esmt: add ESMT F50L2G41LB (ID c8 0a)

PT952G (RTL9607C) carries an ESMT F50L2G41LB 2Gb SPI-NAND whose READ ID
(0x9f + address/dummy byte) is c8 0a 7f 7f 7f. Mainline's esmt table has
no 0x0a entry, so spinand probe fails with -122 "unknown raw ID" and the
rootfs cannot be mounted. Add the chip: 2 KiB page, 64 B OOB, 2048 blocks.

EOF
cat /tmp/esmt.patch; } > "$PATCH"
mkdir -p /srv/openwrt/target/linux/generic/hack-6.18
cp "$PATCH" "$HACK"
echo "=== patch head ==="
head -40 "$PATCH"
echo "=== verify ==="
grep -n 'F50L2G41LB' "$F"
