
#!/usr/bin/env bash
set -Eeuo pipefail

# ==========================================
# QEMU / KVM FULL INSTALLATION - ARCH LINUX
# ==========================================

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
RESET='\033[0m'

info()    { echo -e "${CYAN}[+] $*${RESET}"; }
success() { echo -e "${GREEN}[OK] $*${RESET}"; }
warn()    { echo -e "${RED}[!] $*${RESET}"; }

# Root / sudo handling
if [[ $EUID -eq 0 ]]; then
    SUDO=()
else
    command -v sudo >/dev/null || {
        echo "sudo is required."
        exit 1
    }
    SUDO=(sudo)
fi

# Check distribution
if ! command -v pacman >/dev/null; then
    echo "This script requires Arch Linux."
    exit 1
fi

if [[ $(uname -m) != x86_64 ]]; then
    echo "This package configuration targets x86_64."
    exit 1
fi

# ==========================================
# PACKAGE DEFINITIONS
# ==========================================

PACKAGES=(
    # QEMU full emulator
    qemu-full
    qemu-guest-agent

    # Virtualisation management
    libvirt
    virt-manager
    virt-viewer
    virt-install

    # UEFI / firmware / TPM
    edk2-ovmf
    swtpm

    # Networking
    iproute2
    dnsmasq
    iptables-nft
    ebtables
    openbsd-netcat
    vde2

    # Storage / filesystem tools
    guestfs-tools
    virtiofsd
    libosinfo
)

# ==========================================
# HARDWARE CHECK
# ==========================================

info "Checking CPU virtualisation support..."

if grep -q vmx /proc/cpuinfo; then
    info "Intel VT-x detected."
    "${SUDO[@]}" modprobe kvm-intel || warn "Could not load kvm-intel."
elif grep -q svm /proc/cpuinfo; then
    info "AMD-V detected."
    "${SUDO[@]}" modprobe kvm-amd || warn "Could not load kvm-amd."
else
    warn "No VT-x / AMD-V detected. Check BIOS settings."
fi

# ==========================================
# INSTALLATION
# ==========================================

info "Updating system and installing QEMU packages..."

"${SUDO[@]}" pacman -Syu --needed "${PACKAGES[@]}"

# ==========================================
# LIBVIRT SERVICE
# ==========================================

info "Enabling libvirt..."

"${SUDO[@]}" systemctl enable --now libvirtd.service

# ==========================================
# DEFAULT NETWORK
# ==========================================

info "Checking libvirt default network..."

if "${SUDO[@]}" virsh -c qemu:///system net-info default >/dev/null 2>&1; then

    if ! "${SUDO[@]}" virsh -c qemu:///system net-info default |
        grep -q 'Active:.*yes'; then

        "${SUDO[@]}" virsh -c qemu:///system net-start default ||
            warn "Could not start default network."
    fi

    "${SUDO[@]}" virsh -c qemu:///system net-autostart default ||
        warn "Could not enable default network autostart."

else
    warn "Default libvirt network is not defined."
    warn "You can configure it through virt-manager."
fi

# ==========================================
# KVM VERIFICATION
# ==========================================

echo
info "Verifying installation..."

if [[ -e /dev/kvm ]]; then
    success "/dev/kvm available."
else
    warn "/dev/kvm missing. Check hardware virtualisation and kernel modules."
fi

echo
qemu-system-x86_64 --version || true
echo
virsh --version || true

# ==========================================
# SUMMARY
# ==========================================

echo
success "QEMU installation completed."

echo
echo "Installed components:"
echo "  QEMU       : Full emulator suite"
echo "  KVM        : Hardware acceleration"
echo "  Libvirt    : VM management backend"
echo "  Virt-Manager: GUI management"
echo "  OVMF       : UEFI firmware"
echo "  TPM        : Software TPM 2.0"
echo "  Networking : NAT / bridge utilities"
echo "  SPICE      : Remote display support"
echo "  Guestfs    : Virtual disk management"

echo
info "Useful commands:"
echo "  virt-manager"
echo "  virsh list --all"
echo "  virsh net-list --all"
echo "  qemu-system-x86_64 --version"

echo
warn "Log out and back in if you change user group permissions."
