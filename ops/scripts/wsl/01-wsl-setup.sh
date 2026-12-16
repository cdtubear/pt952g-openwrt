#!/bin/bash
# =============================================================================
# PT952G 本地 WSL2 编译环境 - 阶段 1：apt 依赖安装
# 发行版: Ubuntu-D (Ubuntu 24.04.5 LTS, WSL2, 导入于 D:\WSL\Ubuntu-D)
# 对齐 .github/workflows/build.yml 的 "Install build dependencies" 步骤，
# 另补本地编译常用工具。以 root 运行:
#   wsl -d Ubuntu-D -u root -- bash /mnt/d/project/laipu/pt952g-openwrt/ops/scripts/wsl/01-wsl-setup.sh
# 日志: /mnt/d/project/laipu/pt952g-openwrt/ops/logs/wsl-setup.log
# =============================================================================
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

LOG=/mnt/d/project/laipu/pt952g-openwrt/ops/logs/wsl-setup.log
mkdir -p "$(dirname "$LOG")"
exec > >(tee -a "$LOG") 2>&1

echo "===== [$(date '+%F %T')] WSL setup start ====="
echo "whoami=$(whoami)  kernel=$(uname -r)  pwd=$(pwd)"

echo "--- apt update ---"
apt-get update -qq

echo "--- install core build deps (aligned with build.yml) ---"
apt-get install -y -qq \
  build-essential clang flex bison g++ gawk gcc-multilib g++-multilib \
  gettext git libncurses-dev libssl-dev python3-setuptools python3-pip \
  python3-dev rsync swig unzip zlib1g-dev file wget curl ccache bc libelf-dev

echo "--- install extra local-build tools (non-fatal if a name is missing) ---"
apt-get install -y -qq \
  dosfstools mtools xz-utils bzip2 gzip perl patch diffutils \
  python3-yaml python3-ply || echo "WARN: some extra packages failed (non-fatal)"

echo "--- tool versions ---"
gcc --version | head -1
g++ --version | head -1
git --version
python3 --version
make --version | head -1
echo "===== [$(date '+%F %T')] WSL setup DONE ====="
