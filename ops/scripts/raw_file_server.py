#!/usr/bin/env python3
"""Send files over raw TCP, one file per connection in argv order.
Device:  nc <ip> <port> > /tmp/file.bin
Usage:   raw_file_server.py <port> <file1> <file2> ...
"""
import socket, sys

port = int(sys.argv[1])
files = sys.argv[2:]
srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(('0.0.0.0', port))
srv.listen(5)
print(f'ready port={port} files={files}', flush=True)
idx = 0
while True:
    conn, addr = srv.accept()
    if idx >= len(files):
        conn.close()
        continue
    path = files[idx]
    print(f'client {addr} -> {path}', flush=True)
    with open(path, 'rb') as f:
        while True:
            b = f.read(65536)
            if not b:
                break
            conn.sendall(b)
    idx += 1
    conn.close()
    print(f'sent {path} (idx now {idx})', flush=True)
