#!/usr/bin/env python3
"""
PT952G 快路径升级（OpenWrt 已运行、reboot 已修好时首选）：
    python sysupgrade_ssh.py <sysupgrade.bin> [--host 192.168.5.1] [--no-config]

By default configuration is KEPT (matches LuCI "Keep settings" checked).
Pass --no-config only for a clean install (clears password/SSH keys/theme).

流程：
  1. paramiko SSH 登录 OpenWrt
  2. OpenWrt dropbear 无 sftp-server -> 用 exec 通道 `cat > /tmp/fw.bin` 流式写入
  3. 设备端 md5sum 校验
  4. sysupgrade -n /tmp/fw.bin （-n 不保留配置；--keep-config 则保留）
  5. 轮询等设备重启回来

注意：快速路径依赖设备上 reboot 已完成验证；若 SSH 不通请走
flash_stock_to_openwrt.ps1（原厂串口）或 U-Boot 串口保底。
"""
import argparse
import hashlib
import os
import socket
import sys
import time

import paramiko

KEY_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'id_pt952g')


def md5_file(path):
    h = hashlib.md5()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def exec_cmd(client, cmd, timeout=60):
    stdin, stdout, stderr = client.exec_command(cmd, timeout=timeout)
    out = stdout.read().decode(errors='replace')
    err = stderr.read().decode(errors='replace')
    rc = stdout.channel.recv_exit_status()
    return rc, out, err


def upload_via_stdin(client, local_path, remote_path):
    """dropbear has no sftp-server: stream file to `cat > remote`."""
    with open(local_path, 'rb') as f:
        data = f.read()
    chan = client.get_transport().open_session()
    chan.exec_command(f'cat > {remote_path}')
    chan.sendall(data)
    chan.shutdown_write()
    rc = chan.recv_exit_status()
    chan.close()
    return rc


def wait_ssh(host, port=22, timeout=180):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            s = socket.create_connection((host, port), timeout=2)
            s.close()
            return True
        except OSError:
            time.sleep(2)
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('firmware')
    ap.add_argument('--host', default='192.168.5.1')
    ap.add_argument('--port', type=int, default=22)
    ap.add_argument('--user', default='root')
    ap.add_argument('--password', default='')
    # Keep configuration by default (matches LuCI "Keep settings" checkbox).
    # Use --no-config only for a clean install / when changing config format.
    ap.add_argument('--no-config', action='store_true')
    ap.add_argument('--timeout', type=int, default=180)
    args = ap.parse_args()

    local_md5 = md5_file(args.firmware)
    print(f'local {args.firmware} md5={local_md5}')

    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    # Try several auth methods in turn (this old dropbear is picky about
    # auth handshake; a single connect() with pkey+password can fail even
    # when one of them alone works).
    pkey = None
    if os.path.exists(KEY_PATH):
        try:
            pkey = paramiko.RSAKey.from_private_key_file(KEY_PATH)
        except Exception:
            pkey = None
    attempts = []
    if args.password:
        attempts.append(('password', dict(password=args.password, pkey=None)))
    if pkey:
        attempts.append(('pubkey', dict(password=None, pkey=pkey)))
    attempts.append(('none/blank', dict(password='', pkey=None)))

    connected = False
    last_err = None
    for label, kw in attempts:
        try:
            client.connect(args.host, port=args.port, username=args.user,
                           allow_agent=False, look_for_keys=False, timeout=10, **kw)
            print(f'ssh auth via {label}')
            connected = True
            break
        except Exception as e:
            last_err = e
    if not connected:
        print('ERROR: SSH auth failed with all methods:', repr(last_err), file=sys.stderr)
        return 1

    rc, out, err = exec_cmd(client, 'cat /etc/openwrt_release 2>/dev/null | head -5; uname -r')
    print('device:', out.strip())

    print('uploading via ssh stdin (cat > /tmp/fw.bin)...')
    rc = upload_via_stdin(client, args.firmware, '/tmp/fw.bin')
    if rc != 0:
        print(f'upload failed rc={rc}', file=sys.stderr)
        return 1

    rc, out, _ = exec_cmd(client, 'md5sum /tmp/fw.bin')
    print('device md5:', out.strip())
    if local_md5 not in out:
        print('ERROR: md5 mismatch after upload', file=sys.stderr)
        return 1

    flags = '-n' if args.no_config else ''
    print(f'running sysupgrade {flags} /tmp/fw.bin ...')
    try:
        rc, out, err = exec_cmd(client, f'sysupgrade {flags} /tmp/fw.bin', timeout=60)
        print(out.strip())
        if err.strip():
            print(err.strip(), file=sys.stderr)
    except Exception as e:
        print('(connection dropped during sysupgrade - expected):', e)

    try:
        client.close()
    except Exception:
        pass

    print('waiting for device to come back (ssh port)...')
    if wait_ssh(args.host, args.port, args.timeout):
        print('device is back online')
        return 0
    print('WARN: device did not come back within timeout', file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main())
