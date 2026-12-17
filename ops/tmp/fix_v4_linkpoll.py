#!/usr/bin/env python3
# v4 got link=0x...11 (low5=0x11, LINK UP) but readl_poll_timeout uses readl()
# which byte-swaps under CONFIG_SWAP_IO_SPACE -> misjudges as -145.
# Fix: manual poll with __raw_readl (same as our diagnostic print).
files = [
    '/srv/openwrt/target/linux/realtek/files-6.18/drivers/pci/controller/pcie-realtek.c',
    '/mnt/d/project/laipu/pt952g-openwrt/rtl960x/patches/kernel-6.18/files-6.18/drivers/pci/controller/pcie-realtek.c',
]
old = '''\t\t/* 6. Poll link up: (0x728 & 0x1f) == 0x11 */
\t\terr = readl_poll_timeout(pcie->hostcfg_base + RTPCIE_LINK_STATUS,
\t\t\t\t\t val, (val & 0x1f) == RTPCIE_LINKUP_VAL,
\t\t\t\t\t 10000, 300000);
\t\tdev_info(pcie->dev, "PCIEDBG port0 retry=%d link=0x%x err=%d\\n",
\t\t\t retry, __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS), err);
\t\tif (!err)
\t\t\tbreak;
'''
new = '''\t\t/* 6. Poll link up with __raw_readl (readl() byte-swaps under
\t\t * CONFIG_SWAP_IO_SPACE and misjudges a real link-up as timeout). */
\t\t{
\t\t\tint to;

\t\t\terr = -110;
\t\t\tfor (to = 0; to < 300; to++) {
\t\t\t\tval = __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS);
\t\t\t\tif ((val & 0x1f) == RTPCIE_LINKUP_VAL) {
\t\t\t\t\terr = 0;
\t\t\t\t\tbreak;
\t\t\t\t}
\t\t\t\tmdelay(1);
\t\t\t}
\t\t}
\t\tdev_info(pcie->dev, "PCIEDBG port0 retry=%d link=0x%x err=%d\\n",
\t\t\t retry, __raw_readl(pcie->hostcfg_base + RTPCIE_LINK_STATUS), err);
\t\tif (!err)
\t\t\tbreak;
'''
for p in files:
    try:
        s = open(p).read()
    except FileNotFoundError:
        print('SKIP', p); continue
    if new in s:
        print('ALREADY', p); continue
    if old not in s:
        print('PATTERN NOT FOUND', p); continue
    open(p, 'w').write(s.replace(old, new, 1))
    print('PATCHED', p)
