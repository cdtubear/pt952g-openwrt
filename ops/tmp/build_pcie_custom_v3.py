#!/usr/bin/env python3
# v3: SINGLE hostcfg+0x1008 trigger (v1 style, did NOT deadlock) + longer poll
#     + diagnostics. v2's 10x trigger retry caused deadlock; v1 single trigger
#     was safe but poll was only 100ms. Keep single trigger, extend poll to 5s.
s = open('/srv/reverse/pcie-realtek.custom_v2.c').read()

old = '''\t/* PT952G: stock link-up detection. The original working firmware used a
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
new = '''\t/* PT952G: SINGLE link-training trigger then poll. v2's 10x retry
\t * deadlocked the bus; v1's single trigger was safe but its 100ms poll was
\t * too short. Keep exactly one 1->0x81 trigger and poll up to 5s. */
\t__raw_writel(0x1, pcie->hostcfg_base + RTPCIE_HOSTCFG_TRAIN);
\tudelay(100);
\t__raw_writel(0x81, pcie->hostcfg_base + RTPCIE_HOSTCFG_TRAIN);

\tval = __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS);
\tPCIE_DBG("single-trigger link before poll=0x%08x (low5=0x%x)\\n",
\t\t val, val & 0x1f);
\terr = readl_poll_timeout(pcie->hostcfg_base + RTPCIE_LINK_STATUS, val,
\t\t\t\t (val & 0x1f) == RTPCIE_LINKUP_VAL,
\t\t\t\t 10000, 5000000);
\tval = __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS);
\tPCIE_DBG("link after poll=0x%08x (low5=0x%x) err=%d\\n",
\t\t val, val & 0x1f, err);
\tif (err) {
\t\tdev_err(pcie->dev, "PCIE Link Up Failed!\\n");
\t\tphy_exit(pcie->phy);
\t\treturn err;
\t}
'''
assert old in s, 'trigger block anchor not found'
s = s.replace(old, new, 1)
open('/srv/reverse/pcie-realtek.custom_v3.c', 'w').write(s)
print('WROTE v3 (single trigger + 5s poll)', len(s), 'bytes')
