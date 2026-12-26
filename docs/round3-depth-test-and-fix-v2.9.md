# Round 3 深度功能级测试与修复（ci_build.sh v2.9）

基线：run #10（51942156702，ci_build.sh v2.8，commit 26e3ad5）产物 recovery.img / recovery.zip
测试环境：MIUI 13.0.8.0.SJHCNXM 官方固件（boot/dtbo/recovery 解包对比）+ qemu-aarch64 仿真 + 静态检查

## 一、确认并修复的 bug（2 个）

### Bug A（严重，功能缺陷）：ramdisk 缺 libopenaes.so，openaes 无法运行（加密备份不可用）
- 现象：qemu-aarch64 下运行 ramdisk 内 `system/bin/openaes` 报 `CANNOT LINK EXECUTABLE ... library "libopenaes.so" not found`；ramdisk `system/lib64/` 中无 libopenaes.so。
- 影响：twrpTar 加密备份路径会 `execlp("openaes","openaes","enc","--key",...)`，缺库导致加密备份功能失效。
- 根因：`bootable/recovery/Android.mk` 第 595 行 `TWRP_REQUIRED_MODULES += openaes openaes_license` 漏列 `libopenaes`（openaes/Android.mk 里 libopenaes 是 BUILD_SHARED_LIBRARY，且该 mk 无条件被 include；同机制下 libsysutils.so/libnl.so 都在 system/lib64）。旧 R11.3 参考镜像同样缺 libopenaes（继承缺陷）。
- 修复：新增 `patches/0013-bootable-recovery-bundle-libopenaes.patch`（`openaes openaes_license libopenaes`），ci_build.sh v2.9 在 0010 之后 apply。
- 验证：pristine Android.mk `git apply --check` 通过；修复效果待 run #11 产物复测（预期 ramdisk/system/lib64/libopenaes.so 存在，qemu 下 openaes 不再报缺库）。

### Bug B（严重，可用性缺陷）：recovery.zip 的 installer 占位符未替换，刷 zip 会直接 abort
- 现象：run #10 recovery.zip 内 `META-INF/com/google/android/update-binary` 仍是原始模板：第 23 行 `TARGET_DEVICE="MAIN_DEVICE"`、24 行 `TARGET_DEVICE_ALT=""`、第 8 行 `Date: TODAY`、295/302 行 `OrangeFox (RELEASE_VER)`、`FOX_PATCH_VBMETA_FLAG=0`。在 atom 上 `grep -w "$TARGET_DEVICE"` 不匹配 → `abort "E3004: This package is for MAIN_DEVICE. This device (atom) is not supported."`。
- 对照：官方旧 atom zip 为 `TARGET_DEVICE="atom"`、`TARGET_DEVICE_ALT="atom"`、`(R11.3_250701)`、`Date: 01 July 2025`、`FOX_PATCH_VBMETA_FLAG="1"`。
- 根因：run #10 的 zip 由 workflow 的 v2.7 打包步骤生成（ci_build.sh 之后才 clone vendor/recovery，且只拷模板未替换占位符）；模板替换逻辑只在 vendor/recovery/OrangeFox_A14.sh。
- 修复（ci_build.sh v2.9 step 7）：缺 vendor/recovery 时先 `git clone --depth 1 https://gitlab.com/OrangeFox/vendor/recovery.git`，打包前对 update-binary 做与 OrangeFox_A14.sh 一致的替换（TARGET_DEVICE/TARGET_DEVICE_ALT=atom、RELEASE_VER→R11.3、TODAY→UTC 日期、FOX_PATCH_VBMETA_FLAG="1"），并加断言防回归；dist/recovery.zip 存在时 workflow 打包步骤自动跳过。`updater-script`=`#MAGISK\n` 正确不用改。
- 验证：本地对模板副本跑同一组 sed：`sh -n` 通过，字段替换正确，`atom` 可被 `grep -w atom` 匹配（旧模板会 abort）。CI 产物待 run #11 验证。

## 二、复查后判定非缺陷/不需改的项
- kernel config 差异（bomb vs atom，8 组）：LCM（s6e8fc01_fhdp_vdo）、F2FS/EXT4/DM_CRYPT/FS_ENCRYPTION 一致 → bomb 预编译内核影响可忽略，不替换。
- init rc：17 service/7 import 正常；`init.recovery.hlthchrg.rc` 引用 `/charger` 的该 rc 未被 init.rc import（死文件）→ 非 bug。
- twres：2 个 malformed XML 为模板；ui.xml 未命中 include 有 dummy.xml 兜底 → 非 bug。
- twrp.flags 36 行（30 设备节点）与官方 MIUI13 by-name 一致；system_ext/mi_ext 属 logical 正常。
- sbin 仅 sh 软链，工具在 system/bin；旧参考的 decrypt/aapt/lz4/zstd/gnutar/fix_date/orscmd 非必需。

## 三、遗留/待确认（不阻塞）
- twrp 二进制含 `/system/bin/orsin`、`/system/bin/orsout` 字符串但 ramdisk 无此文件（未确认是否实际调用）。
- zip 无 FoxFiles（Magisk.zip/OF_initd.zip/uninstall.zip，可选）且未签名。
- bomb 预编译内核仍为 prebuilt/kernel（遗留项）。

## 四、CI 触发
- commit `ecd9022f4893e60744bb3af52ee7e9e6f4128eed`：新增 patches/0013-bootable-recovery-bundle-libopenaes.patch
- commit `cde6bf800d54db7fb7e2e297ed68cb45eea62956`：scripts/ci_build.sh v2.9（11957B，blob b10c855f…）
- 触发 build-recovery-v2.yml **run #11（51948794061）** Queued（12:37:45Z）；patch 提交附带触发旧 workflow run #6（51948737129，无关）。
- run #11 成功后需做（下一次唤醒）：下载新 release recovery.img/recovery.zip → 校验 recovery_dtbo md5 `7349dd02d36aa52c6b1a057f764ab5c9` 与 sha256 → virtual_test → qemu 验 `system/lib64/libopenaes.so` 存在且 openaes 可执行 → 检查新 zip update-binary（TARGET_DEVICE="atom"）→ 更新最终交付与报告。
