#!/usr/bin/env bash
#
# setup-nvidia-pascal.sh — Full NVIDIA setup for Pascal GPUs (GTX 1080 Ti) on Arch Linux
#
# Context: as of the 590 driver branch, Arch's official nvidia/nvidia-dkms
# packages dropped support for Pascal (GTX 10-series) and Maxwell GPUs.
# This script installs the community-maintained legacy nvidia-580xx-dkms
# branch instead (last driver line that supports Pascal), sets up the
# bootloader/initramfs correctly for a systemd-boot UKI setup, and locks
# the official packages out of future upgrades.
#
# Assumes: systemd-boot with Unified Kernel Images (UKI) at
#          /boot/EFI/Linux/arch-linux.efi — confirmed setup for this host.
#          If you're on GRUB or a loose initramfs setup instead, the
#          mkinitcpio step still applies but adjust bootloader steps.
#
# Usage: run as your normal user (not root) — it sudos internally.
#   ./setup-nvidia-pascal.sh
#
set -euo pipefail

if [[ $EUID -eq 0 ]]; then
    echo "Run this as your normal user (not root/sudo) — it invokes sudo itself where needed." >&2
    exit 1
fi

echo "=========================================================="
echo " Step 1/8: Enable multilib repo (needed for lib32-* deps)"
echo "=========================================================="
if grep -q '^\[multilib\]' /etc/pacman.conf; then
    echo "    multilib already enabled."
else
    echo "    Enabling multilib in /etc/pacman.conf..."
    sudo sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' /etc/pacman.conf
    sudo pacman -Syu --noconfirm
fi

echo "=========================================================="
echo " Step 2/8: Install AUR helper (paru) if missing"
echo "=========================================================="
if command -v paru &>/dev/null; then
    AUR_HELPER="paru"
    echo "    paru already installed."
elif command -v yay &>/dev/null; then
    AUR_HELPER="yay"
    echo "    yay already installed."
else
    echo "    Installing paru..."
    sudo pacman -S --needed --noconfirm base-devel git
    BUILD_DIR="$(mktemp -d)"
    git clone https://aur.archlinux.org/paru.git "${BUILD_DIR}/paru"
    (cd "${BUILD_DIR}/paru" && makepkg -si --noconfirm)
    rm -rf "${BUILD_DIR}"
    AUR_HELPER="paru"
fi
echo "    Using AUR helper: ${AUR_HELPER}"

echo "=========================================================="
echo " Step 3/8: Remove unsupported official nvidia packages"
echo "=========================================================="
INSTALLED_NVIDIA=$(pacman -Qq | grep -E '^nvidia(-dkms|-utils|-settings)?$|^lib32-nvidia-utils$|^opencl-nvidia$|^libva-nvidia-driver$' || true)
if [[ -n "${INSTALLED_NVIDIA}" ]]; then
    echo "    Removing: ${INSTALLED_NVIDIA}"
    sudo pacman -Rdd --noconfirm ${INSTALLED_NVIDIA} || true
else
    echo "    None found — clean already."
fi

echo "=========================================================="
echo " Step 4/8: Install kernel headers (DKMS build dependency)"
echo "=========================================================="
sudo pacman -S --needed --noconfirm linux-headers

echo "=========================================================="
echo " Step 5/8: Install legacy 580xx driver stack from AUR"
echo "=========================================================="
${AUR_HELPER} -S --needed --noconfirm \
    nvidia-580xx-dkms \
    nvidia-580xx-utils \
    lib32-nvidia-580xx-utils \
    nvidia-580xx-settings \
    libva-nvidia-driver \
    opencl-nvidia

echo "=========================================================="
echo " Step 6/8: Blacklist nouveau + configure KMS"
echo "=========================================================="
cat | sudo tee /etc/modprobe.d/blacklist-nouveau.conf > /dev/null <<'EOF'
blacklist nouveau
options nouveau modeset=0
EOF

sudo mkdir -p /etc/modprobe.d
cat | sudo tee /etc/modprobe.d/nvidia.conf > /dev/null <<'EOF'
options nvidia_drm modeset=1 fbdev=1
EOF

MKINITCPIO_CONF="/etc/mkinitcpio.conf"
if ! grep -qE '^MODULES=.*nvidia' "${MKINITCPIO_CONF}"; then
    sudo sed -i 's/^MODULES=(\(.*\))/MODULES=(\1 nvidia nvidia_modeset nvidia_uvm nvidia_drm)/' "${MKINITCPIO_CONF}"
    sudo sed -i 's/MODULES=( /MODULES=(/' "${MKINITCPIO_CONF}"
fi

echo "=========================================================="
echo " Step 7/8: Rebuild initramfs / Unified Kernel Image"
echo "=========================================================="
sudo mkinitcpio -P

echo "=========================================================="
echo " Step 8/8: Lock nvidia packages against future upgrades"
echo "=========================================================="
if ! grep -q '^IgnorePkg.*nvidia' /etc/pacman.conf; then
    if grep -q '^IgnorePkg' /etc/pacman.conf; then
        sudo sed -i '/^IgnorePkg/ s/$/ nvidia nvidia-dkms nvidia-open nvidia-open-dkms/' /etc/pacman.conf
    else
        sudo sed -i '/^\[options\]/a IgnorePkg = nvidia nvidia-dkms nvidia-open nvidia-open-dkms' /etc/pacman.conf
    fi
    echo "    Added IgnorePkg entry to /etc/pacman.conf."
else
    echo "    IgnorePkg already covers nvidia packages."
fi

dkms status | grep 580xx || echo "WARNING: dkms status doesn't show a 580xx module — check build output above." >&2

echo ""
echo "=========================================================="
echo " Driver installation complete."
echo ""
echo " Reboot now:  sudo reboot"
echo ""
echo " After reboot, verify with:"
echo "   nvidia-smi"
echo "   dkms status"
echo ""
echo " REMINDER — Hyprland users: ensure ~/.config/hypr/hyprland.conf"
echo " contains (needed for correct Wayland behavior on NVIDIA):"
echo "   env = LIBVA_DRIVER_NAME,nvidia"
echo "   env = __GLX_VENDOR_LIBRARY_NAME,nvidia"
echo "   env = GBM_BACKEND,nvidia-drm"
echo "   env = WLR_NO_HARDWARE_CURSORS,1"
echo ""
echo " NOTE: nvidia-580xx-dkms is a community AUR package, not official."
echo " Keep it updated via your AUR helper (${AUR_HELPER} -Syu) — it will"
echo " NOT be touched by a plain 'sudo pacman -Syu' since it's now in"
echo " IgnorePkg and came from the AUR."
echo "=========================================================="
