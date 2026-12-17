#!/usr/bin/env python3
# Fix the C string that got a literal newline embedded by the generator.
files = [
    '/srv/openwrt/target/linux/realtek/files-6.18/drivers/pci/controller/pcie-realtek.c',
    '/srv/reverse/pcie-realtek.v4.c',
    '/mnt/d/project/laipu/pt952g-openwrt/rtl960x/patches/kernel-6.18/files-6.18/drivers/pci/controller/pcie-realtek.c',
]
needle = b'control block\n");'
replacement = b'control block\\n");'
for p in files:
    try:
        b = open(p, 'rb').read()
    except FileNotFoundError:
        print('SKIP', p); continue
    n = b.count(needle)
    if n:
        b = b.replace(needle, replacement)
        open(p, 'wb').write(b)
        print('FIXED', p, 'count', n)
    else:
        print('NOT FOUND', p)
