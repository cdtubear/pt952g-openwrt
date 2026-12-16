#!/usr/bin/env python3
"""
Split an OpenWrt sysupgrade.bin (tar with sysupgrade-<board>/{CONTROL,kernel,root})
into kernel.bin and root.bin for raw-MTD flashing of PT952G bank B
(k1=mtd6, rootfs=mtd7).

Usage:
    python split_sysupgrade.py <sysupgrade.bin> <outdir>
Outputs:
    <outdir>/kernel.bin   (uImage, flashed to /dev/mtd6 "k1")
    <outdir>/root.bin     (squashfs, flashed to /dev/mtd7 "rootfs")
"""
import sys, os, tarfile, hashlib


def md5(path):
    h = hashlib.md5()
    with open(path, 'rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    src, outdir = sys.argv[1], sys.argv[2]
    os.makedirs(outdir, exist_ok=True)
    wanted = {}
    with tarfile.open(src, 'r:*') as tf:
        members = tf.getmembers()
        board_dir = None
        for m in members:
            if m.isdir() and m.name.startswith('sysupgrade-'):
                board_dir = m.name.rstrip('/')
                break
        if not board_dir:
            print('ERROR: no sysupgrade-<board>/ dir in', src, file=sys.stderr)
            return 1
        PAD = 65536  # 64K: multiple of NAND page (2048) and busybox cat buffer
        for key in ('kernel', 'root'):
            member = tf.getmember(f'{board_dir}/{key}')
            dst = os.path.join(outdir, f'{key}.bin')
            size = 0
            with tf.extractfile(member) as fi, open(dst, 'wb') as fo:
                while True:
                    b = fi.read(1 << 20)
                    if not b:
                        break
                    fo.write(b)
                    size += len(b)
                # Pad with 0xFF so mtdchar write is NAND-page aligned; the
                # stock system has no mtd tool, plain `cat > /dev/mtdN` fails
                # with "attempt to write non page aligned data" otherwise.
                rem = size % PAD
                if rem:
                    fo.write(b'\xff' * (PAD - rem))
            wanted[key] = (dst, os.path.getsize(dst), md5(dst))
    for key, (dst, size, digest) in wanted.items():
        print(f'{key}.bin  {size} bytes  md5={digest}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
