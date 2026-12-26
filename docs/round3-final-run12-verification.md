# round 3 最终验证（run #12，2026-12-27 定时任务）

## 产物（release ci-latest，2026-12-26T14:28Z；build-recovery-v2.yml run #12 = 51954734392，SUCCESS 57m16s）
- recovery.img 134,217,728 B sha256 `c36adbcfe85fb9297b5b4772e30fad80665df74b8e0268fdbb84280fb920c35c`
- recovery.zip 52,486,329 B sha256 `6eaa0b09493608d523bc5077e58217d92069db62d4cfb81c8bca9f89c8b4dca0`（zip 内 recovery.img sha256 同上）
- 代码：ci_build.sh v2.10（commit b223bb2）+ patch 0014（commit 47c4696）+ patch 0013（v2.9）

## 两个 bug 的修复验证
### Bug A：libopenaes.so（加密备份）— 已修复 ✅
- run #12 ramdisk 新增 `system/lib64/libopenaes.so`（27,200 B, md5 04e6aa5f1da0686a6c8c30d001e0755f），条目 3901→3902；与 run #11 文件清单 diff 仅此 1 项（其余仅 build date props）。
- qemu-aarch64 下 `system/bin/openaes` 不再报缺库，正常输出 OpenAES 0.7.0 用法；实测 roundtrip：100,000 B 明文 → enc 100,800 B → dec 后 md5 与明文一致（ROUNDTRIP_OK）。
- lint 缺库 ELF 21 → 20（剩余 20 个均属 vendor/thh/ta 的 TrustZone 安全世界 ELF，不在 Android 链接命名空间，属预期）。
- 根因修正记录：patch 0013（TWRP_REQUIRED_MODULES）只保证编译不保证进 ramdisk；真正生效的是 patch 0014 把 libopenaes.so 加进 `prebuilt/Android.mk` 的 `RECOVERY_LIBRARY_SOURCE_FILES`（relink_libraries 用 relink.sh 拷入 recovery root）。

### Bug B：recovery.zip installer 占位符 — 已修复并保持 ✅
- update-binary：`TARGET_DEVICE="atom"`、`TARGET_DEVICE_ALT="atom"`、`OrangeFox (R11.3)`、`Date: 26 December 2026`、`FOX_PATCH_VBMETA_FLAG="1"`；`MAIN_DEVICE|RELEASE_VER` 残留 0 处；`sh -n` 通过；`unzip -t` OK；updater-script = `#MAGISK\n`。

### 继承校验
- recovery_dtbo 83,844 B md5 `7349dd02d36aa52c6b1a057f764ab5c9` = 官方 MIUI 13.0.8.0 recovery_dtbo ✓
- dtb 166,639 B（md5 与官方一致）；ramdisk-files.sha256sum 3559 条 0 mismatch；themeversion 占位符 0 残留。

## 逐项功能测试矩阵（虚拟环境，MIUI 13.0.8.0.SJHCNXM 环境）
| 功能 | 方法 | 结果 |
|---|---|---|
| 启动镜像头/引导 | qemu 跑 ramdisk 内 magiskboot unpack recovery.img | 通过：OS_VERSION 15.0.0 / OS_PATCH_LEVEL 2099-12 / PAGESIZE 2048 / CMDLINE bootopt=64S3,32N2,64N2 buildvariant=eng / KERNEL、RAMDISK 均 gzip / RECOV_DTBO_SZ 83844 / DTB_SZ 166639 / VBMETA 存在。真机启动需实机 |
| ramdisk 完整性 | virtual_test + lint | 通过：3902 条目，3559 校验 0 mismatch；20 TA ELF 缺库+16 dangling symlink+2 模板 XML 均预期 |
| 动态链接完整性 | 对 252 个 ELF（system/bin+vendor/bin+vendor/bin/hw）readelf NEEDED 求解 | 通过：0 个未解析（vendor/lib64/libteei_daemon_vfs.so 等齐全） |
| 加密备份 | qemu 实测 openaes enc/dec roundtrip | 通过（ROUNDTRIP_OK） |
| 工具链 | qemu 实跑 toybox/magiskboot/resetprop/ozip_decrypt/nano/pigz/tar/gzip/zip/unzip/sgdisk/lpdump/sload_f2fs/make_f2fs/resize2fs/tune2fs | 全部可运行（rc=0，输出 usage/version） |
| 分区挂载/fstab | recovery.fstab 50 条、twrp.flags 36 条（30 设备节点）对比官方 MIUI13 by-name | 通过（静态；实际挂载需实机分区） |
| 解密（FBE/keymaster） | keystore2/keymint/gatekeeper 二进制与依赖闭包完整（见链接检查） | 静态通过；实际解密需真机 TEE + /data，VM 无法验证 |
| 触摸/显示、GUI | LCM 内核配置一致（round2）；63 twres XML（61 有效 + 2 主题模板）、fonts 19、languages 17、include 有 dummy 兜底 | 静态通过；触摸/显示需实机 |
| 备份/恢复 | tar/e2fsck/fsck.f2fs/sload_f2fs/make_f2fs/openaes 均可运行 | 工具级通过；实际分区读写需实机 |
| 刷机安装(zip) | installer 占位符 atom/R11.3 + sh -n + unzip -t + 断言模拟 | 通过（静态）；真机刷入需实机 |
| 终端/文件管理 | bash/nano/toybox/tar/zip/unzip 可运行 | 通过 |
| ADB/USB/MTP/FTP | adbd 及 libadbd*、init.recovery.usb.rc 存在，rc imports 0 缺失 | 静态通过；USB/MTP/FTP 实际连接需实机 |
| 日志 | logd/logcat 在 ramdisk，init.recovery.logd.rc 存在 | 静态通过 |
| init rc | 16 个 rc，14 个 service，import 缺失 0 | 通过；唯一缺 service bin 为未被 import 的 init.recovery.hlthchrg.rc 的 /charger（旧参考同样，非缺陷） |

## 结论与遗留
- run #12 为当前最新可用最终交付：两处 round3 bug 均已修复并验证；本轮深度测试未再发现需修复的新缺陷。
- 涉及真机硬件（启动、触摸、显示、TEE 解密、实际分区读写、USB/MTP/FTP、刷入）的部分在 VM 内只能静态/工具级验证，需实机确认。
- 遗留不改：bomb 预编译内核（config 差异无功能影响）、zip 未签名且无 FoxFiles 附加包、orsin/orsout 字符串未被引用。
