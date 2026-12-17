#!/usr/bin/env python3
# Flash a uImage directly to k1 (mtd6) over SSH -- seconds, no serial/YMODEM.
# Rollback: flash ops/tmp/flash-lanfix/kernel.bin the same way.
import paramiko, sys, time, hashlib

local = sys.argv[1] if len(sys.argv) > 1 else 'ops/tmp/uImage-pcierv1.bin'
remote = '/tmp/uImage-new.bin'
local_md5 = hashlib.md5(open(local, 'rb').read()).hexdigest()
print('local md5:', local_md5)

c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect('192.168.5.1', username='root', password='password',
          allow_agent=False, look_for_keys=False, timeout=20)

def run(cmd, t=30):
    i, o, e = c.exec_command(cmd, timeout=t)
    return o.read().decode(errors='replace').strip(), e.read().decode(errors='replace').strip()

# upload via exec channel `cat > remote` (dropbear has no sftp-server)
print('uploading via stdin...')
data = open(local, 'rb').read()
chan = c.get_transport().open_session()
chan.exec_command('cat > ' + remote)
chan.sendall(data)
chan.shutdown_write()
rc = chan.recv_exit_status()
chan.close()
if rc != 0:
    print('upload failed rc=%d' % rc); c.close(); sys.exit(1)
out, _ = run('md5sum ' + remote)
print('remote md5:', out)
if local_md5 not in out:
    print('MD5 MISMATCH -- abort'); c.close(); sys.exit(1)

# write k1 (mtd6)
print('writing k1 (mtd6)...')
out, err = run('mtd write ' + remote + ' k1', t=120)
print('mtd write out:', out, err)
if 'Writing' not in out and 'bytes from' not in out and err:
    print('WARN: unexpected mtd output')

# verify readback md5 of k1 (only the written kernel size, not whole 8MB partition)
kbytes = __import__('os').path.getsize(local)
print('verifying k1 readback (%d bytes)...' % kbytes)
out, _ = run('dd if=/dev/mtd6 of=/tmp/k1-read.bin bs=%d count=1 2>/dev/null; md5sum /tmp/k1-read.bin' % kbytes, t=60)
print('k1 readback md5:', out)
if local_md5 not in out:
    print('READBACK MISMATCH -- abort (do NOT reboot)'); c.close(); sys.exit(1)
print('readback OK')

print('rebooting...')
try:
    run('reboot', t=5)
except Exception:
    pass
c.close()
print('REBOOT SENT')
