#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# SnowKernel (Realme GT6 SM8650 / ColorOS 16.0.10.510) - Linux Build Env Setup
# Target OS : Ubuntu 24.04 / 26.04 LTS & Debian 12 / 13 (x86_64)
# Toolchain : LLVM / Clang 20 + LLD 20 (/usr/lib/llvm-20/bin)
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORKSPACE="${WORKSPACE:-$HOME/kernel_workspace}"
WORKSPACE="$(realpath -m "$WORKSPACE")"
COMMON="$WORKSPACE/kernel_platform/common"
KERNEL_REPO="https://github.com/cctv18/oppo_oplus_realme_sm8650.git"
KERNEL_BRANCH="op12"
KERNEL_COMMIT="7a244ff186208e81791a0792d5032b63dbad2eda"
SKIP_APT="${SKIP_APT:-0}"
SKIP_UDEV="${SKIP_UDEV:-0}"
SKIP_CLONE="${SKIP_CLONE:-0}"
CCACHE_MAX_SIZE="${CCACHE_MAX_SIZE:-8G}"

echo "================================================================="
echo "❄️  SNOWKERNEL (REALME GT6 SM8650) - LINUX BUILD ENV SETUP"
echo "   Repo Root  : $REPO_ROOT"
echo "   Workspace  : $WORKSPACE"
echo "   Kernel Repo: $KERNEL_REPO ($KERNEL_BRANCH @ ${KERNEL_COMMIT:0:12})"
echo "================================================================="

# 1. User & Architecture checks
if [ "$(id -u)" -eq 0 ]; then
    echo "❌ Do not run this script directly as root (sudo bash ...)."
    echo "   Run as a normal user: bash scripts/setup_linux_env.sh"
    exit 1
fi

ARCH_HOST="$(uname -m)"
if [ "$ARCH_HOST" != "x86_64" ]; then
    echo "❌ Unsupported host architecture '$ARCH_HOST' (requires x86_64)."
    exit 1
fi

# 2. Distro check (Ubuntu / Debian)
if [ ! -r /etc/os-release ]; then
    echo "❌ Cannot read /etc/os-release."
    exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
echo "--> OS detected: ${PRETTY_NAME:-Unknown} (${ARCH_HOST})"
case "${ID:-}" in
    ubuntu|debian|linuxmint|pop|neon|zorin|elementary) ;;
    *)
        if [[ "${ID_LIKE:-}" != *debian* && "${ID_LIKE:-}" != *ubuntu* ]]; then
            echo "⚠️  This script targets Ubuntu/Debian (detected ID=${ID:-unknown})."
            echo "   Install Clang 20 / LLD 20 manually, then re-run with SKIP_APT=1."
            if [ "$SKIP_APT" != "1" ]; then
                exit 1
            fi
        fi
        ;;
esac

# 3. Case-sensitive filesystem check
mkdir -p "$WORKSPACE"
CASE_TMP="$(mktemp -d "$WORKSPACE/.casecheck.XXXXXX")"
touch "$CASE_TMP/testfile"
if [ -e "$CASE_TMP/TESTFILE" ]; then
    rm -rf "$CASE_TMP"
    echo "❌ FILESYSTEM ERROR: $WORKSPACE is on a case-insensitive filesystem (NTFS/FAT32)."
    echo "   Use a native Linux filesystem (ext4 / btrfs / xfs), e.g.:"
    echo "   WORKSPACE=\$HOME/kernel_workspace bash scripts/setup_linux_env.sh"
    exit 1
fi
rm -rf "$CASE_TMP"
echo "    [OK] Case-sensitive Linux filesystem verified at $WORKSPACE"

# 4. Install host build dependencies + LLVM/Clang 20 + LLD 20
if [ "$SKIP_APT" != "1" ]; then
    echo "--> 1. Installing kernel build host packages..."
    sudo apt-get update
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
        ca-certificates curl wget gnupg lsb-release \
        git python3 build-essential bc bison flex \
        libssl-dev libelf-dev dwarves \
        gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
        zip unzip ccache patch zstd libncurses-dev xz-utils kmod cpio

    if apt-cache show android-sdk-platform-tools >/dev/null 2>&1; then
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y android-sdk-platform-tools || true
    fi

    echo "--> 2. Installing LLVM / Clang 20 + LLD 20..."
    if [ -x /usr/lib/llvm-20/bin/clang ] && [ -x /usr/lib/llvm-20/bin/ld.lld ]; then
        echo "    [OK] Clang 20 already installed at /usr/lib/llvm-20/bin"
    else
        if apt-cache show clang-20 >/dev/null 2>&1 && apt-cache show lld-20 >/dev/null 2>&1; then
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y clang-20 lld-20 llvm-20
        else
            CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME:-$(lsb_release -cs)}}"
            echo "    Adding official apt.llvm.org repository for '${CODENAME}'..."
            sudo install -d -m 0755 /usr/share/keyrings
            curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key \
                | sudo gpg --dearmor --yes -o /usr/share/keyrings/llvm-archive-keyring.gpg
            echo "deb [signed-by=/usr/share/keyrings/llvm-archive-keyring.gpg] http://apt.llvm.org/${CODENAME}/ llvm-toolchain-${CODENAME}-20 main" \
                | sudo tee /etc/apt/sources.list.d/llvm-20.list >/dev/null
            sudo apt-get update
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y clang-20 lld-20 llvm-20
        fi
    fi
else
    echo "--> [SKIP_APT=1] Skipping APT package installation."
fi

if [ ! -x /usr/lib/llvm-20/bin/clang ] || [ ! -x /usr/lib/llvm-20/bin/ld.lld ]; then
    echo "❌ ERROR: /usr/lib/llvm-20/bin/clang or ld.lld not found!"
    exit 1
fi
CLANG_VER="$(/usr/lib/llvm-20/bin/clang --version | head -n 1)"
echo "    [OK] Toolchain: $CLANG_VER"
if ! echo "$CLANG_VER" | grep -qE 'version 20\.'; then
    echo "❌ ERROR: Clang 20.x is required (detected: $CLANG_VER)"
    exit 1
fi

# 5. USB udev rules for Realme / OPPO / Qualcomm (fastboot & adb without sudo)
if [ "$SKIP_UDEV" != "1" ] && [ -d /etc/udev/rules.d ]; then
    echo "--> 3. Installing USB udev rules for Realme / OPPO / Qualcomm..."
    sudo tee /etc/udev/rules.d/51-android-realme.rules >/dev/null <<'EOF'
# Realme / OPPO / OnePlus (22d9), Google Fastboot (18d1), Qualcomm (05c6)
SUBSYSTEM=="usb", ATTR{idVendor}=="22d9", MODE="0666", GROUP="plugdev", TAG+="uaccess"
SUBSYSTEM=="usb", ATTR{idVendor}=="18d1", MODE="0666", GROUP="plugdev", TAG+="uaccess"
SUBSYSTEM=="usb", ATTR{idVendor}=="05c6", MODE="0666", GROUP="plugdev", TAG+="uaccess"
EOF
    sudo udevadm control --reload-rules >/dev/null 2>&1 || true
    sudo udevadm trigger >/dev/null 2>&1 || true
    echo "    [OK] Installed /etc/udev/rules.d/51-android-realme.rules"
fi

# 6. Stage SnowKernel assets into WORKSPACE
echo "--> 4. Staging SnowKernel build assets into $WORKSPACE..."
mkdir -p "$WORKSPACE/kernel_platform" "$WORKSPACE/stock" "$WORKSPACE/output"

if [ -d "$REPO_ROOT/patches/cctv18_patches" ]; then
    rm -rf "$WORKSPACE/cctv18_patches"
    cp -a "$REPO_ROOT/patches/cctv18_patches" "$WORKSPACE/cctv18_patches"
    echo "    [OK] Staged $WORKSPACE/cctv18_patches"
fi

if [ -d "$REPO_ROOT/AnyKernel3" ]; then
    rm -rf "$WORKSPACE/AnyKernel3"
    cp -a "$REPO_ROOT/AnyKernel3" "$WORKSPACE/AnyKernel3"
    echo "    [OK] Staged $WORKSPACE/AnyKernel3"
fi

if [ -f "$REPO_ROOT/tools/magiskboot" ]; then
    install -m 0755 "$REPO_ROOT/tools/magiskboot" "$WORKSPACE/magiskboot"
    echo "    [OK] Staged $WORKSPACE/magiskboot"
fi

if [ -f "$REPO_ROOT/scripts/build_sukisu_nova_pro_clang20.sh" ]; then
    install -m 0755 "$REPO_ROOT/scripts/build_sukisu_nova_pro_clang20.sh" "$WORKSPACE/build_sukisu_nova_pro_clang20.sh"
    sed -i 's/\r$//' "$WORKSPACE/build_sukisu_nova_pro_clang20.sh"
    echo "    [OK] Staged $WORKSPACE/build_sukisu_nova_pro_clang20.sh"
fi

if [ -f "$REPO_ROOT/AGENTS.md" ]; then
    install -m 0644 "$REPO_ROOT/AGENTS.md" "$WORKSPACE/AGENTS.md"
fi
if [ -d "$REPO_ROOT/.agents/skills" ]; then
    mkdir -p "$WORKSPACE/.agents/skills"
    cp -a "$REPO_ROOT/.agents/skills/." "$WORKSPACE/.agents/skills/"
fi

# 7. Clone patch repositories & SM8650 kernel source
if [ "$SKIP_CLONE" != "1" ]; then
    echo "--> 5. Cloning patch repositories (susfs4oki & bouteille_patches)..."
    if [ ! -d "$WORKSPACE/susfs4oki/.git" ]; then
        git clone --branch oki-android14-6.1 https://github.com/cctv18/susfs4oki.git "$WORKSPACE/susfs4oki"
    fi
    if [ ! -d "$WORKSPACE/bouteille_patches/.git" ]; then
        git clone --depth 1 https://github.com/Bouteillepleine/kernel_patches.git "$WORKSPACE/bouteille_patches"
    fi

    echo "--> 6. Cloning SM8650 kernel source into $COMMON..."
    if [ -d "$COMMON/.git" ] && git -C "$COMMON" cat-file -e "${KERNEL_COMMIT}^{commit}" 2>/dev/null; then
        echo "    [OK] Kernel tree already contains commit ${KERNEL_COMMIT:0:12}"
    else
        rm -rf "$COMMON"
        git clone --branch "$KERNEL_BRANCH" --single-branch --depth 50 "$KERNEL_REPO" "$COMMON"
        if ! git -C "$COMMON" cat-file -e "${KERNEL_COMMIT}^{commit}" 2>/dev/null; then
            git -C "$COMMON" fetch --depth 1 origin "$KERNEL_COMMIT" \
                || git -C "$COMMON" fetch --unshallow origin "$KERNEL_BRANCH"
        fi
    fi
    git -C "$COMMON" checkout --detach "$KERNEL_COMMIT"
    echo "    [OK] Kernel common pinned at $(git -C "$COMMON" rev-parse --short HEAD)"
else
    echo "--> [SKIP_CLONE=1] Skipping Git repository cloning."
fi

# 8. Configure ccache
if command -v ccache >/dev/null 2>&1; then
    ccache -M "$CCACHE_MAX_SIZE" >/dev/null
    echo "--> 7. Configured ccache (${CCACHE_MAX_SIZE}) at ${CCACHE_DIR:-$HOME/.cache/ccache}"
fi

# 9. Final Verification
echo "--> 8. Verifying workspace readiness..."
MISSING=0
for tool in aarch64-linux-gnu-gcc pahole python3 patch git curl zip bc bison flex ccache; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "    ❌ Missing host tool: $tool"
        MISSING=1
    fi
done
for req in \
    "$WORKSPACE/build_sukisu_nova_pro_clang20.sh" \
    "$WORKSPACE/cctv18_patches/zram_patch/lz4armv8.S" \
    "$WORKSPACE/AnyKernel3/anykernel.sh" \
    "$WORKSPACE/magiskboot"
do
    if [ ! -e "$req" ]; then
        echo "    ❌ Missing asset: $req"
        MISSING=1
    fi
done
if [ "$SKIP_CLONE" != "1" ] && ! git -C "$COMMON" cat-file -e "${KERNEL_COMMIT}^{commit}" 2>/dev/null; then
    echo "    ❌ Missing kernel commit ${KERNEL_COMMIT:0:12} at $COMMON"
    MISSING=1
fi

if [ "$MISSING" -ne 0 ]; then
    echo "❌ Environment setup incomplete. See missing items above."
    exit 1
fi

echo "================================================================="
echo "🎉 SNOWKERNEL LINUX ENVIRONMENT READY!"
echo "   Workspace : $WORKSPACE"
echo "   Output Dir: $WORKSPACE/output"
if [ -f "$WORKSPACE/stock/boot_stock_510.img" ]; then
    echo "   Stock Boot: $WORKSPACE/stock/boot_stock_510.img [FOUND]"
    echo ""
    echo "👉 Build Fastboot boot.img + AnyKernel3 zip:"
    echo "   bash \"$WORKSPACE/build_sukisu_nova_pro_clang20.sh\""
else
    echo "   Stock Boot: $WORKSPACE/stock/boot_stock_510.img [NOT PROVIDED YET]"
    echo ""
    echo "👉 Option A — Build AnyKernel3 flashable zip right now (no stock boot.img needed):"
    echo "   ANYKERNEL_ONLY=1 bash \"$WORKSPACE/build_sukisu_nova_pro_clang20.sh\""
    echo ""
    echo "👉 Option B — Copy your stock ColorOS 16.0.10.510 boot.img to:"
    echo "   $WORKSPACE/stock/boot_stock_510.img"
    echo "   Then build both Fastboot boot.img + AnyKernel3 zip:"
    echo "   bash \"$WORKSPACE/build_sukisu_nova_pro_clang20.sh\""
fi
echo "================================================================="
