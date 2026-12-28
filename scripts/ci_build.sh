#!/bin/bash
# GitHub Actions 上从零编译 OrangeFox atom recovery 的全流程脚本（v2.14）
# v2.14: 产物收集改用 OrangeFox hook 生成的 OrangeFox-<ver>-<device>.zip 作为 dist/recovery.zip（含 sdcard/Fox/FoxFiles/Magisk.zip 等 addon）；旧版只 cp recovery.zip 落回 fallback zip 丢了 Magisk.zip
# v2.8: 用 MIUI 13.0.8.0.SJHCNXM 官方 recovery_dtbo 覆盖 device tree 预置的旧 dtbo.img（见 step 4b）
# v2.9: patch 0013 让 ramdisk 带上 libopenaes.so（openaes 才能跑）；recovery.zip 打包时替换 installer 占位符(TARGET_DEVICE=atom 等)
# v2.10: v2.9 的 0013（TWRP_REQUIRED_MODULES）不足以把 libopenaes.so 放进 ramdisk——真正机制是 prebuilt/Android.mk 的
#        RECOVERY_LIBRARY_SOURCE_FILES (relink_libraries 用 relink.sh 拷贝)；新增 0014 把 libopenaes.so 加入该列表
# v2.13: 真正根因——仓库里的 patch 0003 只含 build/make/core/config.mk（设了 FOX_VENDOR），却漏了 core/Makefile 里的
#        OrangeFox hook 调用（Fox_Before/After_Recovery_Image），导致 CI 从未调用 vendor hook；新增 patch 0015 并在 step 4 apply
# v2.12: build 前先 clone vendor/recovery（hook 脚本本体+载荷源）；每轮把 hook 相关诊断写进仓库 ci-diag.log
# v2.11: 生成 /tmp/atom/fox_env.sh（= lunch->printconfig 的产物），让 OrangeFox vendor hook 真正拿到 FOX_*/OF_* 变量并注入 OrangeFox 运行期载荷
# 依赖仓库中已有的 patches/* 与 files/packages/modules/DnsResolver/Android.bp
# 失败时把 build.log 末尾 150 行推到仓库的 ci-last-error.log（用 GH_TOKEN），方便看不到 Actions 日志时定位
# 成功时把 dist/recovery.img、dist/recovery.zip 上传到 GitHub Release (tag: ci-latest) 方便匿名下载
set -euo pipefail
B="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${SRC:-$PWD/src}"
OUT="${OUT:-$PWD/out}"
LOG="$B/build.log"
export DEBIAN_FRONTEND=noninteractive
step(){ echo; echo "========== $* =========="; }

on_exit(){
  rc=$?
  if [ $rc -ne 0 ] && [ -n "${GH_TOKEN:-}" ]; then
    sleep 2
    { echo "ci_build.sh exit=$rc"; echo "--- last 150 lines of build.log ---"; tail -n 150 "$LOG" 2>/dev/null || true; } > "$B/ci-last-error.log"
    ( cd "$B"
      git add -f ci-last-error.log
      git -c user.email=ci@local -c user.name=ci commit -q -m "ci: record failure log (rc=$rc)" || true
      git push -q "https://x-access-token:${GH_TOKEN}@github.com/17742850531/OrangeFox-atom.git" HEAD:main || true
    )
  fi
  exit $rc
}
trap on_exit EXIT

step "0 free disk + install deps"
sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /opt/hostedtoolcache/CodeQL /usr/local/share/boost 2>/dev/null || true
sudo apt-get update -qq
sudo apt-get install -y -qq git-core gnupg flex bison build-essential zip curl zlib1g-dev \
  gcc-multilib g++-multilib libc6-dev-i386 lib32ncurses5-dev x11proto-core-dev libx11-dev \
  lib32z1-dev libgl1-mesa-dev libxml2-utils xsltproc unzip fontconfig python3 \
  python-is-python3 rsync bc cpio kmod libssl-dev
sudo apt-get install -y -qq python2 2>/dev/null || echo "python2 unavailable -> python3-patched generator scripts will be used"

step "1 repo + go1.19 -> /home/user/go1.19"
mkdir -p "$HOME/bin"
if [ ! -x "$HOME/bin/repo" ]; then curl -sSL https://storage.googleapis.com/git-repo-downloads/repo > "$HOME/bin/repo"; chmod +x "$HOME/bin/repo"; fi
export PATH="$HOME/bin:$PATH"
if [ ! -d /home/user/go1.19 ]; then
  curl -sSL https://go.dev/dl/go1.19.13.linux-amd64.tar.gz -o /tmp/go.tgz
  sudo mkdir -p /home/user && sudo tar -C /home/user -xzf /tmp/go.tgz && sudo mv /home/user/go /home/user/go1.19
fi

step "2 repo init + sync (minimal-manifest-twrp twrp-12.1)"
git config --global user.email builder@local; git config --global user.name builder
mkdir -p "$SRC"; cd "$SRC"
if [ ! -d .repo ]; then
  repo init -u https://github.com/minimal-manifest-twrp/platform_manifest_twrp_aosp.git -b twrp-12.1 --depth=1
  repo sync -c -j4
fi

step "3 OrangeFox recovery (fox_12.1 @0adbed89) + atom device tree @ee817a2"
if ! git -C bootable/recovery remote -v 2>/dev/null | grep -q OrangeFox; then
  rm -rf bootable/recovery
  git clone -b fox_12.1 https://gitlab.com/OrangeFox/bootable/Recovery.git bootable/recovery
  git -C bootable/recovery checkout 0adbed89 || true
fi
if [ ! -d device/xiaomi/atom ]; then
  git clone https://github.com/HuaZoffice/OFRP-device_xiaomi_atom device/xiaomi/atom
  git -C device/xiaomi/atom checkout ee817a2 || true
else
  git -C device/xiaomi/atom checkout ee817a2 || true
fi

# [v2.12] 在 build 之前就把 vendor/recovery 备齐：build/make 的 OrangeFox hook
#   $(BASH) vendor/recovery/OrangeFox_A12.sh FOX_VENDOR_CMD="Fox_Before_Recovery_Image" ...
# 在生成 recovery ramdisk 时执行，脚本要从 vendor/recovery/{FoxExtras,FoxFiles,prebuilt/arm64} 拷贝载荷；
# 之前只有 step 7（build 之后）才 clone。
if [ ! -d vendor/recovery ]; then
  for i in 1 2 3; do
    git clone --depth 1 https://gitlab.com/OrangeFox/vendor/recovery.git vendor/recovery && break || { echo "-- vendor/recovery clone failed (try $i), retry in 15s"; sleep 15; }
  done
fi
echo "-- vendor/recovery contents:"; ls -la vendor/recovery 2>&1 | head -30 || true
echo "-- OrangeFox_A12.sh:"; ls -la vendor/recovery/OrangeFox_A12.sh 2>&1 || true

step "4 apply patches"
apply(){ echo "-- apply: $1  $2"; git -C "$1" apply "$2" || { echo "APPLY FAILED: $1 $2"; exit 1; }; }
apply bootable/recovery        "$B/patches/0001-bootable-recovery-orangefox-release-r11.3.patch"
apply device/xiaomi/atom       "$B/patches/0002-device-xiaomi-atom-splash.patch"
apply build/make               "$B/patches/0003-build-make-disable-dexpreopt.patch"
apply build/soong              "$B/patches/0004-build-soong-local-build-tweaks.patch"
apply build/blueprint          "$B/patches/0005-build-blueprint-bootstrap-build-tweaks.patch"
apply external/icu             "$B/patches/0006-external-icu-apex-available-platform.patch"
apply build/make               "$B/patches/0007-build-make-tools-check-radio-versions-py3.patch"
if [ -f external/e2fsprogs/version.h ]; then echo "-- skip 0008: external/e2fsprogs/version.h already exists in this tree"; else apply external/e2fsprogs "$B/patches/0008-external-e2fsprogs-add-version-h.patch"; fi
apply system/security/keystore2 "$B/patches/0009-system-security-keystore2-drop-missing-stats-libs.patch"
apply system/unwinding         "$B/patches/0010-system-unwinding-libunwindstack-no-dexfile.patch"
apply bootable/recovery        "$B/patches/0013-bootable-recovery-bundle-libopenaes.patch"
apply bootable/recovery        "$B/patches/0014-bootable-recovery-relink-libopenaes.patch"
apply build/make               "$B/patches/0015-build-make-orangefox-vendor-hook.patch"
grep -n 'FOX_VENDOR' build/make/core/Makefile | head -8 || true

# ---- v2.8: 用 MIUI 13.0.8.0.SJHCNXM（atom 最新官方 Android 12 固件）的 recovery_dtbo 覆盖 device tree 预置的旧 dtbo.img ----
# 固件对比发现：device/xiaomi/atom@ee817a2 自带 prebuilt/dtbo.img（87250B, md5 34f7c82e…）与 MIUI 13.0.8.0 官方 dtbo 不一致
# （FDT 内容差异明显，疑来自 bomb/旧版），官方 recovery.img 内嵌的 recovery_dtbo = 官方 dtbo.img 去掉 MTK cert 尾部后的 83844B。
# 这里直接用官方 recovery_dtbo（xz+base64 存于 files/device/xiaomi/atom/prebuilt/dtbo.img.xz.b64）。
if [ -f "$B/files/device/xiaomi/atom/prebuilt/dtbo.img.xz.b64" ]; then
  step "4b replace prebuilt dtbo.img with MIUI 13.0.8.0.SJHCNXM recovery_dtbo"
  base64 -d "$B/files/device/xiaomi/atom/prebuilt/dtbo.img.xz.b64" | xz -d > device/xiaomi/atom/prebuilt/dtbo.img
  echo "-- new prebuilt/dtbo.img: $(stat -c %s device/xiaomi/atom/prebuilt/dtbo.img) bytes"
  md5sum device/xiaomi/atom/prebuilt/dtbo.img
  [ "$(md5sum device/xiaomi/atom/prebuilt/dtbo.img | cut -d" " -f1)" = "7349dd02d36aa52c6b1a057f764ab5c9" ] || { echo "FATAL: dtbo.img md5 mismatch"; exit 1; }
else
  echo "-- WARN: files/device/xiaomi/atom/prebuilt/dtbo.img.xz.b64 missing; keep original prebuilt dtbo.img"
fi

# ---- python3-ify py2 shebang helper scripts so the build does not depend on python2 ----
python3_fix(){ f="$1"; [ -f "$f" ] || return 0;
  if python3 -m lib2to3 -w -n "$f" >/dev/null 2>&1; then echo "-- 2to3 converted: $f"; fi
  sed -i '1s|#!/usr/bin/env python2|#!/usr/bin/env python3|; 1s|#!/usr/bin/env python$|#!/usr/bin/env python3|' "$f"
}
python3_fix build/tools/fs_config/fs_config_generator.py
sed -i 's|if Utils.in_any_range(aid, ranges):|if Utils.in_any_range(int(aid, 0), ranges):|' build/tools/fs_config/fs_config_generator.py
python3_fix system/core/init/host_builtin_map.py

step "5 DnsResolver stub + GOMEMLIMIT + .find-ignore pruning + module_paths lists"
cp packages/modules/DnsResolver/Android.bp /tmp/DnsResolver-Android.bp.orig 2>/dev/null || true
cp "$B/files/packages/modules/DnsResolver/Android.bp" packages/modules/DnsResolver/Android.bp
sed -i 's/GOMEMLIMIT=1900MiB/GOMEMLIMIT=12GiB/' build/blueprint/bootstrap/bootstrap.go || true
[ -f "$B/patches/finder-prune-files.txt" ]
while read -r p; do [ -z "$p" ] && continue; mkdir -p "$(dirname "$p")"; touch "$p"; done < "$B/patches/finder-prune-files.txt"
mkdir -p "$OUT/.module_paths"
cp "$B/patches/extra_Android.bp.list" "$B/patches/exclude_Android.bp.list" "$OUT/.module_paths/"

step "6 build (soong_ui --all-modules ... adbd recoveryimage)"
export LC_ALL=C ALLOW_MISSING_DEPENDENCIES=true
echo "--- source envsetup.sh (set +u: envsetup.sh references unset vars like TOP)"
set +u
source build/envsetup.sh
source device/xiaomi/atom/vendorsetup.sh || true
set -u
export TARGET_PRODUCT=twrp_atom TARGET_BUILD_VARIANT=eng TARGET_BUILD_TYPE=release TARGET_BUILD_APPS= TARGET_PLATFORM_VERSION=
export OUT_DIR="$OUT" ANDROID_BUILD_TOP="$PWD"
# OrangeFox 的 twres 主题由 soong 分析阶段（libguitwrp_defaults.go copyThemeResources）写到 $OUT/recovery/root/twres，
# 它读的是环境变量 OUT（正常 lunch 环境下 = $OUT_DIR/target/product/atom）。不设就会写到 /recovery/... 导致 sed twres/*.xml 失败。
export OUT="$OUT_DIR/target/product/atom"

# [v2.11] OrangeFox vendor hook 从 /tmp/<device>/fox_env.sh 读入 FOX_*/OF_* 构建变量（正常由 lunch -> printconfig 生成）。
FOX_DEVICE_NAME="$(cut -d'_' -f2 <<<"$TARGET_PRODUCT")"
mkdir -p "/tmp/$FOX_DEVICE_NAME"
export > "/tmp/$FOX_DEVICE_NAME/fox_env.sh"
echo "--- wrote /tmp/$FOX_DEVICE_NAME/fox_env.sh: $(wc -l < "/tmp/$FOX_DEVICE_NAME/fox_env.sh") lines, FOX/OF vars=$(grep -c 'FOX_\|OF_' "/tmp/$FOX_DEVICE_NAME/fox_env.sh" || true)"
grep -q 'FOX_USE_XZ_UTILS' "/tmp/$FOX_DEVICE_NAME/fox_env.sh" && echo "--- fox_env.sh OK (FOX_USE_XZ_UTILS present)" || echo "--- WARNING: fox_env.sh missing FOX_* vars (vendorsetup.sh not sourced?)"

TW="$OUT_DIR/target/product/atom/recovery/root/twres"
mkdir -p "$TW/fonts" "$TW/languages"
cp -rn bootable/recovery/gui/theme/common/fonts/. "$TW/fonts/" 2>/dev/null || true
cp -rn bootable/recovery/gui/theme/common/languages/. "$TW/languages/" 2>/dev/null || true
cp -rn bootable/recovery/gui/theme/extra-languages/fonts/. "$TW/fonts/" 2>/dev/null || true
cp -rn bootable/recovery/gui/theme/extra-languages/languages/. "$TW/languages/" 2>/dev/null || true
cp -rn bootable/recovery/gui/theme/portrait_hdpi/. "$TW/" 2>/dev/null || true
ls -la "$TW" | head -20
build/soong/soong_ui.bash --build-mode --all-modules --dir="$PWD" --skip-soong-tests -j4 adbd recoveryimage
rc=$?
echo "BUILD_EXIT=$rc"
mkdir -p "$B/dist"
cp "$OUT_DIR/target/product/atom/recovery.img" "$B/dist/recovery.img"
# [v2.14] OrangeFox hook 生成的正式 zip 叫 OrangeFox-<ver>-<device>.zip（输出名 $FOX_OUT_NAME.zip），不会写 recovery.zip；
# 旧逻辑只 cp recovery.zip → 落到 step 7 的自打包 fallback，丢掉了 hook zip 里的 sdcard/Fox/FoxFiles/Magisk.zip、OF_initd.zip 等 addon。
# 这里优先采用 hook 产出的 zip（排除 _lite.zip），并校验占位符；不可用才回退 step 7。
HOOKZIP="$(ls -t "$OUT_DIR/target/product/atom"/OrangeFox-*.zip 2>/dev/null | grep -v '_lite\.zip$' | head -1 || true)"
if [ -n "$HOOKZIP" ] && [ -f "$HOOKZIP" ]; then
  echo "--- OrangeFox hook zip: $HOOKZIP ($(stat -c%s "$HOOKZIP" 2>/dev/null || echo '?') bytes)"
  if unzip -p "$HOOKZIP" META-INF/com/google/android/update-binary 2>/dev/null | grep -q 'MAIN_DEVICE\|RELEASE_VER'; then
    echo "--- WARNING: hook zip update-binary still has placeholders (MAIN_DEVICE/RELEASE_VER); falling back to step 7 repack"
  else
    cp -f "$HOOKZIP" "$B/dist/recovery.zip"
    if unzip -l "$B/dist/recovery.zip" 2>/dev/null | grep -q 'sdcard/Fox/FoxFiles/Magisk.zip'; then
      echo "--- hook zip contains sdcard/Fox/FoxFiles/Magisk.zip OK"
    else
      echo "--- WARNING: hook zip missing sdcard/Fox/FoxFiles/Magisk.zip"
    fi
  fi
else
  echo "--- WARNING: no OrangeFox-*.zip produced by hook in $OUT_DIR/target/product/atom"
fi
if [ ! -f "$B/dist/recovery.zip" ]; then
  cp "$OUT_DIR/target/product/atom/recovery.zip" "$B/dist/" 2>/dev/null || true
fi
ls -la "$B/dist" || true

# [v2.12] 诊断：构建日志里与 OrangeFox hook/fox_env 相关的行 + recovery root 概况写到仓库 ci-diag.log（成功也会推送）。
{
  echo "run=${GITHUB_RUN_ID:-?} sha=${GITHUB_SHA:-?} rc=$rc"
  echo "--- env NOT_ORANGEFOX ---"; (env | grep -E '^NOT_ORANGEFOX=' || echo "(unset)") 2>&1
  echo "--- env FOX_/OF_ ---"; (env | grep -E '^(FOX_|OF_)' | cut -c1-160 | sort | head -60) 2>&1
  echo "--- /tmp fox_env ---"; ls -la /tmp/atom/fox_env.sh 2>&1 || true; grep -cE 'declare -x (FOX_|OF_)' /tmp/atom/fox_env.sh 2>/dev/null || true
  echo "--- vendor/recovery ---"; (git -C vendor/recovery log -1 --format='%H %ad %s' 2>&1 | head -2); ls -la vendor/recovery 2>&1 | head -30 || true
  echo "--- hook refs in build/make ---"; (grep -n 'FOX_VENDOR\|OrangeFox_A' build/make/core/config.mk build/make/core/Makefile 2>&1 | head -20) || true
  echo "--- build.log: hook/OrangeFox messages ---"; (grep -nE 'Building OrangeFox|Fox_Before|Fox_After|fox_env|FOX_VENDOR|WARNING: /tmp|Fatal ERROR|Aborting|\-\- .*(arm64|FFiles|magiskboot|credits|fox\.cfg)|OrangeFox version|Set up|Setting up environment' "$LOG" 2>/dev/null | cut -c1-220 | head -120) || true
  echo "--- build.log tail ---"; tail -n 15 "$LOG" 2>/dev/null || true
  echo "--- recovery root top-level ---"; ls "$OUT_DIR/target/product/atom/recovery/root" 2>&1 | head -80 || true
  echo "--- recovery root entry count ---"; find "$OUT_DIR/target/product/atom/recovery/root" 2>/dev/null | wc -l || true
  echo "--- recovery root twres ---"; ls "$OUT_DIR/target/product/atom/recovery/root/twres" 2>&1 | head -40 || true
} > "$B/ci-diag.log" 2>&1 || true
if [ -n "${GH_TOKEN:-}" ]; then
  ( cd "$B"
    git add -f ci-diag.log
    git -c user.email=ci@local -c user.name=ci commit -q -m "ci: diag run ${GITHUB_RUN_ID:-?} (rc=$rc)" || true
    git push -q "https://x-access-token:${GH_TOKEN}@github.com/17742850531/OrangeFox-atom.git" HEAD:main || true
  ) || true
fi

# ---- v2.7/v2.9: 若构建未产出 recovery.zip，用 vendor/recovery/installer 模板 + dist/recovery.img 打包 OrangeFox 安装 zip ----
if [ -f "$B/dist/recovery.img" ] && [ ! -f "$B/dist/recovery.zip" ]; then
  step "7 package recovery.zip (OrangeFox installer)"
  V="$SRC/vendor/recovery"
  if [ ! -f "$V/installer/META-INF/com/google/android/update-binary" ]; then
    git clone --depth 1 https://gitlab.com/OrangeFox/vendor/recovery.git "$V" || true
  fi
  ZDIR="$B/.zipstage"
  rm -rf "$ZDIR"
  mkdir -p "$ZDIR/META-INF/com/google/android"
  cp "$B/dist/recovery.img" "$ZDIR/recovery.img"
  if [ -f "$V/installer/META-INF/com/google/android/update-binary" ]; then
    cp "$V/installer/META-INF/com/google/android/update-binary" "$ZDIR/META-INF/com/google/android/update-binary"
    cp "$V/installer/META-INF/com/google/android/updater-script" "$ZDIR/META-INF/com/google/android/updater-script"
    if [ -d "$V/installer/sdcard" ]; then cp -a "$V/installer/sdcard" "$ZDIR/sdcard"; fi
    if [ -f "$V/Files/INSTALL.txt" ]; then cp "$V/Files/INSTALL.txt" "$ZDIR/INSTALL.txt"; fi
    UB="$ZDIR/META-INF/com/google/android/update-binary"
    sed -i -e "s|^TARGET_DEVICE=.*|TARGET_DEVICE=\"atom\"|" "$UB"
    sed -i -e "s|^TARGET_DEVICE_ALT=.*|TARGET_DEVICE_ALT=\"atom\"|" "$UB"
    sed -i -e "s/RELEASE_VER/R11.3/" "$UB"
    sed -i -e "s/TODAY/$(date -u '+%d %B %Y')/" "$UB"
    sed -i -e "s|^FOX_PATCH_VBMETA_FLAG=.*|FOX_PATCH_VBMETA_FLAG=\"1\"|" "$UB"
    grep -q '^TARGET_DEVICE="atom"' "$UB" || { echo "FATAL: update-binary TARGET_DEVICE patch failed"; exit 1; }
    if grep -q 'MAIN_DEVICE\|RELEASE_VER' "$UB"; then echo "FATAL: update-binary placeholders left"; exit 1; fi
    ( cd "$ZDIR" && zip --exclude=*.git* -r9 "$B/dist/recovery.zip" . >/dev/null )
    echo "-- recovery.zip: $(ls -l "$B/dist/recovery.zip" 2>/dev/null || echo missing)"
  else
    echo "-- vendor/recovery installer template not found in tree; skip recovery.zip"
  fi
  rm -rf "$ZDIR"
fi

# 把产物发到 GitHub Release（公开可匿名下载），避免 Actions artifact 需要登录才能下（v2.7: 逐文件上传，缺哪个不拖累另一个）
if [ -f "$B/dist/recovery.img" ] && command -v gh >/dev/null 2>&1 && [ -n "${GH_TOKEN:-}" ]; then
  ( cd "$B"
    R=17742850531/OrangeFox-atom
    gh release view ci-latest -R "$R" >/dev/null 2>&1 || gh release create ci-latest -R "$R" --title "CI latest build (atom)" --notes "Automated OrangeFox atom recovery build $(date -u +%FT%TZ) run ${GITHUB_RUN_ID:-?} commit ${GITHUB_SHA:-?}" >/dev/null 2>&1 || true
    for f in dist/recovery.img dist/recovery.zip; do
      if [ -f "$f" ]; then gh release upload ci-latest "$f" -R "$R" --clobber || echo "-- upload $f failed"; else echo "-- skip $f (missing)"; fi
    done
    gh release view ci-latest -R "$R" --json url,assets 2>/dev/null || true
  )
fi
exit $rc
