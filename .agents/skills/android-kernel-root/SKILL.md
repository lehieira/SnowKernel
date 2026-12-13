---
name: android-kernel-root
description: Comprehensive runbook and reference for building, patching, tuning, and deploying custom Android kernels (GKI & OEM trees like ColorOS/Realme/OnePlus SM8650) with root solutions (BakaSU, SukiSU Ultra, KernelSU, APatch), preserving KMI/ABI stability, repackaging with magiskboot, and gaming governor optimization.
---

# Android Kernel Root & Optimization Runbook

Chuyên biệt cho quy trình phát triển, biên dịch, tích hợp Root (BakaSU, SukiSU Ultra, KernelSU, SuSFS, Baseband Guard) và tối ưu hóa hiệu năng gaming trên Android Kernel (đặc biệt là Qualcomm Snapdragon 8 Gen 3 / SM8650 và ColorOS / Realme UI / OxygenOS).

---

## 1. Nguyên Tắc Vàng Giữ Vững KMI & ABI (Chống Bootloop)

### 1.1 Khóa Vermagic (Version Magic) Chuẩn 100%
Khi build kernel thay thế cho firmware OTA, kernel phải khớp 100% chuỗi vermagic với kernel gốc xuất xưởng, nếu không các module phần cứng vendor (`vendor_dlkm`: Wi-Fi, Audio, Camera, Sched) sẽ bị từ chối nạp:
```bash
# 1. Tắt tính năng tự động thêm dấu '+' hoặc hash commit git
scripts/config --file out/.config -d LOCALVERSION_AUTO
: > .scmversion
sed -i 's/scm_version="$(scm_version --short)"/scm_version=""/' scripts/setlocalversion

# 2. Khóa hậu tố vermagic giống hệt uname -r của stock OTA
# Ví dụ ColorOS 16.0.10.510:
scripts/config --file out/.config --set-str LOCALVERSION "-android14-11-o-g7598c3221214"
```

### 1.2 Tuyệt Đối Tránh Tắt/Bật Lệch ABI Của Vendor DLKM
- **Không tự ý tắt `CONFIG_ARM64_PTR_AUTH_KERNEL` / `CONFIG_ARM64_BTI_KERNEL`**: Các module vendor OEM (`vendor_dlkm`) được hãng build sẵn với tập lệnh PAC (`paciasp`/`autiasp`). Nếu tắt cờ này trong nhân, cấu trúc frame stack và hàm gọi giữa Kernel và Vendor Module bị lệch $\rightarrow$ **Panic và Bootloop ngay lập tức**.
- **Không tắt toàn bộ `CONFIG_KASAN` và không để rơi vào bẫy `CONFIG_KASAN_GENERIC`**:
  - Trên GKI 6.1 ARM64 (ColorOS 16 SM8650), **`CONFIG_KASAN=y` + `CONFIG_KASAN_HW_TAGS=y` + `CONFIG_KASAN_VMALLOC=y`** là một phần của KMI/ABI gốc (`kasan_flag_enabled` nằm trong `abi_gki_aarch64_qcom`, `struct kmem_cache` có `kasan_info`, `enum pageflags` có `PG_skip_kasan_poison`). Tắt `-d KASAN` sẽ làm mất `__ksymtab_kasan_flag_enabled` và lệch `CONFIG_MODVERSIONS` CRC của `vendor_boot`/`vendor_dlkm` $\rightarrow$ **Bootloop 100%**.
  - Ngược lại, nếu tắt `ARM64_MTE` hoặc cấu hình sai Kconfig khiến `CONFIG_KASAN_GENERIC=y` tự bật, file `Image` sẽ phình từ ~35MB lên ~50MB $\rightarrow$ **Bootloop 100%**.
  - **Quy tắc bắt buộc:** Giữ `KASAN_HW_TAGS=y`, **chỉ** tắt `KASAN_GENERIC` và `KASAN_SW_TAGS`:
    ```bash
    scripts/config --file out/.config -e KASAN -e KASAN_HW_TAGS -e KASAN_VMALLOC
    scripts/config --file out/.config -d KASAN_GENERIC -d KASAN_SW_TAGS
    ```

### 1.3 Bỏ Rào Cản Chữ Ký Module (Module Signature)
Để kernel nạp được cả module tùy biến và driver vendor không bị lỗi chữ ký:
```bash
scripts/config --file out/.config -d MODULE_SIG_PROTECT
scripts/config --file out/.config -d MODULE_SIG_FORCE
scripts/config --file out/.config -d TRIM_UNUSED_KSYMS
scripts/config --file out/.config --set-val FRAME_WARN 4096
```

---

## 2. Thiết Lập Toolchain LLVM / Clang 20 (Chuẩn Cho ColorOS 16 SM8650)

Đối với cây nguồn kernel ColorOS 16 / Linux 6.1.141 mod từ repo `cctv18/oppo_oplus_realme_sm8650`, **bắt buộc sử dụng Ubuntu Clang 20 (LLVM 20.1.8)**. Sử dụng Clang 17 sẽ dẫn đến mã vector ARMv8 bị lệch gây bootloop liên tục.

```bash
export LLVM_BIN="/usr/lib/llvm-20/bin"
export PATH="${LLVM_BIN}:${PATH}"
export ARCH=arm64 SUBARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export PAHOLE=/usr/bin/pahole
export CC="${LLVM_BIN}/clang"
export LD="${LLVM_BIN}/ld.lld"
export AR="${LLVM_BIN}/llvm-ar"
export NM="${LLVM_BIN}/llvm-nm"
export OBJCOPY="${LLVM_BIN}/llvm-objcopy"
export OBJDUMP="${LLVM_BIN}/llvm-objdump"
export STRIP="${LLVM_BIN}/llvm-strip"
export KCFLAGS="-O2 -Wno-error"
```

### 2.1 Sửa Lỗi Con Trỏ Trong `libbpf.c` Dưới Clang 20
```bash
sed -i 's/char \*next_path;/const char *next_path;/' tools/lib/bpf/libbpf.c 2>/dev/null || true
sed -i 's/-Werror//g' tools/lib/bpf/Makefile 2>/dev/null || true
```

---

## 3. Tích Hợp BakaSU & SuSFS v2.3.0

### 3.1 Cấu Hình BakaSU Sạch Sẽ (Loại Bỏ Git Commit / Tác Giả)
Trong BakaSU v4.2.0+, KPM đã bị loại bỏ vì không ổn định trên ARMv9. Để tên phiên bản hiển thị sạch sẽ dạng `v4.2.0-rc3 (35252/6)` trên App Manager:
```bash
scripts/config --file out/.config -e KSU
scripts/config --file out/.config -e KSU_MULTI_MANAGER_SUPPORT
scripts/config --file out/.config -d KSU_DEBUG
scripts/config --file out/.config --set-str KSU_FULL_NAME_FORMAT "%TAG_NAME%"
```

### 3.2 Tích Hợp SuSFS v2.3.0 (`susfs4oki`)
1. Patch mã nguồn vào `fs/`, `include/linux/`, áp dụng `50_add_susfs_in_gki-android14-6.1.patch`.
2. Sửa lỗi `undefined symbol: fake_state` trong SELinux:
   ```bash
   sed -i 's/extern struct selinux_state fake_state;/struct selinux_state fake_state;/' security/selinux/hooks.c
   ```
3. Bật đầy đủ các cờ SuSFS:
   ```bash
   scripts/config --file out/.config -e KSU_SUSFS
   scripts/config --file out/.config -e KSU_SUSFS_SUS_PATH
   scripts/config --file out/.config -e KSU_SUSFS_SUS_MOUNT
   scripts/config --file out/.config -e KSU_SUSFS_SUS_KSTAT
   scripts/config --file out/.config -e KSU_SUSFS_SPOOF_UNAME
   scripts/config --file out/.config -e KSU_SUSFS_ENABLE_LOG
   scripts/config --file out/.config -e KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS
   scripts/config --file out/.config -e KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG
   scripts/config --file out/.config -e KSU_SUSFS_OPEN_REDIRECT
   scripts/config --file out/.config -e KSU_SUSFS_SUS_MAP
   ```

### 3.3 Tích Hợp Baseband Guard (BBG - Bảo Vệ IMEI / Sóng)
Baseband Guard hoạt động như một module LSM native. Phải nạp `baseband_guard` vào `CONFIG_LSM`:
```bash
scripts/config --file out/.config -e BBG
scripts/config --file out/.config -e BBG_BLOCK_RECOVERY
LSM_CURRENT=$(grep "CONFIG_LSM=" out/.config | cut -d'"' -f2)
if [[ "$LSM_CURRENT" != *"baseband_guard"* ]]; then
    scripts/config --file out/.config --set-str CONFIG_LSM "${LSM_CURRENT},baseband_guard"
fi
```

### 3.4 Khả Năng Tương Thích Với Module Quản Lý (ReSuSFS)
Module **ReSuSFS** (bởi ahmed-alnassif) hỗ trợ 100% BakaSU + Built-in SuSFS. Cảnh báo *"You should use susfs lkm..."* là dành cho các kernel thiếu patch KMI; kernel của chúng ta đã chuẩn KMI nên nhận `SuSFS: Built-in (Active)` ngay lập tức.

---

## 4. Quy Trình Đóng Gói Boot Image (Header v4 - Android 14)

```bash
REPACK_DIR="$WORKSPACE/repack"
mkdir -p "$REPACK_DIR" && cd "$REPACK_DIR"

cp "$WORKSPACE/magiskboot" ./magiskboot && chmod +x ./magiskboot
cp "$STOCK_BOOT" ./boot.img

# Unpack boot stock
./magiskboot unpack boot.img

# Thay thế kernel mới
cp "$OUT/arch/arm64/boot/Image" ./kernel

# Repack lại boot.img
./magiskboot repack boot.img new-boot.img
```

---

## 5. Tinh Chỉnh Chống Khựng & Giữ Khung Hình Trong Game (Combat Stutter Fix)

1. **LZ4 v1.10.0 + ARMv8 Assembly (`lz4armv8.S`) & ZSTD 1.5.7**: Giảm tối đa thời gian nén/xả zRAM, xóa bỏ hiện tượng khựng khung hình khi combat đông người.
2. **Frequency Flutter Fix**:
   - Nâng `down_rate_limit_us` lên **20.000µs – 40.000µs (20–40ms)** để CPU không sụt xung về đáy giữa 2 frame.
   - Hạ `up_rate_limit_us` xuống **500µs** để bắt xung ngay khi thao tác combat.
3. **GPU Adreno Floor Clock**: Khóa sàn xung `min_clock_mhz` ở **350MHz – 410MHz** khi chạy game để tránh rớt khung hình khởi đầu.
4. **WLAN IRQ Isolation**: Gán ngắt Wi-Fi về Little Cores (Cores 0-1) tránh đè ngắt lên các nhân xử lý luồng game chính.

---

## 6. Xử Lý Các Sự Cố Thực Tế (Troubleshooting Runbook)

| Hiện tượng | Nguyên nhân | Cách khắc phục |
| :--- | :--- | :--- |
| **Bootloop sau khi build bằng Clang 17** | Cây nguồn cctv18 SM8650 yêu cầu Clang 20; Clang 17 tạo lệch mã vector ARMv8. | Đổi 100% toolchain sang Clang 20 (LLVM 20.1.8). |
| **Bootloop do phình Image (~50MB)** | `CONFIG_KASAN_GENERIC` bị kích hoạt ngầm. | Tắt `-d KASAN_GENERIC -d KASAN_SW_TAGS`, giữ `KASAN_HW_TAGS=y`, đảm bảo file `Image` ~35MB - 36.5MB. |
| **Bootloop do thiếu `kasan_flag_enabled`** | Tắt `-d KASAN` làm mất `CONFIG_KASAN_HW_TAGS=y` & gãy GKI KMI ABI của `vendor_dlkm`. | Bắt buộc giữ `CONFIG_KASAN=y`, `CONFIG_KASAN_HW_TAGS=y`, `CONFIG_KASAN_VMALLOC=y`; xác minh `llvm-nm out/vmlinux` có `__ksymtab_kasan_flag_enabled`. |
| **Lỗi undefined symbol fake_state** | Patch SuSFS khai báo `extern` nhưng thiếu definition. | Thêm `struct selinux_state fake_state;` vào `security/selinux/hooks.c`. |
| **Lỗi BBG not enable in CONFIG_LSM** | Chưa khai báo module LSM trong `.config`. | Thêm `baseband_guard` vào chuỗi `CONFIG_LSM`. |
| **Lỗi con trỏ libbpf khi compile** | Clang 20 kiểm soát nghiêm ngặt kiểu `const char*`. | Sửa `char *next_path;` thành `const char *next_path;` trong `tools/lib/bpf/libbpf.c`. |
| **Không vào được fastbootd** | Mod ramdisk đè sai cấu trúc recovery/fastbootd. | Giữ nguyên ramdisk stock ColorOS 16 khi repack boot. |
