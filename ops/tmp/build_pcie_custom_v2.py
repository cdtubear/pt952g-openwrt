#!/usr/bin/env python3
# v2: add diagnostics + retry loop + longer poll, based on docs section 2.2
import re
s = open('/srv/reverse/pcie-realtek.custom.c').read()

# 1) phy_init result diagnostic
old = '''\terr = phy_init(pcie->phy);
\tif (err) {
\t\tdev_err(pcie->dev, "failed to initialize pcie-phy\\n");
\t\treturn err;
\t}
'''
new = '''\terr = phy_init(pcie->phy);
\tPCIE_DBG("phy_init ret=%d\\n", err);
\tif (err) {
\t\tdev_err(pcie->dev, "failed to initialize pcie-phy\\n");
\t\treturn err;
\t}
'''
assert old in s, 'phy_init anchor'
s = s.replace(old, new, 1)

# 2) replace single trigger + short poll with retry loop + diagnostics
old2 = '''\t/* PT952G: trigger link training: hostcfg+0x1008 write 1 then 0x81.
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

\tif (err) {
\t\tdev_err(pcie->dev, "PCIE Link Up Failed!\\n");
\t\tphy_exit(pcie->phy);
\t\treturn err;
\t}
'''
new2 = '''\t/* PT952G: stock link-up detection. The original working firmware used a
\t * retry loop that toggled hostcfg+0x1008 (1 -> 0x81) and polled (0x728 &
\t * 0x1f)==0x11. Retry is bounded and gentle (no GPIO/PHY re-reset) to avoid
\t * the deadlock seen when the bus is repeatedly hard-reset. */
\t{
\t\tint try;

\t\tfor (try = 0; try < 10; try++) {
\t\t\t__raw_writel(0x1, pcie->hostcfg_base + RTPCIE_HOSTCFG_TRAIN);
\t\t\tudelay(100);
\t\t\t__raw_writel(0x81, pcie->hostcfg_base + RTPCIE_HOSTCFG_TRAIN);

\t\t\terr = readl_poll_timeout(pcie->hostcfg_base + RTPCIE_LINK_STATUS,
\t\t\t\t\t val, (val & 0x1f) == RTPCIE_LINKUP_VAL,
\t\t\t\t\t 10000, 500000);
\t\t\tval = __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS);
\t\t\tPCIE_DBG("try %d link=0x%08x (low5=0x%x) err=%d\\n",
\t\t\t\t try, val, val & 0x1f, err);
\t\t\tif (!err)
\t\t\t\tbreak;
\t\t\tmdelay(50);
\t\t}
\t\tif (err) {
\t\t\tdev_err(pcie->dev, "PCIE Link Up Failed!\\n");
\t\t\tphy_exit(pcie->phy);
\t\t\treturn err;
\t\t}
\t}
'''
assert old2 in s, 'trigger anchor'
s = s.replace(old2, new2, 1)

open('/srv/reverse/pcie-realtek.custom_v2.c', 'w').write(s)
print('WROTE v2', len(s), 'bytes')
