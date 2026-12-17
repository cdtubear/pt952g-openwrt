// SPDX-License-Identifier: GPL-2.0-or-later

/* PCIe host controller driver for Realtek SoCs */

#include <linux/bitfield.h>
#include <linux/bitops.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/io.h>
#include <linux/iopoll.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/pci.h>
#include <linux/phy/phy.h>
#include <linux/platform_device.h>

#include "../pci.h"

/* Host config register offsets */
#define RTPCIE_HOSTCFG_CAP	0x70
#define RTPCIE_HOSTCFG_ENABLE	0x80c
#define RTPCIE_ENABLE_BIT17	BIT(17)
#define RTPCIE_PCI_CMD_BIT20	BIT(20)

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
/**
 * struct rtpcie_ctrl - Realtek PCIe port information
 * @dev: pointer to PCIe device
 * @hostcfg_base: host config register base
 * @hostext_base: host extension register base
 * @devcfg_base: device config register base
 * @reset_gpio: gpio reset
 * @phy: pointer to PHY control block
 * @bus_number: assigned PCI bus number
 */
struct rtpcie_ctrl {
	struct device *dev;
	void __iomem *hostcfg_base;
	void __iomem *hostext_base;
	void __iomem *devcfg_base;
	struct gpio_desc *reset_gpio;
	struct phy *phy;
	void __iomem *soc_base;
	u8 bus_number;
};

static void __iomem *rtpcie_map_bus(struct pci_bus *bus, unsigned int devfn, int where)
{
	struct rtpcie_ctrl *pcie = bus->sysdata;

	if (pcie->bus_number == 0xff)
		pcie->bus_number = bus->number;

	if (bus->number != pcie->bus_number)
		return NULL;

	writel(PCI_FUNC(devfn), pcie->hostext_base);

	switch (PCI_SLOT(devfn)) {
	case 0:
		return pcie->hostcfg_base + where;
	case 1:
		return pcie->devcfg_base + where;
	default:
		return NULL;
	}
}

/* PT952G: raw (non byte-swapped) 32-bit config accesses. */
static int rtpcie_config_read(struct pci_bus *bus, unsigned int devfn,
			      int where, int size, u32 *val)
{
	void __iomem *addr = rtpcie_map_bus(bus, devfn, where & ~0x3);
	if (!addr) return PCIBIOS_DEVICE_NOT_FOUND;
	*val = __raw_readl(addr);
	if (size == 1) *val = (*val >> (8 * (where & 3))) & 0xff;
	else if (size == 2) *val = (*val >> (8 * (where & 3))) & 0xffff;
	return PCIBIOS_SUCCESSFUL;
}
static int rtpcie_config_write(struct pci_bus *bus, unsigned int devfn,
			       int where, int size, u32 val)
{
	void __iomem *addr = rtpcie_map_bus(bus, devfn, where & ~0x3);
	u32 tmp;
	if (!addr) return PCIBIOS_DEVICE_NOT_FOUND;
	if (size == 4) { __raw_writel(val, addr); return PCIBIOS_SUCCESSFUL; }
	tmp = __raw_readl(addr);
	tmp &= ~(((1 << (size * 8)) - 1) << (8 * (where & 3)));
	tmp |= (val & ((1 << (size * 8)) - 1)) << (8 * (where & 3));
	__raw_writel(tmp, addr);
	return PCIBIOS_SUCCESSFUL;
}
static struct pci_ops rtpcie_ops = {
	.map_bus = rtpcie_map_bus,
	.read = rtpcie_config_read,
	.write = rtpcie_config_write,
};

static int rtpcie_hw_init(struct rtpcie_ctrl *pcie)
{
	void __iomem *misc = pcie->soc_base + BSP_PCI_MISC_REG;
	void __iomem *ipsel = pcie->soc_base + BSP_IP_SEL_REG;
	const struct pcie_para *phy;
	u32 val;
	int err = 0, retry;

	/* Exact port of stock rtk_pcie_reset() port0. NOTE: we intentionally do
	 * NOT call phy_init() here -- the stock sequence below programs the full
	 * PHY table itself; mixing OpenWrt's partial phy table causes conflicts. */
	for (retry = 0; retry < 6; retry++) {
		/* 0. Assert PCIe device reset (active-low GPIO).
		 * Hold PERST# low long enough for the RTL8192EE to fully reset its
		 * PHY/PLL; stock has no delay here but this board's link is timing
		 * sensitive (link=0x...11 success vs 0x...43 failure). On retries,
		 * first deassert for a while to simulate a fresh card insertion. */
		if (retry > 0) {
			gpiod_set_value_cansleep(pcie->reset_gpio, 0);
			mdelay(200);
		}
		gpiod_set_value_cansleep(pcie->reset_gpio, 1);
		mdelay(100);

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

		/* 6. Poll link up with __raw_readl (readl() byte-swaps under
		 * CONFIG_SWAP_IO_SPACE and misjudges a real link-up as timeout). */
		{
			int to;

			err = -110;
			for (to = 0; to < 1000; to++) {
				val = __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS);
				if ((val & 0x1f) == RTPCIE_LINKUP_VAL) {
					err = 0;
					break;
				}
				mdelay(1);
			}
		}
		dev_info(pcie->dev, "PCIEDBG port0 retry=%d link=0x%x ext8=0x%x err=%d\n",
			 retry, __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS),
			 __raw_readl(pcie->hostext_base + 0x8), err);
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

static int rtpcie_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct rtpcie_ctrl *pcie;
	struct pci_host_bridge *bridge;
	int ret;

	bridge = devm_pci_alloc_host_bridge(dev, sizeof(*pcie));
	if (!bridge)
		return -ENOMEM;

	pcie = pci_host_bridge_priv(bridge);
	pcie->dev = dev;
	pcie->bus_number = 0xff;
	platform_set_drvdata(pdev, pcie);

	/* Map SoC control block (0x18000000) for pcie_misc + IP_SEL raw access */
	pcie->soc_base = devm_ioremap(dev, SOC_CTRL_PHYS, 0x1000);
	if (!pcie->soc_base)
		return dev_err_probe(dev, -ENOMEM, "failed to map SoC control block\n");

	pcie->hostcfg_base = devm_platform_ioremap_resource_byname(pdev, "hostcfg");
	if (IS_ERR(pcie->hostcfg_base))
		return dev_err_probe(dev, PTR_ERR(pcie->hostcfg_base),
				     "failed to map hostcfg\n");

	pcie->hostext_base = devm_platform_ioremap_resource_byname(pdev, "hostext");
	if (IS_ERR(pcie->hostext_base))
		return dev_err_probe(dev, PTR_ERR(pcie->hostext_base),
				     "failed to map hostext\n");

	pcie->devcfg_base = devm_platform_ioremap_resource_byname(pdev, "devcfg");
	if (IS_ERR(pcie->devcfg_base))
		return dev_err_probe(dev, PTR_ERR(pcie->devcfg_base),
				     "failed to map devcfg\n");

	pcie->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_LOW);
	if (IS_ERR(pcie->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(pcie->reset_gpio),
				     "failed to get reset GPIO\n");

	pcie->phy = devm_of_phy_get(dev, dev->of_node, NULL);
	if (IS_ERR(pcie->phy))
		return dev_err_probe(dev, PTR_ERR(pcie->phy), "failed to get pcie-phy");

	ret = rtpcie_hw_init(pcie);
	if (ret)
		return ret;

	bridge->sysdata = pcie;
	bridge->ops = &rtpcie_ops;

	ret = pci_host_probe(bridge);
	if (ret) {
		phy_exit(pcie->phy);
		return ret;
	}

	return 0;
}

static const struct of_device_id rtpcie_of_match[] = {
	{ .compatible = "realtek,rtl9607c-pcie" },
	{ /* sentinel */ }
};
MODULE_DEVICE_TABLE(of, rtpcie_of_match);

static struct platform_driver rtpcie_driver = {
	.probe = rtpcie_probe,
	.driver = {
		.name = "realtek-pcie",
		.of_match_table = rtpcie_of_match,
	},
};
builtin_platform_driver(rtpcie_driver);

MODULE_DESCRIPTION("PCIe host controller driver for Realtek SoC");
MODULE_LICENSE("GPL");
