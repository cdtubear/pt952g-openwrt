#!/bin/bash
# 第三轮增量编译 target/linux（dsa 恢复上游版后），日志 /srv/kernel-compile3.log。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/14-kernel-compile3.sh
set -uo pipefail
cd /srv/openwrt
export FORCE_UNSAFE_CONFIGURE=1
export PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

echo "=== kernel compile3 start $(date '+%F %T') ==="
make target/linux/compile V=s -j12 > /srv/kernel-compile3.log 2>&1
rc=$?
echo "KERNEL_COMPILE_EXIT=$rc" >> /srv/kernel-compile3.log
echo "=== kernel compile3 end rc=$rc $(date '+%F %T') ==="
exit $rc
