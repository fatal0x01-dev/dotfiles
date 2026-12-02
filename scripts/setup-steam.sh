
#!/usr/bin/env bash

set -Eeuo pipefail

# ==========================================
# Steam + Proton installation
# Arch Linux / Hyprland / NVIDIA
#
# Target hardware:
# GTX 1080 Ti
# NVIDIA 580xx drivers
#
# Existing NVIDIA drivers are preserved.
# ==========================================

CYAN='\033[0;36m'
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
RESET='\033[0m'

log()  { echo -e "${CYAN}[*]${RESET} $*"; }
ok()   { echo -e "${GREEN}[+]${RESET} $*"; }
warn() { echo -e "${YELLOW}[!]${RESET} $*"; }
die()  { echo -e "${RED}[-]${RESET} $*" >&2; exit 1; }

# ------------------------------------------
# 1. Basic checks
# ------------------------------------------

[[ $EUID -ne 0 ]] || die "Run as normal user, not root."

[[ "$(uname -m)" == "x86_64" ]] ||
    die "64-bit Arch Linux required."

command -v pacman >/dev/null ||
    die "pacman not found."

command -v nvidia-smi >/dev/null ||
    die "NVIDIA driver not detected."

log "Detecting NVIDIA GPU..."

nvidia-smi || die "NVIDIA driver is not responding."

DRIVER_VERSION="$(
    nvidia-smi --query-gpu=driver_version \
    --format=csv,noheader | head -n1 | tr -d ' '
)"

# ------------------------------------------
# 2. Detect installed NVIDIA packages
# ------------------------------------------

log "Detecting installed NVIDIA package branch..."

mapfile -t GPU_PACKAGES < <(
    pacman -Qq |
    grep -E '^(nvidia-utils|nvidia-[0-9]+xx-utils)$' || true
)

[[ ${#GPU_PACKAGES[@]} -eq 1 ]] ||
    die "Could not identify exactly one NVIDIA userspace package."

GPU_PACKAGE="${GPU_PACKAGES[0]}"
LIB32_PACKAGE="lib32-${GPU_PACKAGE}"

if ! pacman -Q "$LIB32_PACKAGE" >/dev/null 2>&1; then
    die "Missing matching 32-bit NVIDIA package: $LIB32_PACKAGE. Install its matching driver branch before continuing."
fi

GPU_PACKAGE_VERSION="$(pacman -Q "$GPU_PACKAGE" | awk '{print $2}')"
LIB32_PACKAGE_VERSION="$(pacman -Q "$LIB32_PACKAGE" | awk '{print $2}')"

[[ "${GPU_PACKAGE_VERSION%%-*}" == "${LIB32_PACKAGE_VERSION%%-*}" ]] ||
    die "32-bit and 64-bit NVIDIA package versions do not match."

ok "NVIDIA driver: $DRIVER_VERSION"
ok "64-bit package: $GPU_PACKAGE"
ok "32-bit package: $LIB32_PACKAGE"

log "Existing NVIDIA packages will NOT be replaced."

# ------------------------------------------
# 3. Enable multilib if necessary
# ------------------------------------------

log "Checking multilib repository..."

multilib_enabled() {
    awk '
    /^[[:space:]]*\[multilib\][[:space:]]*$/ {
        active=1
        next
    }
    /^[[:space:]]*\[/ {
        active=0
    }
    active && /^[[:space:]]*Include[[:space:]]*=/ {
        found=1
    }
    END { exit !found }
    ' /etc/pacman.conf
}

if ! multilib_enabled; then
    log "Enabling multilib..."

    sudo sed -i \
        '/^[[:space:]]*#\[multilib\][[:space:]]*$/,/^[[:space:]]*#Include[[:space:]]*=/ s/^[[:space:]]*#//' \
        /etc/pacman.conf

    multilib_enabled ||
        die "Could not enable multilib. Check /etc/pacman.conf."
fi

ok "Multilib enabled."

# ------------------------------------------
# 4. Verify NVIDIA Vulkan providers
# ------------------------------------------

log "Checking Vulkan driver dependencies..."

MISSING_VULKAN="$(pacman -T vulkan-driver lib32-vulkan-driver 2>/dev/null || true)"

if [[ -n "$MISSING_VULKAN" ]]; then
    die "Missing NVIDIA Vulkan dependencies: $MISSING_VULKAN"
fi

ok "64-bit and 32-bit Vulkan drivers detected."

# ------------------------------------------
# 5. Update and install Steam
# ------------------------------------------

log "Synchronising Arch repositories..."

sudo pacman -Syu --needed --noconfirm \
    steam \
    vulkan-icd-loader \
    lib32-vulkan-icd-loader \
    vulkan-tools

# ------------------------------------------
# 6. Optional gaming utilities
# ------------------------------------------

log "Checking optional gaming packages..."

OPTIONAL_PACKAGES=(
    gamemode
    lib32-gamemode
    mangohud
    lib32-mangohud
)

AVAILABLE_PACKAGES=()

for pkg in "${OPTIONAL_PACKAGES[@]}"; do
    if pacman -Si "$pkg" >/dev/null 2>&1; then
        AVAILABLE_PACKAGES+=("$pkg")
    else
        warn "Skipping unavailable package: $pkg"
    fi
done

if [[ ${#AVAILABLE_PACKAGES[@]} -gt 0 ]]; then
    sudo pacman -S --needed --noconfirm \
        "${AVAILABLE_PACKAGES[@]}"
fi

# ------------------------------------------
# 7. Verify installation
# ------------------------------------------

log "Verifying Steam..."

pacman -Q steam >/dev/null ||
    die "Steam installation failed."

command -v steam >/dev/null ||
    die "Steam executable missing."

log "Verifying Vulkan..."

if ! vulkaninfo --summary; then
    warn "Vulkan verification failed. Inspect NVIDIA Vulkan configuration."
else
    ok "Vulkan operational."
fi

# ------------------------------------------
# 8. Final report
# ------------------------------------------

echo
echo "=========================================="
echo "       STEAM INSTALLATION COMPLETE"
echo "=========================================="

echo
echo "GPU:"
nvidia-smi --query-gpu=name,driver_version \
    --format=csv,noheader

echo
echo "NVIDIA packages:"
pacman -Q "$GPU_PACKAGE" "$LIB32_PACKAGE"

echo
echo "Steam:"
pacman -Q steam

echo
echo "Gaming components:"
pacman -Q vulkan-icd-loader lib32-vulkan-icd-loader

echo
echo "=========================================="
echo " Next: launch Steam with:"
echo
echo " steam -cef-disable-gpu"
echo
echo " Then enable Proton Experimental:"
echo " Steam > Settings > Compatibility"
echo "=========================================="

ok "All installation steps completed."
