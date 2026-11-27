#!/usr/bin/env bash
# 给 WSA(Windows Subsystem for Android) 编译一个内置 SukiSU Nova 的 x86_64 内核
# 用法: ./build-wsa-sukisu.sh /mnt/c/WSA/kernel [输出目录]
#   第 1 个参数 = 从 WSA 安装目录里拿出来的原始 kernel 文件(用来提取当前内核 .config)
# 在 WSL2 Ubuntu / 原生 Linux 里跑, 不要在 Windows 的 PowerShell 里跑
set -euo pipefail

WSA_KERNEL="${1:?用法: $0 /mnt/c/WSA/kernel [outdir]}"
OUT="${2:-$PWD/out}"
SRC="${SRC:-$PWD/android_kernel_microsoft_wsa}"
BRANCH="${BRANCH:-A13-release}"     # A13-release=官方 WSA 5.15 源码镜像; 6.1 用 krnl.lnx.6.1.port
JOBS="$(nproc)"

echo "== [0/5] 依赖"
sudo apt-get update -qq
sudo apt-get install -y -qq build-essential bc bison flex libssl-dev libelf-dev \
    git curl python3 rsync cpio kmod xz-utils

echo "== [1/5] 内核源码 ($BRANCH)"
if [ ! -d "$SRC/.git" ]; then
  git clone --depth=1 -b "$BRANCH" \
    https://github.com/crrashh1542/android_kernel_microsoft_wsa.git "$SRC"
fi
cd "$SRC"

echo "== [2/5] 从 WSA 现有 kernel 提取 .config"
if scripts/extract-ikconfig "$WSA_KERNEL" > .config 2>/dev/null && [ -s .config ]; then
  echo "   ok: 从 $WSA_KERNEL 提取到 $(wc -l < .config) 行配置"
else
  echo "   !! 提取失败, 请改用: adb shell zcat /proc/config.gz > .config  然后重跑本脚本"
  exit 1
fi
cp .config ".config.wsa-backup"

echo "== [3/5] 集成 SukiSU Nova (main 分支, kprobes hook)"
curl -LSs "https://git.zako.shirkneko.top:20004/shirkneko/SukiSU/raw/branch/main/kernel/setup.sh" | bash -s main

echo "== [4/5] 打开必需配置项"
# CONFIG_KSU 依赖 KPROBES + EXT4_FS; 用 gcc 编 5.15 要关掉 clang 专属的 LTO/CFI
./scripts/config --file .config \
  -e KPROBES -e KRETPROBES -e EXT4_FS \
  -e KSU -e KSU_MANUAL_SU \
  -e KALLSYMS -e KALLSYMS_ALL || true
./scripts/config --file .config \
  -d LTO_CLANG -d LTO_CLANG_THIN -d LTO_CLANG_FULL -d LTO_CLANG_FULL \
  -d CFI_CLANG -d CFI_PERMISSIVE \
  -d DEBUG_INFO -d DEBUG_INFO_DWARF4 -d DEBUG_INFO_DWARF5 -d DEBUG_INFO_BTF || true
make ARCH=x86_64 olddefconfig
grep -E '^CONFIG_(KSU|KPROBES|EXT4_FS)=' .config

echo "== [5/5] 编译 bzImage"
make ARCH=x86_64 -j"$JOBS" bzImage

mkdir -p "$OUT"
cp arch/x86/boot/bzImage "$OUT/kernel"
ls -l "$OUT/kernel"
echo
echo "完成. 把 $OUT/kernel 覆盖到 WSA 安装目录的 kernel 文件(先备份原文件), 重启 WSA."
