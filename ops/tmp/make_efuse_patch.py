#!/usr/bin/env python3
# Generate a correct unified diff for the rtlwifi efuse big-endian fix.
import subprocess, os

SRC = '/srv/reverse/efuse.orig.c'
DST = '/srv/reverse/efuse.fixed.c'
ORIG = '/srv/openwrt/build_dir/target-mips_24kc_musl/linux-realtek_rtl960x/mac80211-regular/backports-7.2/drivers/net/wireless/realtek/rtlwifi/efuse.c'

s = open(ORIG).read()
open(SRC, 'w').write(s)

pairs = [
    ('eeprom_id = *((u16 *)&hwinfo[0]);', 'eeprom_id = le16_to_cpup((__le16 *)&hwinfo[0]);'),
    ('rtlefuse->eeprom_vid = *(u16 *)&hwinfo[params[1]];', 'rtlefuse->eeprom_vid = le16_to_cpup((__le16 *)&hwinfo[params[1]]);'),
    ('rtlefuse->eeprom_did = *(u16 *)&hwinfo[params[2]];', 'rtlefuse->eeprom_did = le16_to_cpup((__le16 *)&hwinfo[params[2]]);'),
    ('rtlefuse->eeprom_svid = *(u16 *)&hwinfo[params[3]];', 'rtlefuse->eeprom_svid = le16_to_cpup((__le16 *)&hwinfo[params[3]]);'),
    ('rtlefuse->eeprom_smid = *(u16 *)&hwinfo[params[4]];', 'rtlefuse->eeprom_smid = le16_to_cpup((__le16 *)&hwinfo[params[4]]);'),
    ('rtlefuse->eeprom_version = *(u16 *)&hwinfo[params[7]];', 'rtlefuse->eeprom_version = le16_to_cpup((__le16 *)&hwinfo[params[7]]);'),
]
for a, b in pairs:
    n = s.count(a)
    print(f'{a[:50]}: {n} occurrence(s)')
    assert n == 1, f'expected 1, got {n}'
    s = s.replace(a, b, 1)
open(DST, 'w').write(s)

# generate unified diff with proper a/ b/ paths
r = subprocess.run(['diff', '-u', '--label', 'a/drivers/net/wireless/realtek/rtlwifi/efuse.c',
                    '--label', 'b/drivers/net/wireless/realtek/rtlwifi/efuse.c', SRC, DST],
                   capture_output=True, text=True)
patch = r.stdout
header = '''From: PT952G port (based on ADCDS/linux-intelbras-iwe3000n-v1)
Subject: [PATCH] rtlwifi: read efuse 16-bit fields little-endian

The RTL9607C is big-endian MIPS; plain *(u16*) reads of the little-endian
efuse shadow map byte-swap EEPROM ID 0x8129 -> 0x2981, failing autoload and
discarding the chip's real MAC/TX-power/xtal calibration (hostapd reaches
AP-ENABLED but no beacon). le16_to_cpup() is a no-op on little-endian.
Reference: ADCDS/linux-intelbras-iwe3000n-v1 rtlwifi-efuse-big-endian-eeprom-id.patch

'''
out = header + patch
p = '/mnt/d/project/laipu/pt952g-openwrt/rtl960x/patches/mac80211/999-rtlwifi-efuse-big-endian.patch'
open(p, 'w').write(out)
print('WROTE', p, len(out), 'bytes')
