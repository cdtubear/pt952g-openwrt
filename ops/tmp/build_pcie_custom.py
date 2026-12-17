#!/usr/bin/env python3
# Build the PT952G-proven PCIe controller driver from the pristine upstream base.
# Recipe source: docs/PT952G-WiFi适配方案.md section 2.2 (real hw verified link=0x11)
# Cross-checked with Intelbras IWE3000N M3-PCIE.md (same RTL819x family).
import sys

src = open('/srv/reverse/pcie-realtek.upstream.c').read()
s = src

# ---- 1. add io.h already present; add constants after RTPCIE_PCI_CMD_BIT20 ----
anchor = '#define RTPCIE_PCI_CMD_BIT20\tBIT(20)\n'
assert anchor in s, 'anchor1'
consts = anchor + '''
/* ---- PT952G on-board RTL8192EE PCIe bring-up (verified link=0x11) ----
 * Under CONFIG_SWAP_IO_SPACE the SoC control block (0x18000xxx) and the PCIe
 * config space must be accessed with __raw_* accessors; readl()/writel()
 * byte-swap and make the block look dead / PCI ID read as 8b81:ec10.
 */
#define RTL_SOC_PHYS_BASE	0x18000000
#define RTL_SOC_MAP_SIZE	0x1000
#define PCIE_MISC_REG		0x504		/* pcie_misc (syscon@504) */
#define PCIE_PLL_VALUE		0x41bf0000	/* stock PLL: without it hostcfg access deadlocks */
#define IP_EN_RST_REG		0x600		/* ip_en_rst reset-controller */
#define IP_EN_RST_PCIE0		BIT(7)		/* pcie0 IP reset pulse */
#define RTPCIE_HOSTCFG_TRAIN	0x1008		/* write 1 then 0x81 to trigger LTSSM training */
#define RTPCIE_LINKUP_VAL	0x11		/* (0x728 & 0x1f) == 0x11 -> L0 */
#define PCIE_DBG(fmt, ...)	dev_info(pcie->dev, "PCIEDBG " fmt, ##__VA_ARGS__)
'''
s = s.replace(anchor, consts, 1)

# ---- 2. add soc_base to struct rtpcie_ctrl ----
anchor2 = '\tstruct phy *phy;\n\tu8 bus_number;\n'
assert anchor2 in s, 'anchor2'
s = s.replace(anchor2, '\tstruct phy *phy;\n\tvoid __iomem *soc_base;\n\tu8 bus_number;\n', 1)

# ---- 3. custom config read/write using __raw_*, 32-bit only ----
anchor3 = '''static struct pci_ops rtpcie_ops = {
\t.map_bus = rtpcie_map_bus,
\t.read = pci_generic_config_read,
\t.write = pci_generic_config_write,
};
'''
assert anchor3 in s, 'anchor3'
custom_ops = '''/* PT952G: 32-bit config accesses only, with raw (non-swapped) MMIO.
 * pci_generic_config_read/write use readb/readw/readl which byte-swap under
 * CONFIG_SWAP_IO_SPACE; the RTL8192EE PCI ID came back as 8b81:ec10. */
static int rtpcie_config_read(struct pci_bus *bus, unsigned int devfn,
			      int where, int size, u32 *val)
{
\tvoid __iomem *addr;

\taddr = rtpcie_map_bus(bus, devfn, where & ~0x3);
\tif (!addr)
\t\treturn PCIBIOS_DEVICE_NOT_FOUND;

\t*val = __raw_readl(addr);
\tif (size == 1)
\t\t*val = (*val >> (8 * (where & 3))) & 0xff;
\telse if (size == 2)
\t\t*val = (*val >> (8 * (where & 3))) & 0xffff;

\treturn PCIBIOS_SUCCESSFUL;
}

static int rtpcie_config_write(struct pci_bus *bus, unsigned int devfn,
			       int where, int size, u32 val)
{
\tvoid __iomem *addr;
\tu32 tmp;

\taddr = rtpcie_map_bus(bus, devfn, where & ~0x3);
\tif (!addr)
\t\treturn PCIBIOS_DEVICE_NOT_FOUND;

\tif (size == 4) {
\t\t__raw_writel(val, addr);
\t\treturn PCIBIOS_SUCCESSFUL;
\t}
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
s = s.replace(anchor3, custom_ops, 1)

# ---- 4. hw_init: insert IP reset pulse + training trigger, change link check ----
anchor4 = '''\t/* Deassert reset pcie */
\tgpiod_set_value_cansleep(pcie->reset_gpio, 0);

\t/* Wait for Link Up */
\terr = readl_poll_timeout(pcie->hostcfg_base + RTPCIE_LINK_STATUS, val,
\t\t\t\t (val & RTPCIE_LINKUP_MASK) == RTPCIE_IS_LINKUP,
\t\t\t\t 10000, 100000);
'''
assert anchor4 in s, 'anchor4'
hw_new = '''\t/* Deassert reset pcie */
\tgpiod_set_value_cansleep(pcie->reset_gpio, 0);

\t/* PT952G: trigger link training: hostcfg+0x1008 write 1 then 0x81.
\t * NOTE: IP reset (ip_en_rst bit7) is already handled by the PHY driver
\t * via reset_control_deassert() in rtk_phy_init(), so do NOT pulse it
\t * again here -- a duplicate reset destroys the just-calibrated PHY. */
\t__raw_writel(0x1, pcie->hostcfg_base + RTPCIE_HOSTCFG_TRAIN);
\tudelay(100);
\t__raw_writel(0x81, pcie->hostcfg_base + RTPCIE_HOSTCFG_TRAIN);

\tPCIE_DBG("hw_init start, poll link\\n");

\t/* Wait for Link Up: stock link value is 0x11, not upstream BIT(4)|BIT(0) */
\terr = readl_poll_timeout(pcie->hostcfg_base + RTPCIE_LINK_STATUS, val,
\t\t\t\t (val & 0x1f) == RTPCIE_LINKUP_VAL,
\t\t\t\t 10000, 100000);
'''
s = s.replace(anchor4, hw_new, 1)

# ---- 5. probe: map soc base + write PLL before anything touches hostcfg ----
anchor5 = '''\tpcie->dev = dev;
\tpcie->bus_number = 0xff;
\tplatform_set_drvdata(pdev, pcie);

\tpcie->hostcfg_base = devm_platform_ioremap_resource_byname(pdev, "hostcfg");
'''
assert anchor5 in s, 'anchor5'
probe_new = '''\tpcie->dev = dev;
\tpcie->bus_number = 0xff;
\tplatform_set_drvdata(pdev, pcie);

\t/* PT952G: map SoC control block (0x18000000) and write the stock PCIe PLL
\t * before touching hostcfg. Without this the PCIe block is undecoded and
\t * any hostcfg access deadlocks the bus. */
\tpcie->soc_base = devm_ioremap(dev, RTL_SOC_PHYS_BASE, RTL_SOC_MAP_SIZE);
\tif (!pcie->soc_base)
\t\treturn dev_err_probe(dev, -ENOMEM, "failed to map SoC control block\\n");
\t__raw_writel(PCIE_PLL_VALUE, pcie->soc_base + PCIE_MISC_REG);
\tPCIE_DBG("PLL written: pcie_misc(0x504)=0x%x\\n", PCIE_PLL_VALUE);

\tpcie->hostcfg_base = devm_platform_ioremap_resource_byname(pdev, "hostcfg");
'''
s = s.replace(anchor5, probe_new, 1)

open('/srv/reverse/pcie-realtek.custom.c', 'w').write(s)
print('WROTE /srv/reverse/pcie-realtek.custom.c', len(s), 'bytes')
