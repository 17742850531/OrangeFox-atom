# 最终交付（round 2）：MIUI 13.0.8.0.SJHCNXM 固件环境复测通过

日期：2026-12-26

## 产物（Release `ci-latest`）

| 文件 | 大小 (B) | SHA-256 |
|---|---|---|
| recovery.img | 134,217,728 | `c54ecb8661d025883513b9b186feae077a8a5a9df862ae566a587089ee83859c` |
| recovery.zip | 52,476,112 | `066d7411e376f0583415916ed959270239118b81217a5edf9dc215eff4be0711` |

- CI run：#10 `51942156702`（workflow `build-recovery-v2.yml`，ci_build.sh **v2.8**，commit `26e3ad5df0285407537d1dbe9a3a69f9cce48445`），**SUCCESS 42m 29s**
- zip 内含：recovery.img（sha256 与单独文件一致）+ META-INF/com/google/android/{update-binary(29878B), updater-script(8B)} + sdcard/Fox/fox.bashrc + INSTALL.txt（未签名）

## 本轮修复（v2.8）

用 atom 最新官方固件 **MIUI 13.0.8.0.SJHCNXM**（`atom_images_V13.0.8.0.SJHCNXM_20230630.0000.00_12.0_cn_acca549dfc.tgz`，md5 `acca549dfc4d010100275595ac38fa8e`）的官方 recovery_dtbo 替换 device tree 旧 `prebuilt/dtbo.img`：

- 旧：87,250 B，md5 `34f7c82ed1e994094966c4dfe37b560f`（与 MIUI13 官方 dtbo 不一致，FDT 差 ~52k 字节，来源为 bomb/旧版）
- 新：83,844 B，md5 `7349dd02d36aa52c6b1a057f764ab5c9`（= 官方 recovery.img 内嵌 recovery_dtbo，与固件 images/dtbo.img 前 83844B 逐字节一致）
- 实现：`files/device/xiaomi/atom/prebuilt/dtbo.img.xz.b64`（commit `1bb02b9`）+ `scripts/ci_build.sh` v2.8 step 4b 解码覆盖并 md5 强校验（commit `26e3ad5`）

## 复测结果（run #10 recovery.img）

- recovery_dtbo：83,844 B，md5 `7349dd02…`，与官方 MIUI 13 recovery.img 的 recovery_dtbo **字节一致** ✅（run #9 为 87,250 B `34f7c82e…`）
- dtb：md5 `9ca785f9…`，与官方 boot/recovery dtb **字节一致** ✅
- 头部：boot header v2，kernel 0x40080000 / ramdisk 0x47c80000 / page 2048 / dtb_addr 0x4bc80000，AVB footer 存在
- ramdisk：3900 条目，lint 与 run #6/#9 一致（21 缺库 ELF、16 dangling symlink、2 模板 XML 均非缺陷，与旧参考 R11.3 相同），ramdisk-files.sha256sum 3558 条 0 mismatch
- qemu-aarch64-static 冒烟：sh / toybox / e2fsck 1.45.4 / fsck.f2fs 1.14.0 / twrp (OrangeFox R11.3) 正常
- 与 run #9 差异仅为 prop.default 的 build date/fingerprint/incremental（2026-12-26 11:43:39 UTC, `eng.runner.20261226.114413`）

## 遗留（非阻塞）

1. `prebuilt/kernel` 仍是 bomb(k6875v1_64) config 的 prebuilt（官方 atom 内核同为 `4.14.186-perf-00253-g243e21b9a733`、同编译器 clang 11.0.1，config 差 8 组：MTK_PROJECT/APPENDED_DTB_IMAGE_NAMES/NFC/sensor/LOG_BUF_SHIFT 等），recovery 场景影响可忽略，未替换。
2. recovery.zip 未签名（未跑 sign_zip.sh）。
3. 未做真机刷入测试（仅虚拟环境验证）。
