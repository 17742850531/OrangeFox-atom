# Round 5 深度验证报告：run #15（v2.13 + patch 0015 OrangeFox vendor hook 生效）

- 时间：2026-12-28 12:40 定时唤醒
- CI run：#15（52145990105，workflow build-recovery-v2.yml，SUCCESS，46m01s）
- 触发 commit：0296f91c06a1e37261100b9435760770a6a2d7e3（scripts/ci_build.sh v2.13），配套 patch 0015 95340a9ad1004d8ed17a2b2bb3804f63439946e2
- 产物（Release ci-latest，2026-12-27 18:21 UTC 刷新）：
  - recovery.img 134,217,728 B sha256 2c44d7173499d2daa658a5c22e0ae478e80793c4dc810def205b3d30e9a71c05
  - recovery.zip 55,126,341 B sha256 f47645fbc3be5559b127ef6576f5d8ede0b231dec82dea40ebab74c7fcb3fe14

## 1. 核心结论：patch 0015 生效，OrangeFox vendor hook 首次在 CI 实际执行

- ci-diag.log 出现 Building OrangeFox... / Setting up environment variables / Finished building OrangeFox，及 Fox_Before_Recovery_Image、Fox_After_Recovery_Image 调用与 magiskboot backup 步骤。
- ramdisk 条目 3902 → 3965（+63）：新增 /FFiles/*、/sbin/{aapt,ash,bash,clearthemes,decrypt,dir,emulated_storage.sh,fix_date,fox_list_apps,foxstart.sh,gnutar,lz4,magiskboot,mmgui,nano,printlog,prune_historic_logs.sh,resetprop,setdate,setgovernor,set_media_rw,sh,zip,zstd}、/system/bin/{ash,fox,lzma,xz}、/system/etc/{bash.bashrc,fox.cfg}、/twres/{changelog,credits,translators}.txt；命名产物 OrangeFox-R12.0_261227-Unofficial-atom.img（hook 内部 FOX_INTERNAL_RELEASE=R12.0），twrp 自报 R11.3，仅命名口径差异。
- prop.default 出现 ro.build.fox_id=69339c07-68d1-4183-a8c0-113bedc16272、ro.build.fox_codebase、ro.build.date.utc_fox=1798395601、ro.product.system.name=fox_atom；fox.cfg 写入 FOX_BUILD_DATE 与 SYSTEM/VENDOR/RECOVERY/BOOT 分区路径。

## 2. 新增二进制/脚本核查

- md5 与参考 R11.3 逐字节一致：sbin/{bash,lz4,zstd,gnutar,magiskboot,aapt,nano}、system/bin/lzma；zip 为我方静态版。
- 权限：/sbin 工具 0644 与参考 R11.3 相同；/system/bin/lzma 0755、twrp 0755，ash/fox/xz/sh/resetprop 为规范软链。
- ELF NEEDED：新增动态 ELF 依赖全解析；统计到的 391 条 missing 均来自 vendor/thh/ta/*.ta（TrustZone 固件，非普通 ELF），过滤后 0 缺失。
- qemu-user：system/bin/xz、lzma 打印版本 5.2.13；twrp 打印 OrangeFox openrecoveryscript command line tool, OrangeFox version R11.3；/sbin/* 静态 ELF 在 qemu rc=1 无输出，因其与参考 R11.3 的同一二进制 md5 完全相同，判定 qemu-user 环境限制，需真机核验。
- 脚本语法：sh -n 全通过（19 个，含 foxstart.sh、decrypt、mmgui、FFiles/OF_Dynamic/dynamic-partition-functions.sh、system/etc/bash.bashrc 等）。

## 3. 其它回归

- recovery_dtbo md5 7349dd02… ✓；kernel==prebuilt/kernel ✓；dtb==prebuilt/dtb.img ✓。
- lint：missing libs 20（TrustZone 预期）、dangling symlinks 16（标准 rootdir）、malformed XML 2（存量）、recovery.fstab 50 条、twrp.flags 36 条、sha256sum 3605 项 0 mismatch。
- recovery.zip：recovery.img 与独立 img md5 一致（85ef9d14…）；update-binary TARGET_DEVICE="atom"、OrangeFox (R11.3)、FOX_PATCH_VBMETA_FLAG="1"、占位符 0 残留、sh -n 通过；新增 sdcard/Fox/fox.bashrc、sdcard/Fox/FoxFiles/、INSTALL.txt。
- 主题/字体：新版 fox_12.1 现代主题 + InterDisplay 等字体，非参考旧 Black 主题，属设计代差。
- 与参考 R11.3 剩余差异：参考独有 system/lib64 中 vibrator 4 库与 libcppbor.so、libservices.so（设备树未配置 vibrator，可选项，待真机确认振动设置）；我方独有 libopenaes.so、FFiles/OF_DelFRP、sbin/{clearthemes,prune_historic_logs.sh,setgovernor,set_media_rw}。

## 4. 结论

无新的可修缺陷，本轮不触发新 CI（run #15 即最新产物）。需真机验证项：真实引导/触摸/显示、TEE+FBE 解密、分区读写、备份恢复、刷机安装、USB/MTP/ADB/FTP、振动马达。
