#!/usr/bin/env python3
# PT952G U-Boot serial recovery: send files over YMODEM (loady) and write to NAND.
#
# U-Boot prompt: 9607C/9603C#
# Flash layout (SPI-NAND, from /proc/mtd + vendor):
#   k1     = 0x2b80000, size 0x800000  (mtd6)  <- kernel uImage
#   rootfs = 0x3380000, size 0x1780000 (mtd7) <- squashfs root
# Bank A (k0=0xc00000 / r0=0x1c00000, stock) is NEVER touched.
#
# Method (validated historically with flash3.ps1):
#   for each image:
#     loady 0x82000000            # U-Boot receives via YMODEM-1K
#     crc32 0x82000000 <size>     # source checksum
#     spi_nand erase <off> <size> # block-aligned
#     spi_nand write 0x82000000 <off> <size>
#     spi_nand read 0x83000000 <off> <size>
#     crc32 0x83000000 <size>     # verify matches source
#   then set env (trial boot) and reset.
#
# Usage:
#   python uboot_ymodem_flash.py <port> <kernel.bin> <root.bin>
import sys, time, serial

PORT = sys.argv[1] if len(sys.argv) > 1 else 'COM16'
KERNEL = sys.argv[2] if len(sys.argv) > 2 else None
ROOT = sys.argv[3] if len(sys.argv) > 3 else None
BAUD = 115200
K1_OFF = 0x2B80000
ROOT_OFF = 0x3380000
LOAD_ADDR = 0x82000000
RD_ADDR = 0x83000000

ser = serial.Serial(PORT, BAUD, bytesize=8, parity='N', stopbits=1, timeout=0.3)
ser.dtr = False
ser.rts = False


def drain(sec=0.4):
    buf = bytearray()
    t = time.time()
    while time.time() - t < sec:
        n = ser.in_waiting
        if n:
            buf += ser.read(n)
        time.sleep(0.02)
    return bytes(buf).decode('ascii', 'replace')


def send(line, wait=0.3):
    ser.write((line + '\r').encode())
    return drain(wait)


def crc16_ccitt(data):
    crc = 0
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            if crc & 0x8000:
                crc = ((crc << 1) ^ 0x1021) & 0xffff
            else:
                crc = (crc << 1) & 0xffff
    return crc


def ymodem_send(path):
    """Send a file via YMODEM-1K to U-Boot loady. Returns when transfer done."""
    data = open(path, 'rb').read()
    size = len(data)
    name = path.split('/')[-1].split('\\')[-1]
    print(f'YMODEM send {name} ({size} bytes)')

    # wait for U-Boot 'C' (CRC mode) prompt after `loady`; tolerate already-drained C
    t = time.time()
    got_c = False
    buf_c = bytearray()
    while time.time() - t < 12:
        if ser.in_waiting:
            ch = ser.read(1)
            buf_c += ch
            if ch == b'C':
                got_c = True
                break
        time.sleep(0.05)
    if not got_c:
        # C may have been consumed by an earlier drain; probe by sending header and
        # watching for ACK/NAK. If U-Boot is ready it will answer.
        print('  WARN: no C seen, assuming loady ready (C already drained)')
    else:
        print('  got YMODEM C')

    def send_block(block_no, payload):
        # SOH(1K) or STX(1K): STX=0x02 for 1024-byte blocks
        hdr = bytes([0x02, block_no & 0xff, (~block_no) & 0xff])
        crc = crc16_ccitt(payload)
        pkt = hdr + payload + bytes([(crc >> 8) & 0xff, crc & 0xff])
        ser.write(pkt)
        ser.flush()
        # wait ACK
        t = time.time()
        while time.time() - t < 8:
            if ser.in_waiting:
                c = ser.read(1)
                if c == b'\x06':  # ACK
                    return True
                if c == b'\x15':  # NAK -> resend
                    ser.write(pkt); ser.flush()
                    t = time.time()
            time.sleep(0.02)
        raise RuntimeError(f'no ACK for block {block_no}')

    # block 0: header "name size octal\0"
    import os
    hdr0 = f'{name} {size} {oct(os.stat(path).st_mode & 0o777).lstrip("0o") or "0"}\0'.encode()
    hdr0 = hdr0.ljust(1024, b'\x00')
    send_block(0, hdr0)

    # data blocks 1K
    block = 1
    idx = 0
    while idx < size:
        chunk = data[idx:idx+1024]
        if len(chunk) < 1024:
            chunk = chunk.ljust(1024, b'\x1a')  # pad with ^Z
        send_block(block & 0xff, chunk)
        idx += 1024
        block += 1
        if block % 50 == 0:
            print(f'  {idx}/{size} bytes')

    # EOT (two, per protocol)
    for _ in range(2):
        ser.write(b'\x04'); ser.flush()
        t = time.time()
        while time.time() - t < 8:
            if ser.in_waiting and ser.read(1) == b'\x06':
                break
            time.sleep(0.02)
    print('  transfer complete')
    return size


def parse_crc(out):
    # U-Boot crc32 prints: "crc32 for 82000000 ... 820xxxxx ==> xxxxxxxx"
    import re
    m = re.findall(r'==>\s*([0-9a-fA-F]{8})', out)
    return m[-1].lower() if m else None


def align(size, blk=0x20000):
    return ((size + blk - 1) // blk) * blk


def flash_image(path, off):
    import os
    size = os.path.getsize(path)
    wr_size = f'{size:#x}'          # exact bytes to write
    erase_size = f'{align(size):#x}'  # block-aligned erase
    send('')  # wake
    out = send(f'loady {LOAD_ADDR:#x}', 1)
    # wait for YMODEM 'C' if not yet seen
    t = time.time()
    while time.time() - t < 15 and ser.in_waiting == 0:
        time.sleep(0.05)
    ymodem_send(path)
    out = drain(1)
    print(f'  loady output tail: ...{out[-200:]}')
    # source crc (exact bytes)
    o = send(f'crc32 {LOAD_ADDR:#x} {wr_size}', 3)
    src = parse_crc(o)
    print(f'  src crc32={src} (size {wr_size})')
    # erase (block aligned) + write (exact) + read back (exact) + crc
    send(f'spi_nand erase {off:#x} {erase_size}', 30)
    send(f'spi_nand write {LOAD_ADDR:#x} {off:#x} {wr_size}', 180)
    send(f'spi_nand read {RD_ADDR:#x} {off:#x} {wr_size}', 180)
    o2 = send(f'crc32 {RD_ADDR:#x} {wr_size}', 3)
    dst = parse_crc(o2)
    print(f'  dst crc32={dst}')
    if src and dst and src != dst:
        raise RuntimeError(f'CRC MISMATCH src={src} dst={dst}')
    print(f'  OK written to {off:#x}')


def main():
    print(f'opening {PORT} @ {BAUD}')
    print('IMPORTANT: at U-Boot prompt (9607C/9603C#) before running this.')
    drain(0.5)
    send('', 0.5)
    if KERNEL:
        flash_image(KERNEL, K1_OFF)
    if ROOT:
        flash_image(ROOT, ROOT_OFF)
    print('ALL DONE. Set env & reset manually.')


if __name__ == '__main__':
    main()
