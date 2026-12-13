# SnowKernel — Realme GT6 (SM8650 / ColorOS 16)

<p align="center">
  <img src="https://img.shields.io/badge/Device-Realme%20GT6%20(RMX3800)-1E88E5?style=for-the-badge&logo=android&logoColor=white" alt="Device" />
  <img src="https://img.shields.io/badge/SoC-Snapdragon%208%20Gen%203%20(SM8650)-E53935?style=for-the-badge&logo=qualcomm&logoColor=white" alt="SoC" />
  <img src="https://img.shields.io/badge/OS-ColorOS%2016.0.10.510%20(A14)-43A047?style=for-the-badge" alt="ColorOS" />
  <img src="https://img.shields.io/badge/Kernel-GKI%206.1.141-6A1B9A?style=for-the-badge&logo=linux&logoColor=white" alt="Kernel" />
  <img src="https://img.shields.io/badge/Toolchain-Clang%2020.1.8%20%2B%20LLD-F4511E?style=for-the-badge&logo=llvm&logoColor=white" alt="Toolchain" />
  <img src="https://img.shields.io/badge/KMI%20ABI-0%20CRC%20Breaks-00897B?style=for-the-badge" alt="KMI ABI" />
</p>

**SnowKernel** is a production-hardened, KMI-safe custom GKI 6.1.141 kernel build suite for the **Realme GT6 (China — RMX3800, Qualcomm Snapdragon 8 Gen 3 / SM8650 Pineapple)** running **ColorOS 16.0.10.510**.

It combines **SukiSU-Nova v3.0.0**, dual-layer kernel stealth (**NoMount Prism + SuSFS v2.4.0 Hardened**), **20 Linux 6.1 CVE security backports**, **Baseband Guard**, **ADIOS I/O**, **BBRv3**, and **120Hz Asymmetric Schedutil** while strictly preserving stock GKI KMI/ABI compatibility (**8166/8486 symbols · 0 CRC breaks**) and stock `fastbootd` functionality.

---

## Key Features

### Root & Dual-Layer Kernel Stealth
- **SukiSU-Nova (`builtin-new`, v3.0.0):** Built-in KernelSU engine with LSM security hooks, `adbroot` support, Kernel Extension Center, and NyaZygisk compatibility.
- **NoMount Prism Built-in (`CONFIG_NOMOUNT=y`) + `_hook` / `_ghost` / `_pathhide`:** Hookless VFS path redirection without mount table pollution (`/proc/mounts` stays clean), process map/memory hiding (`maps`, `smaps`, `pagemap`, `mincore`, `VmSize`, `statm`), and path/`getpriority`/`statfs` cloaking.
- **SuSFS v2.4.0 Hardened (`susfs4oki`):** Surgically reconciled on top of NoMount via `susfs_patch_surgery.py` & `assert_guard_sites.py` (all 7 in-function guard sites verified):
  - 14 `sel_poison_ctx` points + extended constant-time hidden SELinux types (`ksu`, `ksu_file`, `lsposed_file`, `zygisk_file`, `xposed_data`, `xposed_file`, `yukizygisk_file`).
  - L1 64-byte aligned constant-time `susfs_sus_types_fast` table with `SUS_TYPE_HLIST` hash-collision protection.
  - `fake_status` on `/sys/fs/selinux/status`, `dirty_edges` + `susfs_spoof_avd_allowed_rcu` + post-`out` `avd->seqno = 1` (covers `class=0` early exit), and calibrated `1x` timing equalisation in `susfs_selinux_setprocattr`.
  - Debug logs (`CONFIG_KSU_SUSFS_ENABLE_LOG=n`), duplicate `PRIORITY_UID_FILTER`, and unstable ARMv9 `CONFIG_KPM` disabled.
- **Clean `/proc/config.gz` Spoofing:** Redirects `IKCONFIG` (`config_data`) to a clean pre-patch `stock_defconfig`, exposing zero custom/root config markers.

### Strict GKI KMI/ABI Stability
- **Exact Stock Identity:** Locks `uname -r` to `6.1.141-android14-11-o-g7598c3221214` with stock GKI build metadata (`build-user@build-host`, `#1 SMP PREEMPT`).
- **Zero KMI CRC Breaks:** Disables `CONFIG_BPF_STREAM_PARSER` and enforces `CONFIG_KASAN=y` + `CONFIG_KASAN_HW_TAGS=y` + `CONFIG_KASAN_VMALLOC=y` (keeping `kasan_flag_enabled` exported for `vendor_dlkm`, while disabling `KASAN_GENERIC`/`KASAN_SW_TAGS`).
- **Stock Ramdisk & `fastbootd` Preserved:** Repacks kernel `Image` cleanly into stock Android 14 boot header v4 without modifying recovery/ramdisk.

### Security & Modem Protection
- **20 Critical Linux 6.1 CVE Backports:** Applied at fuzz 0 across `binder`, `futex`, `af_unix`, `rtmutex`, `posix-cpu-timers`, `tcp`, `ipv4`, `exfat`, `pipe`, and `wacom HID`.
- **Additional Hardening:** `unicode_bypass_fix_6.1+` and `ktime_get_warn_once`.
- **Baseband Guard (`CONFIG_BBG=y`):** Native LSM (`baseband_guard` registered in `CONFIG_LSM`) protecting IMEI/baseband partitions.

### Performance, Gaming, I/O & Networking
- **Asymmetric Schedutil (20ms Hold-Time):** Prevents mid-frame frequency drops on 120Hz displays while maintaining instant ramp-up under combat/touch load.
- **ColorOS 16 OPlus Schedulers:** Enables `OPLUS_FEATURE_PERFORMANCE_SCHED`, `OPLUS_FEATURE_SCHED_DDL`, `OPLUS_SCHED_TUNE`, and `OPLUS_SCHED_GROUP_OPT` (with `REKERNEL` disabled to avoid hook conflicts).
- **ADIOS I/O Scheduler (`CONFIG_MQ_IOSCHED_DEFAULT_ADIOS=y`):** Low-latency default block I/O scheduler.
- **BBRv3 Default TCP Stack:** Backported with KMI-safe per-socket private context ownership (`0003`), plus `FQ` / `FQ_CODEL` / `CAKE` qdiscs and `IP_NF_TARGET_TTL` / `IP6_NF_TARGET_HL` netfilter targets.
- **zRAM Acceleration:** LZ4 v1.10.0 with ARMv8 assembly (`lib/lz4armv8.S`) + ZSTD 1.5.7.

---

## Repository Structure

```text
SnowKernel/
├── README.md
├── AGENTS.md                                 # Project memory & build baseline reference
├── .agents/skills/android-kernel-root/
│   └── SKILL.md                              # SM8650 KMI/ABI & troubleshooting runbook
├── scripts/
│   ├── setup_linux_env.sh                    # One-command Ubuntu/Debian Clang 20 + workspace setup
│   └── build_sukisu_nova_pro_clang20.sh      # Automated Pro build + 5-gate verification script
├── patches/
│   └── cctv18_patches/                       # LZ4 v1.10.0 ARMv8 ASM + ZSTD 1.5.7 patches
├── AnyKernel3/                               # Pre-configured AnyKernel3 template for SM8650
└── tools/
    └── magiskboot                            # Static ELF x86_64 binary for Android 14 boot repack
```

---

## Building from Source

### Host Requirements
- **OS:** Ubuntu 24.04 / 26.04 LTS or Debian 12 / 13 (`x86_64`) — native Linux recommended (WSL2 Ubuntu also supported).
- **Toolchain:** **Clang 20 + LLD 20** (`/usr/lib/llvm-20/bin`). **Do not use Clang 17** (causes ARMv8 vector codegen bootloop on this tree).
- **Filesystem:** Case-sensitive Linux filesystem (`ext4`, `btrfs`, `xfs`) with **$\ge$ 15 GB** free space (never build inside NTFS/FAT32).
- **Memory:** $\ge$ 8 GB RAM (16 GB or swap/zram recommended for LLD LTO/linking).

### Step 1: Clone SnowKernel & Bootstrap Environment
```bash
git clone https://github.com/lehieira/SnowKernel.git
cd SnowKernel
bash scripts/setup_linux_env.sh
```
> Do not run with `sudo bash`; the script prompts for `sudo` only when installing APT packages, LLVM 20, and USB udev rules.

`setup_linux_env.sh` automatically:
1. Installs all kernel host dependencies and **LLVM/Clang 20 + LLD 20** (from native APT or `apt.llvm.org`).
2. Installs Realme / OPPO / Qualcomm USB udev rules for passwordless `adb` & `fastboot`.
3. Stages `cctv18_patches`, `AnyKernel3`, `magiskboot`, and build scripts into `~/kernel_workspace`.
4. Clones `cctv18/oppo_oplus_realme_sm8650` (`op12` @ commit `7a244ff18620`), `cctv18/susfs4oki` (`oki-android14-6.1`), and `Bouteillepleine/kernel_patches`.

### Step 2: Provide Stock Boot Image *(Optional — required only for Fastboot `.img`)*
Place your stock ColorOS 16.0.10.510 `boot.img` at:
```text
~/kernel_workspace/stock/boot_stock_510.img
```

### Step 3: Build SnowKernel
- **Full build (Fastboot `.img` + AnyKernel3 `.zip`):**
  ```bash
  bash ~/kernel_workspace/build_sukisu_nova_pro_clang20.sh
  ```
- **AnyKernel3 `.zip` only (no stock `boot.img` needed):**
  ```bash
  ANYKERNEL_ONLY=1 bash ~/kernel_workspace/build_sukisu_nova_pro_clang20.sh
  ```
- **Pin local `susfs4oki` without fetching upstream updates:**
  ```bash
  OFFLINE_PATCHES=1 bash ~/kernel_workspace/build_sukisu_nova_pro_clang20.sh
  ```

### Supported Environment Variables

| Variable | Default | Description |
| :--- | :--- | :--- |
| `WORKSPACE` | `$HOME/kernel_workspace` | Build workspace on a case-sensitive Linux filesystem |
| `OUTPUT_DIR` | `$WORKSPACE/output` | Destination directory for built `.img` and `.zip` artifacts |
| `STOCK_BOOT` | `$WORKSPACE/stock/boot_stock_510.img` | Path to stock ColorOS 16.0.10.510 boot image |
| `LLVM_BIN` | `/usr/lib/llvm-20/bin` | Path to Clang 20 / LLD 20 binaries |
| `ANYKERNEL_ONLY` | `0` | Set `1` to skip `magiskboot` repack and output AnyKernel3 `.zip` only |
| `OFFLINE_PATCHES` | `0` | Set `1` to skip `git fetch/reset` on `susfs4oki` |

---

## Automated 5-Gate Post-Build Verification

Every build must pass all 5 automated gates before packaging:

| Gate | Check | Pass Criterion |
| :--- | :--- | :--- |
| **Gate 1** | Full KMI ABI CRC vs `android/abi_gki_aarch64.stg` | **0 CRC changed** across `vmlinux.symvers` |
| **Gate 2** | `kasan_flag_enabled` symbol export | Present in `vmlinux.symvers` (`EXPORT_SYMBOL`) |
| **Gate 3** | Kernel `Image` size | Strictly within `32 MB – 40 MB` (catches accidental `KASAN_GENERIC`) |
| **Gate 4** | Stock Vermagic string | Exact match: `Linux version 6.1.141-android14-11-o-g7598c3221214 ` |
| **Gate 5** | Embedded `/proc/config.gz` (`extract-ikconfig`) | Zero `KSU`/`NOMOUNT`/`SUSFS`/`ADIOS`/`BBR3` markers + stock `LOCALVERSION` |

---

## Flashing Guide

> **Disclaimer:** Modifying your boot image carries inherent risk. Always back up your stock `boot.img` and `init_boot.img` before flashing. You assume full responsibility for your device.

### Option A: AnyKernel3 Zip *(Recommended for existing root/recovery users)*
1. Flash `Anykernel3-Realme_GT6-SM8650-SukiSU-Nova-v3.0.0-Pro-Clang20.zip` via **SukiSU-Nova Manager**, Kernel Flasher, or Custom Recovery.
2. Reboot.

### Option B: Fastboot Boot Image
```bash
adb reboot bootloader
fastboot flash boot boot_GT6_SukiSU_Nova_v3.0.0_Pro_Clang20.img
fastboot reboot
```

### Recommended Companion Modules
- **Manager App:** SukiSU-Nova Manager (`v3.0.0` arm64-v8a).
- **Metamodule:** NoMount Suite (`v1.3.221+`) to manage hookless path hiding and WebUI rules.

---

## Troubleshooting

| Symptom | Root Cause | Solution |
| :--- | :--- | :--- |
| Bootloop after compiling with Clang 17 | Tree requires LLVM/Clang 20 ARMv8 codegen | Use Clang 20 (`LLVM_BIN=/usr/lib/llvm-20/bin`) |
| Bootloop with ~50 MB `Image` | `CONFIG_KASAN_GENERIC` inadvertently enabled | Keep `KASAN_HW_TAGS=y`, disable `KASAN_GENERIC` & `KASAN_SW_TAGS` |
| Bootloop / broken Wi-Fi/Audio (`vendor_dlkm`) | `kasan_flag_enabled` missing or KMI CRC mismatch | Never disable `CONFIG_KASAN` globally; ensure Gate 1 reports `0 CRC changed` |
| `fastbootd` inaccessible | Modified or mismatched ramdisk | Always repack against stock ColorOS 16.0.10.510 `boot.img` |

---

## Credits & Upstream Projects
- **SM8650 Kernel Base & zRAM Patches:** [cctv18/oppo_oplus_realme_sm8650](https://github.com/cctv18/oppo_oplus_realme_sm8650)
- **Root Engine:** [SukiSU-Nova](https://github.com/SukiSU-Nova/SukiSU-Nova)
- **SuSFS for OKI/GKI 6.1:** [cctv18/susfs4oki](https://github.com/cctv18/susfs4oki) & [simonpunk/susfs4ksu](https://gitlab.com/simonpunk/susfs4ksu)
- **NoMount Stack, CVE 6.1, BBRv3 & ADIOS Patches:** [Bouteillepleine/kernel_patches](https://github.com/Bouteillepleine/kernel_patches)
- **Baseband Guard:** [cctv18/Baseband-guard](https://github.com/cctv18/Baseband-guard)
- **AnyKernel3:** [osm0sis/AnyKernel3](https://github.com/osm0sis/AnyKernel3)
- **MagiskBoot:** [topjohnwu/Magisk](https://github.com/topjohnwu/Magisk)
