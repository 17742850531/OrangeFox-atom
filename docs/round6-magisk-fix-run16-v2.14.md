# Round 6 深度测试报告：Magisk.zip 打包修复 + run #16（v2.14）复测

- 时间：2026-12-29 00:40 定时唤醒（UTC 2026-12-28 17:40 完成）
- CI run：#16（52341224659，workflow build-recovery-v2.yml，SUCCESS，42m25s，2026-12-28T17:34Z 刷新 release）
- 触发 commit：1cc91fbdfcc684416e0fcbdd28acaf1caffc4e48（scripts/ci_build.sh v2.14，blob 02c7a475…）
- 产物（Release ci-latest）：
  - recovery.img 134,217,728 B sha256 165ff700cb20d3357afac626bb910c46c13878c8d753a3e4400a0a316c4f8f91
  - recovery.zip 75,101,339 B sha256 241a10188f2329f6869c79ac93fe51e07530fd4ae0db08893ce37d74a8acd029（md5 95ef90448e55e62a658bcec50affd799）

## 1. 本轮发现的缺陷与修复：recovery.zip 里没有 Magisk.zip

- 现象：run #15 的 recovery.zip（55,126,341 B）里 sdcard/Fox/FoxFiles/ 为空目录，缺 Magisk.zip、uninstall.zip，zip 也未签名。
- 根因：OrangeFox vendor hook 生成的正式 zip 名为 $OUT/OrangeFox-<ver>-<device>.zip，不会写 recovery.zip；ci_build.sh 旧逻辑只 cp recovery.zip（不存在→失败）→ 落入 step 7 fallback 用 installer 模板自打包，丢掉了 hook zip 中的 addon。
- 修复（ci_build.sh v2.14，commit 1cc91fb）：构建后优先取 $OUT/OrangeFox-*.zip（排除 _lite.zip）作为 dist/recovery.zip，校验 update-binary 无占位符（MAIN_DEVICE/RELEASE_VER）并检查含 sdcard/Fox/FoxFiles/Magisk.zip；不可用才回退 step 7。
- 验证（run #16 产物）：
  - recovery.zip 体积 55.1MB → 75.1MB；由 SignApk 签名（META-INF/CERT.RSA/SF/MANIFEST.MF，O=Android CN=Android）。
  - 含 sdcard/Fox/FoxFiles/Magisk.zip 10,010,027 B，md5 ea9d711c51cd965eb344c7c889f6cab1，sha256 e10a77e22d83073fb473c45f2110ef0917478f926ccdf940df2d06ecfff15ebd（与 vendor/recovery main 的 Files/Magisk.zip 逐字节一致，unzip -t No errors）。
  - sdcard/Fox/FoxFiles/uninstall.zip 同为 10,010,027 B、md5 ea9d711c…。
  - 另新增 META-INF/debug/{default.prop,fox_build_vars.txt}；zip 内 recovery.img 与独立 img sha256 一致。
  - update-binary：TARGET_DEVICE="atom"、TARGET_DEVICE_ALT="atom"、OrangeFox (R12.0_261228)、FOX_PATCH_VBMETA_FLAG="1"、RECOVERY_PARTITION=/dev/block/by-name/recovery、BOOT_PARTITION=/dev/block/by-name/boot，无 MAIN_DEVICE/RELEASE_VER/TODAY 残留，sh -n 通过。

## 2. Magisk.zip 本体核查（vendor/recovery main 内置实际为 Magisk v31.1）

- assets/util_functions.sh：MAGISK_VER='31.1'，MAGISK_VER_CODE=31100；94 项，含 lib/arm64-v8a/{libmagisk.so,libmagiskboot.so,libmagiskinit.so,libmagiskpolicy.so,libbusybox.so,libinit-ld.so,libbootctl.so}、lib/armeabi-v7a/、assets/{boot_patch.sh,util_functions.sh,uninstaller.sh}、META-INF/com/google/android/{update-binary,updater-script}。
- 签名：META-INF/CERT.RSA subject/issuer = C=TW, L=Taipei, CN=John Wu（官方 Magisk 签名）。
- 脚本：update-binary、updater-script、util_functions.sh 全部 sh -n 通过。
- OrangeFox 侧配置：run16 ramdisk twres/ui.xml 的 magisk_ver=31.1（hook 自动探测写入）；fox_magisk_path=/sdcard/Fox/FoxFiles（未定义 FOX_MOVE_MAGISK_INSTALLER_TO_RAMDISK，走默认 zip 路径）；install.xml/advanced.xml 的 Install Magisk 入口依赖 fileexists %fox_magisk_path%/Magisk.zip，现文件存在→入口会出现。
- installer：update-binary Install_OrangeFox_Extras_To_sdcard() 会把 zip 内 sdcard/ 解压到 /sdcard，刷入 recovery.zip 后 /sdcard/Fox/FoxFiles/Magisk.zip 就位。

## 3. magiskboot / Magisk 刷写逻辑虚拟验证（qemu-user）

- 用 Magisk 31.1 自带的 lib/arm64-v8a/libmagiskboot.so 对 run16 recovery.img：unpack 成功（HEADER_VER 2，KERNEL_SZ 17276384，RAMDISK_SZ 38073093，RECOV_DTBO_SZ 83844，DTB_SZ 166639，gzip，VBMETA 存在）；cpio ramdisk.cpio test 返回 0（原生 stock 状态）；repack 成功，再 unpack 校验 kernel/dtb/recovery_dtbo md5 一致（9242ef34…/9ca785f9…/7349dd02…）。
- 参考动态版 magiskboot 同样 unpack/repack 通过；模拟 boot_patch.sh 的 cpio 批量操作（add init magiskinit、mkdir overlay.d、add overlay.d/sbin/*.xz、patch、backup、add .backup/.magisk config）全部成功，之后 cpio test 返回 1（已打 Magisk）。
- 官方 MIUI 13.0.8.0 boot.img ramdisk（1,262,243 B gzip→cpio）cpio test=0（原生）→ 默认 RECOVERYMODE=false 时 Magisk 会 patch /dev/block/by-name/boot，无需 recovery 模式。

## 4. 其他逐项回归（run #16 vs run #15）

- 解包：ramdisk 条目 3965 与 run15 一致，find 列表完全相同，仅 prop.default/default.prop/recovery/fox.cfg/ramdisk-files.sha256sum 变动；fox.cfg FOX_BUILD_DATE=Mon Dec 28 17:33:26 2026、ro.build.fox_id=d37cd157-8ae3-4005-b241-58fba818ca3e。
- kernel == prebuilt/kernel（0c4346f1…）、dtb == prebuilt/dtb.img（9ca785f9…）、recovery_dtbo == 官方 dtbo（7349dd02…）✓；ramdisk sha256sum 3605 项 0 mismatch。
- lint：missing libs 20 ELF（TrustZone thh/ta 预期）、dangling symlinks 16、malformed XML 2（存量）；recovery.fstab 50 条、twrp.flags 36 条。
- qemu-user smoke：sh/toybox/e2fsck/fsck.f2fs/twrp(OrangeFox R11.3) 正常；recovery --version 在 qemu 下 SIGSEGV（历史一致）。
- 静态复核：file_contexts 957 行；prop.default 关键属性齐全；fox.cfg 分区路径正确；init*.rc 8 个；/sbin 与 /system/bin 关键工具存在；19 个 hook 脚本 sh -n 通过。

## 5. 真机使用 Magisk.zip 刷入步骤（云主机无 adb/fastboot/真机连接，需人工操作）

1. 先刷入 OrangeFox：fastboot flash recovery OrangeFox-atom-MIUI13.0.8.0-recovery.img，或在已有 OrangeFox 中安装 OrangeFox-atom-MIUI13.0.8.0-recovery.zip（推荐，安装器同时把 sdcard/Fox/FoxFiles/Magisk.zip 解压到 /sdcard）。
2. 重启进入 OrangeFox（关机后 音量+ + 电源，或系统重启→Recovery）。
3. 确认 /sdcard/Fox/FoxFiles/Magisk.zip 存在（安装页会出现“安装 Magisk 31.1”按钮）。
4. 点「高级 → 安装 Magisk」或在「安装」页选 /sdcard/Fox/FoxFiles/Magisk.zip 刷入（默认 RECOVERYMODE=false，Magisk 会 patch /dev/block/by-name/boot 的 ramdisk）。
5. 重启进系统，安装 Magisk App（Magisk.zip 内 assets/stub.apk）确认版本 31.1；卸载用 /sdcard/Fox/FoxFiles/uninstall.zip。

## 6. 结论

- 本轮定位并修复「recovery.zip 缺 Magisk.zip」缺陷（ci_build.sh v2.14），run #16 产物已含官方 Magisk v31.1 zip + uninstall.zip，zip 已签名、update-binary 已适配 atom，magiskboot 对 recovery/boot 的 unpack/repack/cpio patch 均在 qemu 下验证通过；无其它新缺陷，不需再触发 CI。
- 需真机验证：实际刷入 Magisk.zip→重启取得 root、真实引导/触摸/显示、TEE+FBE 解密、分区读写、备份恢复、刷机安装、USB/MTP/ADB/FTP、振动马达。
