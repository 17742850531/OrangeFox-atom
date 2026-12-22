#!/bin/bash
cd /home/user/build/OrangeFox/fox_12.1
export PATH=/usr/bin:/bin:/usr/local/bin:/home/user/build:$PATH
export LC_ALL=C ALLOW_MISSING_DEPENDENCIES=true GOMAXPROCS=1
source build/envsetup.sh >/dev/null 2>&1 || true
source device/xiaomi/atom/vendorsetup.sh >/dev/null 2>&1 || true
export TARGET_PRODUCT=twrp_atom TARGET_BUILD_VARIANT=eng TARGET_BUILD_TYPE=release TARGET_BUILD_APPS= TARGET_PLATFORM_VERSION= OUT_DIR=/home/user/ofout ANDROID_BUILD_TOP=$PWD
# 源码树在最近一次完整 finder 扫描（files.db）后确认未改动时，跳过逐目录 stat 校验（fuse 上耗时 5+ 分钟）
export SOONG_FINDER_TRUST_CACHE=1
echo "START $(date)"
build/soong/soong_ui.bash --build-mode --all-modules --dir="$PWD" --skip-soong-tests -j2 adbd recoveryimage
echo "BUILD_EXIT=$? $(date)"
