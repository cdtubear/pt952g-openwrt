#!/usr/bin/env python3
# Robust kallsyms parser for stock PT952G vmlinux (Linux 3.18, MIPS 32-bit big-endian).
# Layout (no CONFIG_KALLSYMS_BASE_RELATIVE):
#   kallsyms_addresses[num_syms] : u32
#   kallsyms_num_syms            : u32
#   kallsyms_names[]             : per sym: 1 byte len + len token-index bytes
#   kallsyms_markers[ceil(num/256)]: u32   <-- 32-bit, NOT u16
#   kallsyms_token_table[256]     : 256 NUL-terminated strings
#   kallsyms_token_index[256]     : u16
import struct

D = open('/srv/reverse/vmlinux_xz', 'rb').read()
ADDR_OFF = 0x14b0000
NUM_SYMS = 2004

addrs = [struct.unpack('>I', D[ADDR_OFF + 4*k:ADDR_OFF + 4*k + 4])[0]
         for k in range(NUM_SYMS)]

p = ADDR_OFF + NUM_SYMS * 4
num = struct.unpack('>I', D[p:p+4])[0]
print('num_syms field:', num, 'at', hex(p))
assert num == NUM_SYMS, f'num mismatch {num}'

# Parse kallsyms_names
idx = p + 4
entries = []
for _ in range(NUM_SYMS):
    l = D[idx]; idx += 1
    toks = D[idx:idx+l]; idx += l
    entries.append(toks)
names_end = idx
print('names region end:', hex(names_end))

# markers: ceil(num/256) u32
nmark = (NUM_SYMS + 255) // 256
markers_off = names_end
markers = [struct.unpack('>I', D[markers_off + 4*k:markers_off + 4*k + 4])[0]
           for k in range(nmark)]
print('markers:', nmark, 'at', hex(markers_off), [hex(m) for m in markers])

# token table right after markers
tp = markers_off + 4 * nmark
tokens = []
for k in range(256):
    e = D.find(b'\x00', tp)
    if e < 0:
        print('token table truncated at', k); break
    tokens.append(D[tp:e]); tp = e + 1
print('token_table at', hex(markers_off + 4*nmark), 'end', hex(tp), 'tokens', len(tokens))
print('sample tokens:', [t.decode(errors='replace') for t in tokens[:20]])

token_table_off = markers_off + 4 * nmark
token_index_off = tp
tidx = [struct.unpack('>H', D[token_index_off + 2*k:token_index_off + 2*k + 2])[0]
        for k in range(256)]

def decode(toks):
    out = bytearray()
    for t in toks:
        s = token_table_off + tidx[t]
        e = D.find(b'\x00', s)
        if e < 0:
            out += b'?'; continue
        out += D[s:e]
    return out.decode('ascii', 'replace')

syms = [(addrs[k], decode(entries[k])) for k in range(NUM_SYMS)]
with open('/srv/reverse/kallsyms.txt', 'w') as f:
    for a, n in syms:
        f.write(f'{a:08x} {n}\n')
print('saved kallsyms.txt, total', len(syms))
print('=== sample first 15 ===')
for a, n in syms[:15]:
    print(f'{a:#010x} {n}')
print('=== WiFi/PCIe symbols ===')
for a, n in syms:
    if any(x in n.lower() for x in ['pcie_reset','init_hw_pci','initpon8192',
                                    '8192cd_init','pcie','rtl8192']):
        print(f'{a:#010x} {n}')
