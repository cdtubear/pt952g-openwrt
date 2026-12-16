#!/usr/bin/env python3
"""Deploy an SSH public key to the PT952G OpenWrt box via serial console,
then verify key-based SSH login. Avoids the dropbear/musl password issue.
Private key is saved locally to ops/scripts/id_pt952g (git-ignored).
"""
import sys, time, serial, paramiko, os

PORT = 'COM16'
HOST = '192.168.1.1'
KEY_PATH = os.path.join(os.path.dirname(__file__), 'id_pt952g')

def ser_send(ser, cmd, wait=0.5):
    ser.write((cmd + '\r').encode())
    time.sleep(wait)
    buf = b''
    ser.timeout = 0.2
    t = time.time()
    while time.time() - t < wait + 0.3:
        try:
            n = ser.in_waiting
            if n:
                buf += ser.read(n)
        except Exception:
            pass
        time.sleep(0.02)
    return buf.decode('ascii', 'replace')

# 1. generate / load key
if os.path.exists(KEY_PATH):
    key = paramiko.RSAKey.from_private_key_file(KEY_PATH)
    print('loaded existing key')
else:
    key = paramiko.RSAKey.generate(2048)
    key.write_private_key_file(KEY_PATH)
    print('generated new RSA key ->', KEY_PATH)

pub = 'ssh-rsa ' + key.get_base64() + ' pt952g'
print('pubkey len', len(pub))

# 2. deploy via serial
ser = serial.Serial(PORT, 115200, timeout=0.2, dsrdtr=False, rtscts=False)
ser.dtr = False
ser.rts = False
time.sleep(0.3)
ser_send(ser, '', 0.3)
ser_send(ser, '\r', 0.4)
# ensure we are at a shell prompt (may be at login)
out = ser_send(ser, 'echo KEYDEPLOY_READY', 0.6)
if 'KEYDEPLOY_READY' not in out:
    # try login
    ser_send(ser, 'root', 0.3)
    ser_send(ser, 'PT952g@2026', 0.4)
    out = ser_send(ser, 'echo KEYDEPLOY_READY', 0.6)
print('shell check:', 'KEYDEPLOY_READY' in out)

# mkdir + write pubkey (single echo line; base64 has no shell-special chars)
cmds = [
    'mkdir -p /etc/dropbear',
    "echo '%s' > /etc/dropbear/authorized_keys" % pub,
    'chmod 600 /etc/dropbear/authorized_keys',
    'wc -c /etc/dropbear/authorized_keys',
]
for c in cmds:
    o = ser_send(ser, c, 0.7)
    print('>', c[:40], '=>', o.strip().split('\n')[-1][:60])
ser.close()

# 3. verify key-based SSH
time.sleep(1)
c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
try:
    c.connect(HOST, username='root', pkey=key, timeout=10,
              allow_agent=False, look_for_keys=False)
    stdin, stdout, stderr = c.exec_command('echo SSH_KEY_OK; uptime')
    print(stdout.read().decode())
    c.close()
    print('RESULT: SSH KEY AUTH SUCCESS')
except Exception as e:
    print('RESULT: SSH KEY AUTH FAILED:', repr(e))
    sys.exit(1)
