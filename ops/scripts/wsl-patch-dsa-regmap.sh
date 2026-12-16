#!/bin/bash
# Patch the upstream rtl960x DSA driver to build its own big-endian regmap
# (CONFIG_SWAP_IO_SPACE byte-swaps readl/writel; regmap BIG cancels it back).
set -e
K=/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/linux-6.18.67
F="$K/drivers/net/dsa/rtl960x/rtl960x_dsa.c"
REPO=/mnt/d/project/laipu/pt952g-openwrt
PATCH="$REPO/rtl960x/patches/kernel-6.18/832-net-dsa-rtl960x-big-endian-regmap.patch"
HACK=/srv/openwrt/target/linux/generic/hack-6.18/832-net-dsa-rtl960x-big-endian-regmap.patch

cp "$F" /tmp/dsa.c.orig
python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
if 'rtl960x_switch_regmap_config' in s:
    print('already patched'); sys.exit(0)

old_probe_head = """static int rtl960x_dsa_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct rtl960x_dsa *priv;
	struct dsa_switch *ds;
	int ret;
"""
new_probe_head = """/*
 * SWAP_IO_SPACE makes readl()/writel() byte-swap on this MIPS target, so ask
 * regmap to swap the value back and keep raw register semantics.
 */
static const struct regmap_config rtl960x_switch_regmap_config = {
	.name = "switch-core",
	.reg_bits = 32,
	.val_bits = 32,
	.reg_stride = 4,
	.val_format_endian = REGMAP_ENDIAN_BIG,
};

static int rtl960x_dsa_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct rtl960x_dsa *priv;
	struct dsa_switch *ds;
	void __iomem *base;
	int ret;
"""
assert old_probe_head in s, 'probe head anchor missing'
s = s.replace(old_probe_head, new_probe_head, 1)

old_map = """	priv->map = syscon_node_to_regmap(dev->of_node);
	if (IS_ERR(priv->map))
		return dev_err_probe(dev, PTR_ERR(priv->map),
				     "failed to get switch-core regmap\\n");
"""
new_map = """	base = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(base))
		return PTR_ERR(base);

	priv->map = devm_regmap_init_mmio(dev, base,
					  &rtl960x_switch_regmap_config);
	if (IS_ERR(priv->map))
		return dev_err_probe(dev, PTR_ERR(priv->map),
				     "failed to get switch-core regmap\\n");
"""
assert old_map in s, 'map anchor missing'
s = s.replace(old_map, new_map, 1)
open(p, 'w').write(s)
print('patched rtl960x_dsa.c')
PY

cd /tmp
diff -u dsa.c.orig "$F" | sed -e '1s|.*|--- a/drivers/net/dsa/rtl960x/rtl960x_dsa.c|' -e '2s|.*|+++ b/drivers/net/dsa/rtl960x/rtl960x_dsa.c|' > /tmp/dsa.patch || true
{ cat <<'EOF'
From: PT952G bring-up
Subject: [PATCH] net: dsa: rtl960x: use big-endian regmap for SWAP_IO_SPACE

With CONFIG_SWAP_IO_SPACE the syscon regmap byte-swaps on this MIPS target,
so the GPHY indirect MDIO accesses time out and the switch probe fails with
-5 ("unable to register MDIO bus"). Build our own regmap with
REGMAP_ENDIAN_BIG so the value is swapped back and raw register access is
preserved.

EOF
cat /tmp/dsa.patch; } > "$PATCH"
cp "$PATCH" "$HACK"
echo "=== patch ==="
cat "$PATCH"
