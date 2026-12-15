#!/usr/bin/env python3
# Minimal TFTP server that only accepts PUT (write) requests and saves files.
# Used to receive mtd backups from the device.
import socket, struct, sys, os

OUTDIR = sys.argv[1] if len(sys.argv) > 1 else r'C:\Users\Danny\AppData\Local\Temp\tftp_in'
os.makedirs(OUTDIR, exist_ok=True)
HOST = '0.0.0.0'
PORT = 69

def err(sock, addr, code, msg):
    pkt = struct.pack('>HH', 3, code) + msg.encode() + b'\x00'
    sock.sendto(pkt, addr)

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind((HOST, PORT))
print(f'TFTP PUT server listening on {HOST}:{PORT} -> {OUTDIR}', flush=True)

sessions = {}
while True:
    data, addr = sock.recvfrom(2048)
    if len(data) < 4:
        continue
    opcode = struct.unpack('>H', data[:2])[0]
    if opcode == 2:  # WRQ
        # parse filename\0mode\0
        rest = data[2:]
        parts = rest.split(b'\x00')
        filename = parts[0].decode('utf-8', 'replace')
        filename = os.path.basename(filename) or 'unnamed.bin'
        outpath = os.path.join(OUTDIR, filename)
        sessions[addr] = {'path': outpath, 'f': open(outpath, 'wb'), 'block': 0}
        print(f'PUT {filename} from {addr}', flush=True)
        sock.sendto(struct.pack('>HH', 4, 0), addr)  # ACK block 0
    elif opcode == 3:  # DATA
        s = sessions.get(addr)
        if not s:
            err(sock, addr, 5, 'no session')
            continue
        block = struct.unpack('>H', data[2:4])[0]
        payload = data[4:]
        s['f'].write(payload)
        s['block'] = block
        sock.sendto(struct.pack('>HH', 4, block), addr)
        if len(payload) < 512:
            s['f'].close()
            print(f'DONE {s["path"]} bytes={os.path.getsize(s["path"])}', flush=True)
            del sessions[addr]
    else:
        err(sock, addr, 4, 'unsupported')
