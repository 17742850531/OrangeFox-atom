# Round 7 深度测试报告：recovery.zip 安装器全流程验证 + Magisk 边界条件 + run #16 全量回归

- 时间：2026-12-29 12:40 定时唤醒（UTC 2026-12-29 04:40 开始）
- CI 状态：最新仍为 run #16（52341224659，build-recovery-v2.yml，SUCCESS 42m25s，2026-12-28T16:52Z 创建，17:34Z 刷新 release），**无新 run**；本轮未触发新 CI。
- 触发 commit：`1cc91fbdfcc684416e0fcbdd28acaf1caffc4e48`（scripts/ci_build.sh v2.14）
- 产物（本轮重新下载到 `/home/user/build/ci_artifacts/run16_recheck/` 复核，与项目目录交付逐字节一致）：
  - recovery.img 134,217,728 B sha256 `165ff700cb20d3357afac626bb910c46c13878c8d753a3e4400a0a316c4f8f91`
  - recovery.zip 75,101,339 B sha256 `241a10188f2329f6869c79ac93fe51e07530fd4ae0db08893ce37d74a8acd029`（md5 `95ef90448e55e62a658bcec50affd799`）

## 1. recovery.zip 作为完整刷机包：静态审查（update-binary 29,908 B / 1093 行，`#!/system/bin/sh`）

- 版本头：OrangeFox installer V:20260912，`FOX_BUILT` 运行时打印 `OrangeFox (R12.0_261228) for atom`；`sh -n` 通过；无 `MAIN_DEVICE/RELEASE_VER/TODAY` 占位符。
- 设备/分区常量：
  - `TARGET_DEVICE="atom"`、`TARGET_DEVICE_ALT="atom"`
  - `RECOVERY_PARTITION="/dev/block/by-name/recovery"`、`BOOT_PARTITION="/dev/block/by-name/boot"`、`SYSTEM_PARTITION="/dev/block/mapper/system"`、`VENDOR_PARTITION="/dev/block/mapper/vendor"`
  - `FOX_PATCH_VBMETA_FLAG="1"`、`FOX_RESET_SETTINGS="1"`（与参考 R11.3 zip 内 installer 的 23/95/98 行逐项相同，说明是上游一致配置，非我方误配）
- 流程语义（阅读源码确认）：
  1) `CheckRequirements` 用 `getprop ro.product.device`/`ro.build.product` 断言 atom；prop.default 无 `ro.product.device=`，但 Android 12 init `property_initialize_ro_product_props()` 会从 `ro.product.{odm,vendor,system_ext,system}.device=atom` 派生（官方 MIUI13 recovery 与参考 R11.3 同样缺该键），运行时断言通过。
  2) 大小校验：`Partition_Size=$(blockdev --getsize64 $RECOVERY_PARTITION)` 与 `Recovery_Size=stat -c %s recovery.img` 比较，仅当 `newF > oldF` 才报错；MT6873 官方 scatter 中 recovery 分区 `0x8000000`=134,217,728 B 恰等于镜像大小，不触发；boot 64MiB。
  3) footprint/backup：擦除（`erase_image`）→ `flash_image` 写 recovery.img → 写后清理；不触碰 boot/vbmeta 之外分区；`FOX_PATCH_VBMETA_FLAG=1` 会在完成后处理 vbmeta 校验标志（stock recovery overwrite 处理，4 个文件改 `.bak`）。
  4) `GetCacheDir` 读 `/etc/fstab` 找 `/cache`：ramdisk 初始无 `/etc/fstab`，TWRP 运行时 `partitionmanager.cpp Write_Fstab()` 写出 `/dev/block/by-name/cache /cache ext4 rw 0 0` → `cache_dir=/cache/`；`LogFreshInstall` 写 `/cache/recovery/Fox_Installed`（内容 `FOX_NEW=1`），与 `twrp-functions.cpp Fresh_Fox_Install()` 读取路径一致。
  5) `Install_OrangeFox_Extras_To_sdcard`：用 OrangeFox 自带 `unzip` 解压 zip 的 `sdcard/` 到 `/sdcard`（内部存储），并 `chown media_rw:media_rw`、`chcon u:object_r:media_rw_data_file:s0`；`/sdcard` 未挂载时回退 `$EXTERNAL_STORAGE` 或 `/data/media/0`（未解密的边界静默跳过，不报错）。
  6) 清理旧配置：`Reset_Settings` 删 `$FOX_HOME/fox*`（上游行为，连 `sdcard/Fox/fox.bashrc` 一并清掉；R11.3 参考包相同）；`FoxFiles/` 不动。
  7) 日志：备份 recovery.log 到 `$FOX_HOME/logs/install.log`；结束后倒计时重启进 recovery。
- 依赖工具在 ramdisk 内齐备：`/system/bin/{flash_image,erase_image,blockdev,dd,stat,grep,awk,unzip→ziptool,zip,sed,sh,toybox,resetprop,chcon,chown,recovery}`、`/sbin/{foxstart.sh,magiskboot,...}`；`find_grep` 选择 `toybox grep`（ramdisk 无 busybox）。
- 签名与清单：SignApk（META-INF/CERT.RSA/SF/MF，O=Android/CN=Android），`openssl smime -verify` 通过；MANIFEST/SF 覆盖 9 个非 META-INF 条目（update-binary、updater-script 8 B `#MAGISK\n`、recovery.img、Magisk.zip、uninstall.zip、fox.bashrc、default.prop、fox_build_vars.txt、INSTALL.txt）。

## 2. 安装器模拟执行（mock 环境 `/home/user/work_r7/sim/`，qemu 无关，bash 跑完整脚本）

- `bash update-binary.sim 3 1 recovery.zip` → 全程 rc=0，关键输出：
  - `- OrangeFox (R12.0_261228) for atom ...`（断言通过）
  - `- Partition_Size=134217728 bytes; Recovery_Size=134217728 bytes`（大小校验通过）
  - `- Cleaning the recovery partition (sda18)` → `- Flashing OrangeFox recovery...`（flash.log：`ERASE_IMAGE sda18`、`FLASH_IMAGE sda18 .../ofox_installer/recovery.img` size=134217728）
  - `- Installing FoxFiles on the internal SD ... internal_SD=.../sdcard`
  - `- Disabling stock recovery overwrites...`（4 个文件生成 `.bak`）
  - `- OrangeFox fresh installation - ... Fox_Installed`
  - `- Removing any old OrangeFox configuration files ...`
  - `- Backing up recovery.log to .../sdcard/Fox/logs/install.log ...`
  - `- Finished installing OrangeFox!` → 倒计时 → `REBOOT recovery`
- 解压产物：`sdcard/Fox/FoxFiles/{Magisk.zip,uninstall.zip}` md5 均 `ea9d711c51cd965eb344c7c889f6cab1` ✓；旧 `.fox*` 配置被清、`FoxFiles` 保留。
- 说明：模拟中 `Fox_Installed` 打印路径嵌套为 sed 路径映射二次替换造成的 harness 现象，非脚本缺陷（真实设备为 `/cache/recovery/Fox_Installed`）；倒计时结尾 "auto-reboot has failed" 也是 mock 中 `reboot` 不真正重启导致的固定分支。
- 另用 ramdisk 真 `unzip`（ziptool，qemu-aarch64）对 run16 zip 实测：`unzip -l` 清单 12 项 ✓；`unzip -o recovery.zip INSTALL.txt` 成功（rc=0）；`unzip -o recovery.zip sdcard/Fox/FoxFiles/Magisk.zip` 成功，产物 md5 `ea9d711c…` 与源一致 ✓。

## 3. Magisk.zip 与刷入边界条件（沿袭 round 6 结论并复核）

- zip 内 `sdcard/Fox/FoxFiles/Magisk.zip`：Magisk v31.1（`MAGISK_VER='31.1'`，code 31100），10,010,027 B，md5 `ea9d711c51cd965eb344c7c889f6cab1`，sha256 `e10a77e22d83073fb473c45f2110ef0917478f926ccdf940df2d06ecfff15ebd`，与 OrangeFox vendor/recovery main `Files/Magisk.zip` 一致；签名 `C=TW,L=Taipei,CN=John Wu`；`unzip -t` 无错；update-binary/updater-script/util_functions.sh `sh -n` 通过。
- OrangeFox Magisk 功能：`fox_magisk_path=/sdcard/Fox/FoxFiles`；未定义 `FOX_MOVE_MAGISK_INSTALLER_TO_RAMDISK`（无需 `/FFiles/OF_Magisk`）；`twres/ui.xml` `magisk_ver=31.1`；`install.xml`/`advanced.xml` 的「安装 Magisk」入口 `fileexists` 该路径 → 刷完 recovery.zip 后入口可用。
- magiskboot 虚拟验证（qemu-user 跑 Magisk 31.1 `lib/arm64-v8a/libmagiskboot.so`）：run16 recovery.img `unpack` 成功（HEADER_VER 2、KERNEL_SZ 17276384、RAMDISK_SZ 38073052、RECOV_DTBO_SZ 83844、DTB_SZ 166639、PAGESIZE 2048、gzip/gzip、VBMETA）；`cpio ramdisk.cpio test`=0（stock 未打 Magisk）；`repack` 后 kernel/dtb/recovery_dtbo md5 与原始一致（`9242ef34…`/`9ca785f9…`/`7349dd02…`）；模拟 `boot_patch.sh` 的 cpio 操作序列（add init magiskinit、overlay.d、backup、.backup/.magisk）后 `cpio test`=1 ✓。
- 官方 MIUI13 boot.img ramdisk `cpio test`=0 → 默认 `RECOVERYMODE=false` 会 patch `/dev/block/by-name/boot`（有 ramdisk，正常）。
- 边界：若 `boot` 已被打过 Magisk，Magisk 安装器会走 restore/backup 流程；`uninstall.zip` 与 `Magisk.zip` 同源（同 md5），可卸载。

## 4. 全量虚拟回归（run16 解包 `/home/user/test/vt16/unpack/ramdisk_dir`）

- 镜像结构：kernel==prebuilt/kernel（`0c4346f1…`）、dtb==prebuilt/dtb.img（`9ca785f9…`）、recovery_dtbo==官方 MIUI13（`7349dd02…`）；ramdisk 3965 条目；`ramdisk-files.sha256sum` 3605 项 0 mismatch。
- ramdisk 脚本/ELF：18 个 `#!...sh` 脚本 `sh -n` 全过（含 19 个 hook 脚本另验）；246 个 ELF 的 NEEDED 在 `{system,vendor}/{lib64,lib,lib64/hw}` 内 0 未解析（此前的 20 项 TrustZone/TEE `thh/ta` 属 vendor 闭源外部依赖，已在 vendor/lib64 归位）。
- fstab/twrp.flags 对比 MIUI13.0.8.0 官方 `recovery.fstab`（54 条）：我方 `recovery.fstab` 50 条 + `twrp.flags` 36 条；按 `/dev/block/by-name/*` 名称覆盖率 50/50 全包含、无缺口无多余；差异仅是挂载点命名（官方 `/mnt/vendor/protect_f` vs 我方 `/protect_f` 等）与新增 `mi_ext/system_ext` 逻辑分区，符合 OrangeFox 约定。
- 主题/UI：`twres/ui.xml` themeversion=3（非占位符）；pages 19 个、themes 含 accent/font/navbar/style/sed/styles；languages 17 个（含 en/zh_CN/zh_TW）；fonts 19 个。
- 解密/FBE/keymaster：`system/bin/{keystore2,keystore_cli_v2,openaes,fsck.f2fs,make_f2fs,fscryptpolicyget,teei_daemon(vendor/bin)}`、`system/lib64/{libfscrypttwrp.so,libkeymint.so,libkeymint_support.so,libgatekeeper.so,libgatekeeper_aidl.so,libkeystore2_*,libopenaes.so}`、`vendor/bin/hw/{android.hardware.gatekeeper@1.0-service,android.hardware.keymaster@4.1-service.beanpod}`、`vendor/lib64/hw/{gatekeeper.beanpod.so,libSoftGatekeeper.so}`、`vendor/lib64/libteei_daemon_vfs.so` 齐全；`openaes` 在 qemu 下 enc→dec 往返 `cmp` 通过（enc=0 dec=0）。
- 备份恢复/刷机工具链：`/system/bin/{flash_image,erase_image,dump_image,bootctl,lpdump,lptools,avbctl,simg2img,e2fsck,fsck.f2fs,fsck.exfat,fsck.fat,fsck.ntfs,mke2fs,mkfs.fat,mkfs.ntfs,mkexfatfs,exfat-fuse,mount.ntfs,resize2fs,toybox(tar/blockdev/dd/gzip/mount/umount/chcon/chown/nc/netcat二进码),zip,unzip→ziptool,openaes,ozip_decrypt}`、`/sbin/{gnutar,lz4,zstd,zip,magiskboot,aapt,nano,ash,bash,foxstart.sh,decrypt,mmgui,...}` 齐全。
- 终端/文件管理/ADB/USB/MTP：`system/bin/adbd` + `system/etc/init/hw/init.rc:103 service adbd /system/bin/adbd --root_seclabel=u:r:su:s0 --device_banner=recovery`；`init.recovery.usb.rc` 配 `mtp.gs0` functionfs、`sys.usb.config=mtp,adb` 时 start adbd，MTP 支持在 twrp 二进制内建；`minadbd`、`sideload` 由 recovery 内建；`/system/bin/nano`、`/sbin/nano`、`twres` 文件管理器页面 files.xml/rmmanager.xml 在；**FTP**：TWRP/OrangeFox 上游不内置 FTP 服务（整树无 ftpd 实现），该项只能通过 `adb`/MTP/`toybox nc` 间接使用，标注为「上游不支持，非缺陷」。
- 日志：`logcat/logd`、`dmesg`、`/sbin/printlog`、`/sbin/prune_historic_logs.sh`、`recovery.log` 路径处理齐备；`file_contexts` 957 行；`prop.default`/`fox.cfg`（FOX_BUILD_DATE=Mon Dec 28 17:33:26 2026、fox_id d37cd157-…）正确。
- qemu smoke（历史一致）：sh/toybox/e2fsck/fsck.f2fs/twrp(`OrangeFox R11.3` version banner) 正常；`recovery --version` 在 qemu 下 SIGSEGV 属 qemu-user 环境限制。

## 5. 本轮发现

- 无新增可修缺陷 → 不触发新 CI（run #16 即最新）。所有检查项与上一轮结论一致，仅新增安装器全流程模拟与 ziptool/openaes 实测证据。

## 6. 真机使用 Magisk.zip 刷入步骤（云主机无 adb/fastboot/真机连接，需在真机人工执行）

1. 刷入 OrangeFox：
   - 已有可用 OrangeFox：把 `OrangeFox-atom-MIUI13.0.8.0-recovery.zip` 放到手机，在 OrangeFox 里「安装」它（推荐，安装器同时把 `sdcard/Fox/FoxFiles/Magisk.zip` 解到 `/sdcard`）；
   - 否则 `fastboot flash recovery OrangeFox-atom-MIUI13.0.8.0-recovery.img`（刷后首次进 OrangeFox 会在 /sdcard/Fox 初始化，可手动把 zip 里 `sdcard/Fox/FoxFiles/*` 拷到手机 `/sdcard/Fox/FoxFiles/`）。
2. 重启进入 OrangeFox（关机后 音量+ + 电源）。
3. 确认 `/sdcard/Fox/FoxFiles/Magisk.zip` 存在（OrangeFox「安装」界面能看到「安装 Magisk 31.1」按钮）。
4. 点「高级 → 安装 Magisk」或「安装」页选 `/sdcard/Fox/FoxFiles/Magisk.zip` 刷入（默认 `RECOVERYMODE=false`，patch `/dev/block/by-name/boot`；MIUI13 官方 boot ramdisk cpio test=0，正常路径）。
5. 重启进系统，打开 Magisk App 确认版本 v31.1 并检查 root；卸载：OrangeFox 里刷 `/sdcard/Fox/FoxFiles/uninstall.zip`。

## 7. 需真机验证项（云端无法覆盖）

实际引导/触摸/显示、TEE+FBE 解密、分区读写、备份恢复、刷机安装、终端/文件管理、ADB/USB/MTP 实机枚举、振动马达（参考 R11.3 独有的 6 个 vibrator/cppbor 库未打包，设备树未配 vibrator）、实际刷入 Magisk.zip 后 root 状态。
