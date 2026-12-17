#!/usr/bin/env python3
# v4: Full port of the stock RTL9607C rtk_pcie_reset() from
# jameywine/GPL-for-GP3000 linux-5.10.x/arch/mips/rtl9607c/pci.c
# This is authoritative vendor code, NOT guesswork. v1-v3 failed because the
# two prerequisites (pcie_misc MDIO reset + IP_SEL MAC reset) were missing.
# All MMIO uses __raw_* to cancel CONFIG_SWAP_IO_SPACE (stock REG32 = raw BE).
import re

s = open('/srv/reverse/pcie-realtek.upstream.c').read()

# ---- 1. constants ----
anchor = '#define RTPCIE_PCI_CMD_BIT20\tBIT(20)\n'
assert anchor in s
consts = anchor + '''
/* ---- PT952G: exact port of stock RTL9607C rtk_pcie_reset() ----
 * Source: GPL jameywine/GPL-for-GP3000 linux-5.10.x/arch/mips/rtl9607c/pci.c
 * Stock uses REG32() = raw big-endian MMIO. On this 6.18 target we have
 * CONFIG_SWAP_IO_SPACE, so every SoC/PCIe MMIO access must use __raw_*.
 */
#define SOC_CTRL_PHYS		0x18000000
#define BSP_PCI_MISC_REG	0x504	/* pcie_misc @ 0xb8000504 */
#define BSP_IP_SEL_REG		0x600	/* IP_SEL @ 0xb8000600 */
#define BSP_ENABLE_PCIE0	BIT(7)	/* port0 MAC enable bit */
#define PCIE_MISC_DIS_PORT0	BIT(15)	/* stock: port0 disable PHY bit */
#define PCIE_MISC_MDIO_BITS	(BIT(24) | BIT(30))  /* stock port0 MDIO reset bits */
#define RTPCIE_LINK_STATUS	0x728
#define RTPCIE_LINKUP_VAL	0x11

struct pcie_para { u8 reg; u16 value; };

/* Stock pcie0_phy_params_revB[] (PT952G IC-B v1.3, port0 = on-board WiFi) */
static const struct pcie_para pcie0_phy_revB[] = {
	{0x00,0x4008},{0x01,0xa812},{0x02,0x6042},{0x04,0x5000},
	{0x05,0x230a},{0x06,0x0011},{0x09,0x520c},{0x0a,0xc670},
	{0x0b,0xb905},{0x0d,0xef16},{0x0e,0x0000},{0x20,0x9499},
	{0x21,0x66aa},{0x27,0x011a},
	{0x09,0x500c},{0x09,0x520c},
	{0x40,0x4008},{0x41,0xa811},{0x42,0x6042},{0x44,0x5000},
	{0x45,0x230a},{0x46,0x0011},{0x4a,0xc670},{0x4b,0xb905},
	{0x4d,0xef16},{0x4e,0x0000},{0x4f,0x000c},{0x5b,0xaea1},
	{0x5e,0x28eb},{0x60,0x94aa},{0x61,0x88ff},{0x62,0x0093},
	{0x67,0x011a},{0x6f,0x65bd},{0x49,0x500c},{0x49,0x520c},
	{0xff,0xffff}
};
'''
s = s.replace(anchor, consts, 1)

# ---- 2. remove RTPCIE_LINK_STATUS old define to avoid redefinition ----
# upstream has "#define RTPCIE_LINK_STATUS 0x728" earlier; remove it
s = s.replace('#define RTPCIE_LINK_STATUS\t0x728\n', '', 1)
s = s.replace('#define RTPCIE_LINKUP_MASK\tGENMASK(4, 0)\n', '', 1)
s = s.replace('#define RTPCIE_IS_LINKUP\t(BIT(4) | BIT(0))\n', '', 1)

# ---- 3. add soc_base to struct ----
a = '\tstruct phy *phy;\n\tu8 bus_number;\n'
assert a in s
s = s.replace(a, '\tstruct phy *phy;\n\tvoid __iomem *soc_base;\n\tu8 bus_number;\n', 1)

# ---- 4. custom config read/write with __raw ----
a3 = '''static struct pci_ops rtpcie_ops = {
\t.map_bus = rtpcie_map_bus,
\t.read = pci_generic_config_read,
\t.write = pci_generic_config_write,
};
'''
assert a3 in s
ops = '''/* PT952G: raw (non byte-swapped) 32-bit config accesses. */
static int rtpcie_config_read(struct pci_bus *bus, unsigned int devfn,
			      int where, int size, u32 *val)
{
\tvoid __iomem *addr = rtpcie_map_bus(bus, devfn, where & ~0x3);
\tif (!addr) return PCIBIOS_DEVICE_NOT_FOUND;
\t*val = __raw_readl(addr);
\tif (size == 1) *val = (*val >> (8 * (where & 3))) & 0xff;
\telse if (size == 2) *val = (*val >> (8 * (where & 3))) & 0xffff;
\treturn PCIBIOS_SUCCESSFUL;
}
static int rtpcie_config_write(struct pci_bus *bus, unsigned int devfn,
			       int where, int size, u32 val)
{
\tvoid __iomem *addr = rtpcie_map_bus(bus, devfn, where & ~0x3);
\tu32 tmp;
\tif (!addr) return PCIBIOS_DEVICE_NOT_FOUND;
\tif (size == 4) { __raw_writel(val, addr); return PCIBIOS_SUCCESSFUL; }
\ttmp = __raw_readl(addr);
\ttmp &= ~(((1 << (size * 8)) - 1) << (8 * (where & 3)));
\ttmp |= (val & ((1 << (size * 8)) - 1)) << (8 * (where & 3));
\t__raw_writel(tmp, addr);
\treturn PCIBIOS_SUCCESSFUL;
}
static struct pci_ops rtpcie_ops = {
\t.map_bus = rtpcie_map_bus,
\t.read = rtpcie_config_read,
\t.write = rtpcie_config_write,
};
'''
s = s.replace(a3, ops, 1)

# ---- 5. replace entire hw_init with stock rtk_pcie_reset port ----
start = s.index('static int rtpcie_hw_init(struct rtpcie_ctrl *pcie)')
end = s.index('\nstatic int rtpcie_probe(', start)
new_hw = r'''static int rtpcie_hw_init(struct rtpcie_ctrl *pcie)
{
	void __iomem *misc = pcie->soc_base + BSP_PCI_MISC_REG;
	void __iomem *ipsel = pcie->soc_base + BSP_IP_SEL_REG;
	const struct pcie_para *phy;
	u32 val;
	int err = 0, retry;

	/* Exact port of stock rtk_pcie_reset() port0. NOTE: we intentionally do
	 * NOT call phy_init() here -- the stock sequence below programs the full
	 * PHY table itself; mixing OpenWrt's partial phy table causes conflicts. */
	for (retry = 0; retry < 3; retry++) {
		/* 0. Assert PCIe device reset (active-low GPIO) */
		gpiod_set_value_cansleep(pcie->reset_gpio, 1);

		/* 1. PCIe PHY MDIO reset on pcie_misc (stock) */
		__raw_writel(__raw_readl(misc) & ~PCIE_MISC_DIS_PORT0, misc);
		__raw_writel(__raw_readl(misc) & ~PCIE_MISC_MDIO_BITS, misc);
		__raw_writel(__raw_readl(misc) |  PCIE_MISC_MDIO_BITS, misc);

		/* 2. PCIe MAC reset pulse on IP_SEL bit7 */
		__raw_writel(__raw_readl(ipsel) & ~BSP_ENABLE_PCIE0, ipsel);
		mdelay(10);
		__raw_writel(__raw_readl(ipsel) |  BSP_ENABLE_PCIE0, ipsel);
		__raw_writel(__raw_readl(misc) |  PCIE_MISC_MDIO_BITS, misc);

		/* 3. hostext+0x8: PHY reset deassert + enable LTSSM (0x1 then 0x81) */
		__raw_writel(0x1, pcie->hostext_base + 0x8);
		__raw_writel(0x81, pcie->hostext_base + 0x8);
		mdelay(50);

		/* 4. Program full PHY calibration table to hostext+0x0 */
		for (phy = pcie0_phy_revB; phy->reg != 0xff; phy++) {
			__raw_writel(((u32)(phy->value & 0xffff) << 16) |
				     ((u32)(phy->reg & 0xff) << 8) | 1,
				     pcie->hostext_base + 0x0);
			mdelay(1);
		}
		mdelay(20);

		/* 5. Deassert PCIe device reset */
		gpiod_set_value_cansleep(pcie->reset_gpio, 0);

		/* 6. Poll link up: (0x728 & 0x1f) == 0x11 */
		err = readl_poll_timeout(pcie->hostcfg_base + RTPCIE_LINK_STATUS,
					 val, (val & 0x1f) == RTPCIE_LINKUP_VAL,
					 10000, 300000);
		dev_info(pcie->dev, "PCIEDBG port0 retry=%d link=0x%x err=%d\n",
			 retry, __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS), err);
		if (!err)
			break;
	}
	if (err) {
		dev_err(pcie->dev, "PCIE Link Up Failed!\n");
		return err;
	}
	mdelay(100);

	/* 7. Enable PCIe host (stock) */
	__raw_writel(0x00100007, pcie->hostcfg_base + PCI_COMMAND);
	__raw_writel(__raw_readl(pcie->hostcfg_base + 0x80C) | BIT(17),
		     pcie->hostcfg_base + 0x80C);
	dev_info(pcie->dev, "PCIEDBG link OK, host enabled\n");
	return 0;
}
'''
s = s[:start] + new_hw + s[end:]

# ---- 6. probe: map soc_base; skip phy_init path but still get phy (device tree) ----
a5 = '''\tpcie->dev = dev;
\tpcie->bus_number = 0xff;
\tplatform_set_drvdata(pdev, pcie);

\tpcie->hostcfg_base = devm_platform_ioremap_resource_byname(pdev, "hostcfg");
'''
assert a5 in s
probe_new = '''\tpcie->dev = dev;
\tpcie->bus_number = 0xff;
\tplatform_set_drvdata(pdev, pcie);

\t/* Map SoC control block (0x18000000) for pcie_misc + IP_SEL raw access */
\tpcie->soc_base = devm_ioremap(dev, SOC_CTRL_PHYS, 0x1000);
\tif (!pcie->soc_base)
\t\treturn dev_err_probe(dev, -ENOMEM, "failed to map SoC control block\n");

\tpcie->hostcfg_base = devm_platform_ioremap_resource_byname(pdev, "hostcfg");
'''
s = s.replace(a5, probe_new, 1)

open('/srv/reverse/pcie-realtek.v4.c','w').write(s)
print('WROTE v4', len(s), 'bytes')
