# Round 4 深度测试与修复（2026-12-27 12:40 定时唤醒）— 发现并修复 OrangeFox vendor hook 环境缺失（v2.11）

## 0. 结论（TL;DR）
- 基线：run #12（51954734392，v2.10，SUCCESS 57m16s）。本轮重新下载 release `ci-latest` 的 recovery.img / recovery.zip，sha256 与 release 一致：
  - recovery.img 134,217,728 B  sha256 `c36adbcfe85fb9297b5b4772e30fad80665df74b8e0268fdbb84280fb920c35c`
  - recovery.zip 52,486,329 B  sha256 `6eaa0b09493608d523bc5077e58217d92069db62d4cfb81c8bca9f89c8b4dca0`
- 本轮静态/仿真深度测试未发现新的"功能性回归"，但通过**与维护者参考版 R11.3 ramdisk（5341 条目）全量文件清单对比**发现一个**重大缺失**：
  **OrangeFox vendor hook（`vendor/recovery/OrangeFox_A12.sh` → 统一脚本 `OrangeFox_vendor.sh`）在 CI 里从未拿到 FOX_*/OF_* 构建变量**，
  导致 ramdisk 缺少 OrangeFox 运行期载荷（我们 3902 条目 vs 参考 5341 条目）。
- 根因：hook 从 `/tmp/atom/fox_env.sh` 读构建变量，该文件由 `build/make/envsetup.sh` 的 `printconfig()`（即 `lunch` → `printconfig`）用 `export > /tmp/$DEVICE/fox_env.sh` 生成；CI 脚本不走 `lunch`，只 `source envsetup.sh` + `vendorsetup.sh`，因此文件不存在 → hook 打印 WARNING 后按空变量运行。
- 修复：ci_build.sh v2.11（commit 1e7f67a5b48f19c386dbc455c5a3454dbcd52309）在 step 6 exports 之后补 `mkdir -p /tmp/$DEVICE && export > /tmp/$DEVICE/fox_env.sh`（$DEVICE 由 TARGET_PRODUCT=twrp_atom 切出 = atom），并打印是否含 FOX_USE_XZ_UTILS 做自检。已推 GitHub 触发新 CI（下一轮唤醒时验证并复测）。

## 1. 缺失清单（参考 R11.3 有、run #12 无）
- `/FFiles/*`：fox_fix_date、fox.mkshrc、OF_avb10 / OF_avb20 / OF_backup_settings / OF_bind_internal / OF_DelFiles / OF_Del_Survival / OF_DelThemes / OF_Dynamic / OF_reset / OF_verity_crypt / ps / Tools / system_sar_mount 等附加组件 zip/脚本
- `/sbin/{aapt,ash,bash,decrypt,dir,emulated_storage.sh,fix_date,fox_list_apps,foxstart.sh,gnutar,lz4,magiskboot,mmgui,nano,printlog,resetprop,setdate,zip,zstd}`
- `/system/bin/{ash→/sbin/bash, fox→/system/bin/twrp, lzma, xz→lzma}`
- `system/etc/{bash.bashrc, fox.cfg}`、`twres/{changelog.txt, credits.txt}`
- 字体 `Amatic.ttf`、`MILanPro-Medium.ttf`；lib64 `android.hardware.vibrator-V1-cpp/V1-ndk/V2-cpp/V2-ndk`、`libcppbor.so`、`libservices.so`
- OrangeFox 附加属性 `ro.build.fox_id`、`ro.build.fox_codebase`、`ro.bootimage.build.date.utc(_fox)`
- GUI terminalcommand 动作（25 条）引用的 `xz/lzma/bzip2/lzop/uncompress` 在 ramdisk 里缺（`xz` 缺失同上）
- 注：参考版里的 `dev/null|urandom|zero`、`proc/self`、`tmp/q.log` 等是运行时伪文件，非构建产物差异。

## 2. 根因定位（证据）
- `build/make/core/config.mk` ~L612-618：非 NOT_ORANGEFOX 时 `FOX_VENDOR := vendor/recovery/OrangeFox_A12.sh`、`BASH := bash`。
- `build/make/core/Makefile` L2282（recovery.img 构建 recipe 中，rsync 基线 ramdisk 之后）：
  `$(BASH) $(FOX_VENDOR) FOX_VENDOR_CMD="Fox_Before_Recovery_Image" FOX_MANIFEST_VER="12.1" TARGET_RECOVERY_ROOT_OUT=...`
- gitlab `OrangeFox/vendor/recovery` main 分支已统一：`OrangeFox_A12.sh` → 符号链接 → `OrangeFox_vendor.sh`（2026-10 统一脚本，1937 行）；
  脚本第 40-47 行：`FOXENV=/tmp/$FOX_DEVICE/fox_env.sh; if [ -f "$FOXENV" ]; then source ...; else echo "** WARNING: $FOXENV is not found. Your build vars will probably not be implemented. **"`。
- `build/make/envsetup.sh` L355-365：`printconfig()` 中 `if [ "$NOT_ORANGEFOX" != "1" ]; then local DEVICE=$(cut -d'_' -f2 <<<$TARGET_PRODUCT); mkdir -p /tmp/$DEVICE; export > /tmp/$DEVICE/fox_env.sh; fi` —— 只有 `lunch` 会调用 printconfig。
- CI 从不 lunch → 无 fox_env.sh → FOX_USE_BASH_SHELL/FOX_USE_TAR_BINARY/FOX_USE_LZ4_BINARY/FOX_USE_ZSTD_BINARY/FOX_ASH_IS_BASH/FOX_USE_XZ_UTILS/FOX_USE_GREP_BINARY/OF_ENABLE_LPTOOLS/FOX_ENABLE_APP_MANAGER/OF_* 全空 → hook 几乎不产出。
- device tree `vendorsetup.sh` 里这些变量本身是齐的（FOX_USE_TAR_BINARY=1、FOX_USE_LZ4_BINARY=1、FOX_USE_ZSTD_BINARY=1、FOX_USE_BASH_SHELL=1、FOX_ASH_IS_BASH=1、FOX_USE_XZ_UTILS=1、FOX_USE_GREP_BINARY=1、OF_ENABLE_LPTOOLS=1、FOX_ENABLE_APP_MANAGER=1、FOX_REPLACE_TOOLBOX_GETPROP=1、OF_MAINTAINER=Kamchoyun、OF_FORCE_MAGISKBOOT_BOOT_PATCH_MIUI=1、OF_DONT_PATCH_ENCRYPTED_DEVICE=1、OF_OTA_RES_DECRYPT=1、OF_NO_RELOAD_AFTER_DECRYPTION=1、OF_NO_TREBLE_COMPATIBILITY_CHECK=1、FOX_DELETE_AROMAFM=1、OF_SCREEN_H=2400、OF_STATUS_H=59、OF_HIDE_NOTCH=1 等），只是没被 hook 读到。

## 3. 本轮已通过（无新缺陷）的静态检查摘要
- fstab：官方 MIUI13 fstab 56 条 vs 我们 50 条 + twrp.flags 36 条；by-name 设备 50/50 全覆盖；官方独有 3 条 voldmanaged 由 /sdcard1 /usb_otg 替代；我方独有 mi_ext/system_ext(logical)。
- cpio 元数据：3902 条目 uid/gid 全 0；init 0750→/system/bin/init，recovery 0755，libs 0644。
- SELinux：file_contexts 59549 B / 957 行存在；system/etc/selinux plat_*/vnd* 在。
- prop.default 265 行；差异仅构建日期/flavor 名 + 缺失的 ro.build.fox_* 属性（见 §1）。
- symlink：system/bin 185 个 symlink，174 个 toybox applet；lint 报 16 个 dangling 均为标准 Android rootdir 链接（运行时存在）。
- init rc：16 文件 14 service、import 0 缺失；ueventd.mt6873.rc 在；init.recovery.teei_daemon.rc 被 init.recovery.mt6873.rc import。
- twres：ui.xml 1080x1920、portrait_hdpi、fonts 19、languages 17、images Default12/Light4/SVG11/Splash4；2 个 malformed XML（resources/styles.xml、themes/sed/splash.xml 模板）参考版相同。
- 加密：keystore2、libkeymaster4/41、keymint AIDL/HAL、libkeymint、libgatekeeper(+aidl)、libfscrypttwrp、libfs_mgr、hidl、vendor/lib64/libteei_daemon_vfs.so 全在。
- BoardConfig：TW_INPUT_BLACKLIST="hbtp_vm"、TW_THEME=portrait_hdpi、TW_MAX_BRIGHTNESS 2047/DEFAULT 200、TW_NO_SCREEN_BLANK、TW_INCLUDE_CRYPTO、TW_INCLUDE_NTFS_3G、TW_USE_TOOLBOX、TW_EXCLUDE_DEFAULT_USB_INIT、TW_INCLUDE_FASTBOOTD；OF_SCREEN_H=2400、OF_HIDE_NOTCH=1。
- run #12 其它已验证（沿用上轮）：recovery_dtbo md5 7349dd02d36aa52c6b1a057f764ab5c9、ramdisk 3902 条目、system/lib64/libopenaes.so 存在且 qemu 下 openaes enc/dec roundtrip OK、lint 缺库 ELF 20（全为 TrustZone vendor/thh/ta）、zip update-binary TARGET_DEVICE=atom / RELEASE_VER=R11.3 / FOX_PATCH_VBMETA_FLAG="1"、占位符残留 0、sh -n 通过、252 ELF NEEDED 全解析。

## 4. 修复（v2.11）
ci_build.sh step 6 在 `export OUT="$OUT_DIR/target/product/atom"` 之后新增：
```bash
FOX_DEVICE_NAME="$(cut -d'_' -f2 <<<"$TARGET_PRODUCT")"
mkdir -p "/tmp/$FOX_DEVICE_NAME"
export > "/tmp/$FOX_DEVICE_NAME/fox_env.sh"
echo "--- wrote /tmp/$FOX_DEVICE_NAME/fox_env.sh: $(wc -l < "/tmp/$FOX_DEVICE_NAME/fox_env.sh") lines, FOX/OF vars=$(grep -c 'FOX_\|OF_' "/tmp/$FOX_DEVICE_NAME/fox_env.sh" || true)"
grep -q 'FOX_USE_XZ_UTILS' "/tmp/$FOX_DEVICE_NAME/fox_env.sh" && echo "--- fox_env.sh OK (FOX_USE_XZ_UTILS present)" || echo "--- WARNING: fox_env.sh missing FOX_* vars (vendorsetup.sh not sourced?)"
```
预期效果：hook 拿到 FOX_*/OF_* 变量后按 device tree vendorsetup.sh 的配置注入：/FFiles 附加组件、/sbin 工具集（aapt/gnutar/lz4/zstd/mmgui/nano/zip/magiskboot/decrypt…）、/system/bin/{ash,lzma,xz,ash,fox}、system/etc/fox.cfg、bash.bashrc、twres/credits.txt&changelog.txt、Amatic/MILanPro 字体、vibrator HAL 库、fox 属性等，ramdisk 条目数应向 5300+ 靠拢。
风险与验证：hook 会显著改写 ramdisk（替换部分工具为 vendor prebuilt），需在下一轮 CI 完成后比对清单 / 复跑 lint、qemu openaes、zip 校验与全套 virtual_test；若构建失败先看 ci-last-error.log。

## 5. 未变 / 需真机验证
- 真实引导、触摸、显示、TEE+FBE 解密、实际分区读写、USB/MTP/FTP 连接、真机刷入 —— VM 只能静态/qemu 验证。
- 仍遗留：`/system/bin/orsin`、`/system/bin/orsout`（twrp 二进制里有字符串但 ramdisk 无，未确认是否实际调用）；recovery.zip 未签名且不含 FoxFiles；prebuilt/kernel 仍为 bomb 预编译（config 差异已判定不影响功能）。

## 6. 交付状态
- 当前最终交付仍是 run #12 产物（img sha256 c36adbcfe85… / zip 6eaa0b09…），已位于项目目录 `OrangeFox-atom-MIUI13.0.8.0-recovery.img` / `.zip`。
- 新提交：scripts/ci_build.sh v2.11（commit 1e7f67a5b48f19c386dbc455c5a3454dbcd52309）已推 main → 触发 `build-recovery-v2.yml` 新 run；待其 SUCCESS 后下载、校验、复测并替换最终交付。
