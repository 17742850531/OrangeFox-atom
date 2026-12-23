#!/bin/bash
# 直接驱动 ninja 编译（跳过 soong_ui 的 soong_build 6 分钟/kati 阶段，用于 10 分钟重启窗口内累计编译）
# 前置条件: /home/user/ofout/soong/build.ninja、build-twrp_atom.ninja、build-twrp_atom-package.ninja 已由 soong_build / ckati 生成
cd /home/user/build/OrangeFox/fox_12.1 || exit 1
export PATH=/usr/bin:/bin:/usr/local/bin:$PATH
export LC_ALL=C TARGET_PRODUCT=twrp_atom TARGET_BUILD_VARIANT=eng TARGET_BUILD_TYPE=release OUT_DIR=/home/user/ofout ANDROID_BUILD_TOP=$PWD
echo "NINJA_START $(date)"
prebuilts/build-tools/linux-x86/bin/ninja -d keepdepfile -d keeprsp -d stats \
  -j 2 -f /home/user/ofout/combined-twrp_atom.ninja \
  -o usesphonyoutputs=yes -w dupbuild=err -w missingdepfile=err \
  adbd recoveryimage
echo "NINJA_EXIT=$? $(date)"
