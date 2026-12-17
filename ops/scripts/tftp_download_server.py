#!/usr/bin/env python3
# Minimal TFTP server supporting RRQ (download / READ) requests.
# Used to serve kernel.bin / root.bin to U-Boot's `tftpboot` during recovery.
#
# Usage: python tftp_download_server.py <dir> [bind_ip] [port]
#   e.g. python tftp_download_server.py /tmp/pt952g-tftp 192.168.5.7
#
# U-Boot on PT952G: ipaddr=192.168.5.3, serverip=192.168.5.7, netmask /24
import socket, struct, sys, os

ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
HOST = sys.argv[2] if len(sys.argv) > 2 else '0.0.0.0'
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 69
BLOCK = 512

def err(sock, addr, code, msg):
    pkt = struct.pack('>HH', 3, code) + msg.encode() + b'\x00'
    sock.sendto(pkt, addr)

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
sock.bind((HOST, PORT))
print(f'TFTP RRQ server on {HOST}:{PORT} -> {ROOT}', flush=True)

while True:
    data, addr = sock.recvfrom(2048)
    if len(data) < 4:
        continue
    opcode = struct.unpack('>H', data[:2])[0]
    if opcode != 1:  # only handle RRQ
        err(sock, addr, 4, 'only RRQ supported')
        continue
    parts = data[2:].split(b'\x00')
    filename = parts[0].decode('utf-8', 'replace') if parts else ''
    filename = os.path.basename(filename)
    path = os.path.join(ROOT, filename)
    print(f'RRQ {filename} from {addr}', flush=True)
    if not os.path.isfile(path):
        err(sock, addr, 1, 'file not found')
        continue
    with open(path, 'rb') as f:
        block = 1
        while True:
            chunk = f.read(BLOCK)
            pkt = struct.pack('>HH', 3, block) + chunk
            sock.sendto(pkt, addr)
            # wait ACK
            sock.settimeout(3.0)
            while True:
                try:
                    ack, a = sock.recvfrom(1024)
                except socket.timeout:
                    # retransmit same block
                    sock.sendto(pkt, addr)
                    continue
                if len(ack) >= 4 and struct.unpack('>H', ack[:2])[0] == 4:
                    ackblock = struct.unpack('>H', ack[2:4])[0]
                    if ackblock == block:
                        break
            if len(chunk) < BLOCK:
                print(f'  sent {filename} ({block} blocks)', flush=True)
                break
            block += 1
            if block > 65535:
                break
    sock.settimeout(None)
