# Round 3 复测记录：run #11（v2.9）与 run #12（v2.10）

## run #11（51948794061，ci_build.sh v2.9，commit cde6bf8）— SUCCESS 47m00s
产物（release ci-latest，2026-12-26T13:22Z）：
- recovery.img 134,217,728 B sha256 f5bf7d6b307570267f9d9e582362a87b45a0315bcdac5661b7ed4888e236b333
- recovery.zip 52,476,170 B sha256 e9b150ddce8b1f1e746b64fe9da3d17adf385a8860ba329d9d8b75c4be0fa061（zip 内 recovery.img sha256 同上）

复测结果：
- recovery_dtbo md5 7349dd02d36aa52c6b1a057f764ab5c9 ✓（virtual_test 与官方 MIUI13 recovery_dtbo 一致）
- ramdisk 3901 条目；lint 与 run10 相同（21 缺库 ELF 中含 system/bin/openaes -> libopenaes.so；16 dangling symlink；2 malformed XML）；ramdisk-files.sha256sum 3558 条 0 mismatch；qemu 冒烟 sh/toybox/e2fsck 1.45.4/fsck.f2fs 1.14.0/twrp R11.3 通过
- **Bug B 已修复**：zip 的 update-binary 已是 TARGET_DEVICE="atom"、TARGET_DEVICE_ALT="atom"、OrangeFox (R11.3)、Date: 26 December 2026、FOX_PATCH_VBMETA_FLAG="1"，`MAIN_DEVICE|RELEASE_VER` 残留 0 处（ci_build.sh v2.9 step 7 生效，zip 52,476,170B 比 run10 大 58B）
- **Bug A 未修复**：ramdisk system/lib64 仍无 libopenaes.so；qemu 运行 openaes 仍报 `library "libopenaes.so" not found`。根因更正：TWRP_REQUIRED_MODULES（patch 0013）只让模块被构建，**不会**装进 recovery root；真正机制是 bootable/recovery/prebuilt/Android.mk 的 `RECOVERY_LIBRARY_SOURCE_FILES`（relink_libraries 用 relink.sh 拷进 recovery/root/system/lib64，如 libsysutils.so / libnl.so 就是显式列在那里的）。
- 备注：旧 workflow build-recovery.yml 的 run #6 同批触发（无关）；ci-last-error.log 是 2026-12-25 旧文件，run #11 未更新它（未失败）。

## 修复（v2.10）与 run #12
- 新增 patch `0014-bootable-recovery-relink-libopenaes.patch`：prebuilt/Android.mk 加 `ifneq ($(TW_EXCLUDE_ENCRYPTED_BACKUPS), true)` / `RECOVERY_LIBRARY_SOURCE_FILES += $(TARGET_OUT_SHARED_LIBRARIES)/libopenaes.so` / `endif`（git apply --check 通过，commit 47c4696）。
- ci_build.sh v2.10 追加 apply 0014（commit b223bb2，12312B，GitHub blob 7ee2a2dc…）。
- 触发 build-recovery-v2.yml **run #12（51954734392）Queued**（13:31:06Z）。旧 workflow run #7（51954684083）同批附带，无关。
- run #12 成功后的复测清单：下载新 release img/zip → sha256 → virtual_test → 确认 ramdisk/system/lib64/libopenaes.so 存在、qemu 下 openaes 可执行（无缺库报错，lint 缺库 ELF 从 21 降到 20）→ 若通过则以此版为最终交付。
