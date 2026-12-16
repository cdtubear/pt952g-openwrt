#!/bin/bash
# 增量编译 target/linux（内核 + 模块），正确捕获退出码。
# 运行: wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/12-kernel-compile.sh
set -uo pipefail
cd /srv/openwrt
export FORCE_UNSAFE_CONFIGURE=1
export PATH=/srv/openwrt/staging_dir/host/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

echo "=== kernel compile2 start $(date '+%F %T') ==="
make target/linux/compile V=s -j12 > /srv/kernel-compile2.log 2>&1
rc=$?
echo "KERNEL_COMPILE_EXIT=$rc" >> /srv/kernel-compile2.log
echo "=== kernel compile2 end rc=$rc $(date '+%F %T') ==="
exit $rc
