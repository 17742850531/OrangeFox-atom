#!/bin/bash
# 整理 OrangeFox-atom 的源码修改 / patch / 脚本 / 说明 到 GitHub 上传暂存目录
# 目标仓库: https://github.com/17742850531/OrangeFox-atom
# 用法: bash /home/user/build/make_snapshot.sh "本次快照说明"
set -u

SRC=/home/user/build/OrangeFox/fox_12.1
DST=/home/user/build/github-upload/OrangeFox-atom
NOTE="${1:-snapshot}"
STAMP=$(date +%Y%m%d-%H%M%S)

mkdir -p "$DST/patches" "$DST/files" "$DST/scripts" "$DST/docs" "$DST/snapshots" "$DST/source"

# 1) 每个被改动的 git 仓库生成一份完整 patch（已跟踪改动 + 未跟踪新文件）
gen_patch() {  # $1=输出名 $2=相对仓库路径 $3..=只限这些文件(可选)
  local name="$1" repo="$2"; shift 2
  local out="$DST/patches/$name.patch"
  local files=("$@")
  (
    cd "$SRC/$repo" || exit 1
    if [ ${#files[@]} -gt 0 ]; then
      git diff -- "${files[@]}"
      for f in "${files[@]}"; do
        if [ -f "$f" ] && ! git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
          git diff --no-index -- /dev/null "$f" 2>/dev/null | sed 's#^--- /dev/null#--- /dev/null#; s#^+++ b/$f#+++ b/'
'"$f"'
'#'
        fi
      done
    else
      git diff
      git ls-files -o --exclude-standard | while read -r f; do
        [ -f "$f" ] || continue
        git diff --no-index -- /dev/null "$f" 2>/dev/null
      done
    fi
  ) > "$out"
  echo "patch: $out ($(wc -c < "$out") bytes)"
}

gen_patch 0001-bootable-recovery-orangefox-release-r11.3 bootable/recovery
( cd "$SRC/device/xiaomi/atom" && git diff ) > "$DST/patches/0002-device-xiaomi-atom-splash.patch"
gen_patch 0003-build-make-disable-dexpreopt build/make core/config.mk
(cd "$SRC/build/soong" && git diff scripts/microfactory.bash finder/finder.go finder/fs/fs.go) > "$DST/patches/0004-build-soong-local-build-tweaks.patch"
(cd "$SRC/build/blueprint" && git diff bootstrap/bootstrap.go bootstrap/config.go) > "$DST/patches/0005-build-blueprint-bootstrap-build-tweaks.patch"

# 2) 修改后的完整文件副本
copy_file() { local rel="$1"; local d="$DST/files/$(dirname "$rel")"; mkdir -p "$d"; cp -f "$SRC/$rel" "$DST/files/$rel"; }
copy_file bootable/recovery/orangefox.mk
copy_file bootable/recovery/orangefox_soong.mk
copy_file device/xiaomi/atom/recovery/root/twres/splash.xml
copy_file build/make/core/config.mk
copy_file build/soong/scripts/microfactory.bash
copy_file build/soong/finder/finder.go
copy_file build/soong/finder/fs/fs.go
copy_file build/blueprint/bootstrap/bootstrap.go
copy_file build/blueprint/bootstrap/config.go

# 2b) 设备树完整源码副本（不含 .git）
if [ -d "$SRC/device/xiaomi/atom" ]; then
  mkdir -p "$DST/source/device/xiaomi"
  rm -rf "$DST/source/device/xiaomi/atom"
  cp -a "$SRC/device/xiaomi/atom" "$DST/source/device/xiaomi/atom"
  rm -rf "$DST/source/device/xiaomi/atom/.git"
fi

# 3) 构建 / 测试脚本副本
for s in /home/user/build/run_build.sh /home/user/build/make_snapshot.sh /home/user/test/unpack_recovery.py /home/user/test/lint_ramdisk.py; do
  [ -f "$s" ] && cp -f "$s" "$DST/scripts/"
done

# 4) .find-ignore 裁剪文件清单
if [ -f /home/user/build/find-ignore-list.txt ]; then cp -f /home/user/build/find-ignore-list.txt "$DST/patches/finder-prune-files.txt"; fi

# 5) 快照清单
SNAP="$DST/snapshots/snapshot-$STAMP.md"
{
  echo "# OrangeFox-atom 上传暂存快照 $STAMP"
  echo "- 说明: $NOTE"
  echo "- 目标仓库: https://github.com/17742850531/OrangeFox-atom"
  echo '## 文件清单'
  echo '```'
  ( cd "$DST" && find . -type f ! -path './snapshots/*' -printf '%p\n' | sort | while read -r f; do printf '%s  %10d  %s\n' "$(sha256sum "$f" | cut -c1-16)" "$(stat -c %s "$f")" "${f#./}"; done )
  echo '```'
} > "$SNAP"
echo "snapshot: $SNAP"
