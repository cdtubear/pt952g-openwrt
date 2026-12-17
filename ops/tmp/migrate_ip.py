#!/usr/bin/env python3
# Migrate PT952G management IP 192.168.1.x -> 192.168.5.x (1.1 conflicts with LAN).
# Mapping: device .1 -> .1, PC .2 -> .2, U-Boot ipaddr .3 -> .3, serverip .7 -> .7
# Order matters: replace longer/more-specific first.
import os, re

ROOT = r'D:\project\laipu\pt952g-openwrt'

# Files that are ACTIVE config / scripts / current-state docs -> replace all refs.
ACTIVE = [
    'files/etc/config/network',
    'files/etc/config/dhcp',
    # scripts
    'ops/scripts/backup_bulk.ps1', 'ops/scripts/backup_fast.ps1',
    'ops/scripts/backup_large.ps1', 'ops/scripts/backup_mtd.ps1',
    'ops/scripts/do_backup.ps1', 'ops/scripts/flash_stock_to_openwrt.ps1',
    'ops/scripts/probe_nc.ps1', 'ops/scripts/push_mtd.ps1',
    'ops/scripts/recv_mtd.ps1', 'ops/scripts/setup_ssh_key.py',
    'ops/scripts/sysupgrade_ssh.py', 'ops/scripts/tftp_download_server.py',
    'ops/scripts/tftp_put_test.ps1',
    'ops/tmp/flash_k1_ssh.py', 'ops/tmp/wifi_set_config.py',
    # current-state docs
    'README.md', 'rtl960x/README.md',
    'docs/PT952G-WiFi适配方案.md',
    'docs/PT952G-完整适配计划.md',
    'docs/pt952g-openwrt-install.md',
    'docs/pt952g-usb-progress.md',
    'docs/PT952G-LAN攻关方案.md',
    'docs/PROGRESS-变更文档同步记录.md',
    'docs/PT952G-WiFi逆向分析笔记.md',
]

PAIRS = [
    ('192.168.1.100', '192.168.5.100'),
    ('192.168.1.172', '192.168.5.172'),
    ('192.168.1.200', '192.168.5.200'),
    ('192.168.1.249', '192.168.5.249'),
    ('192.168.1.77',  '192.168.5.77'),
    ('192.168.1.1',   '192.168.5.1'),
    ('192.168.1.2',   '192.168.5.2'),
    ('192.168.1.3',   '192.168.5.3'),
    ('192.168.1.7',   '192.168.5.7'),
]

changed = []
for rel in ACTIVE:
    p = os.path.join(ROOT, rel)
    if not os.path.exists(p):
        print('SKIP (missing)', rel); continue
    with open(p, 'r', encoding='utf-8', errors='replace') as f:
        s = f.read()
    orig = s
    for a, b in PAIRS:
        s = s.replace(a, b)
    if s != orig:
        with open(p, 'w', encoding='utf-8', newline='') as f:
            f.write(s)
        changed.append(rel)

print('CHANGED %d files:' % len(changed))
for rel in changed:
    print('  ', rel)
