# SnowKernel — Realme GT6 (SM8650) ColorOS 16 Project Memory

## 1. Core Target Specification
- **Device:** Realme GT6 (China - RMX3800), Qualcomm Snapdragon 8 Gen 3 (SM8650 / Pineapple).
- **OS / Firmware:** ColorOS 16.0.10.510 (Android 14, GKI KMI 6.1.141).
- **Required Vermagic:** `6.1.141-android14-11-o-g7598c3221214`.
- **Kernel Source:** `https://github.com/cctv18/oppo_oplus_realme_sm8650` (branch `op12`, commit `7a244ff186208e81791a0792d5032b63dbad2eda`).
- **Required Compiler:** Ubuntu/LLVM Clang 20 (20.1.8) + LLD 20. Do not use Clang 17 (causes bootloop).

## 2. Integrated Stack (SukiSU-Nova v3.0.0 Pro)
- **Root Engine:** SukiSU-Nova (`builtin-new`, v3.0.0, Kernel Code `30007`, LSM hooks, `adbroot`).
- **Dual-Layer Stealth:** NoMount Prism Built-in (`CONFIG_NOMOUNT=y`) + `_hook/_ghost/_pathhide` + SuSFS v2.4.0 Hardened (`cctv18/susfs4oki`), merged via `susfs_patch_surgery.py` & `assert_guard_sites.py`, plus clean `/proc/config.gz` (`stock_defconfig`) spoof.
- **0-Break KMI Gate:** `CONFIG_BPF_STREAM_PARSER=n`, `CONFIG_KASAN=y` + `CONFIG_KASAN_HW_TAGS=y` + `CONFIG_KASAN_VMALLOC=y` (`kasan_flag_enabled` exported), verified **8166/8486 ABI symbols · 0 CRC changed** vs `android/abi_gki_aarch64.stg`.
- **Security & Baseband:** 20 Linux 6.1 CVE backports, `unicode_bypass_fix_6.1+`, `ktime_get_warn_once`, and Baseband Guard (`baseband_guard` in `CONFIG_LSM`).
- **Performance & Network:** ADIOS default I/O scheduler, BBRv3 default TCP (KMI-safe per-socket ctx) + `FQ`/`FQ_CODEL`/`CAKE` + `TTL`/`HL`, Asymmetric Schedutil (20ms hold-time for 120Hz), ColorOS 16 Performance Sched + DDL, LZ4 v1.10.0 ARMv8 ASM (`lz4armv8.S`) + ZSTD 1.5.7.

## 3. Repository Files
- `README.md`: Build, verification, and flashing documentation.
- `scripts/setup_linux_env.sh`: Automated Ubuntu/Debian (`x86_64`) Clang 20 + workspace setup script.
- `scripts/build_sukisu_nova_pro_clang20.sh`: Automated portable Pro build script with 5-gate verification (supports `ANYKERNEL_ONLY=1` and `OFFLINE_PATCHES=1`).
- `patches/cctv18_patches/`: LZ4 v1.10.0 ARMv8 ASM & ZSTD 1.5.7 patches.
- `AnyKernel3/`: SM8650 AnyKernel3 packaging template.
- `tools/magiskboot`: Static ELF `x86_64` binary for Android 14 boot image repacking.
- `.agents/skills/android-kernel-root/SKILL.md`: Technical KMI/ABI & troubleshooting runbook.
