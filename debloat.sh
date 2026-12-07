#!/usr/bin/env bash
set -euo pipefail

# ANSI Color Definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# Helper Functions for Colored Output
step()    { echo -e "\n${BOLD}${BLUE}==>${NC} ${BOLD}${CYAN}$1${NC}"; }
info()    { echo -e "  ${GREEN}✔${NC} $1"; }
warn()    { echo -e "  ${YELLOW}⚠${NC} $1"; }
error()   { echo -e "${BOLD}${RED}✖ Error:${NC} $1" >&2; }

if [[ $EUID -ne 0 ]]; then
    error "Run with ${BOLD}sudo -E bash${NC} so \$HOME points to your user directory."
    exit 1
fi

if [[ "${HOME%/}" == "/root" ]]; then
    error "\$HOME is set to ${BOLD}/root${NC}. Run as a regular user with ${BOLD}sudo -E bash${NC} (not plain sudo or root login)."
    exit 1
fi

TARGET_USER="${SUDO_USER:-root}"

# Confirmation Prompt (reads from /dev/tty so curl | sudo -E bash works)
echo -e "${BOLD}${YELLOW}======================================================${NC}"
echo -e "${BOLD}${YELLOW}  WARNING: Instabox Omarchy Debloat & Cleanup${NC}"
echo -e "${BOLD}${YELLOW}======================================================${NC}"
echo -e "  This script will:"
echo -e "  • Remove all GUI, Hyprland, Omarchy, and unused packages"
echo -e "  • Keep only core CLI tools, SSH, Docker, and ext4 utilities"
echo -e "  • Wipe desktop configs, rice, and unused folders in ${BOLD}${HOME}${NC}"
echo -e "  • Upgrade the system (${BOLD}pacman -Syu${NC}) and enable ${BOLD}sshd${NC} & ${BOLD}docker${NC}"
echo ""
read -r -p "$(echo -e "${BOLD}${CYAN}Do you want to continue? [y/N]: ${NC}")" CONFIRM </dev/tty
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo -e "\n${YELLOW}Aborted by user. No changes were made.${NC}"
    exit 0
fi

step "[1/7] Stopping desktop and non-essential services..."
SERVICES_TO_STOP=(
    sddm
    bluetooth
    cups
    avahi-daemon
    power-profiles-daemon
)
for svc in "${SERVICES_TO_STOP[@]}"; do
    systemctl stop "$svc" 2>/dev/null || true
    systemctl disable "$svc" 2>/dev/null || true
done
info "Desktop and peripheral services stopped & disabled."

step "[2/7] Marking all installed packages as dependencies..."
pacman -D --asdeps $(pacman -Qeq) >/dev/null
info "All existing explicit packages marked as dependencies."

step "[3/7] Whitelisting minimal core, ext4, SSH, and Docker packages..."
KEEP_EXPLICIT=(
    # Core Arch & CLI Utilities
    base
    archlinux-keyring
    sudo
    vim
    git
    curl
    wget
    rsync
    tmux
    btop
    fastfetch
    jq
    unzip
    zip
    tar
    less
    which
    bash-completion
    ca-certificates

    # Filesystem (ext4 only - snapper/btrfs excluded)
    e2fsprogs

    # Networking & Firewall (NetworkManager excluded - Instabox uses systemd-networkd)
    iproute2
    iputils
    openssh
    ufw
    ufw-docker
    iptables

    # Docker Stack
    docker
    docker-compose
    docker-buildx
)

# Keep bootloader packages only if /boot actually contains files
if [[ -n "$(ls -A /boot 2>/dev/null)" ]]; then
    KEEP_EXPLICIT+=(
        limine
        limine-mkinitcpio-hook
        mkinitcpio
        dosfstools
        efibootmgr
    )
    info "/boot is non-empty; preserving bootloader packages."
else
    warn "/boot is empty (hypervisor direct-boot); bootloader packages will be removed."
fi

INSTALLED_KEEP=()
for pkg in "${KEEP_EXPLICIT[@]}"; do
    if pacman -Qq "$pkg" &>/dev/null; then
        INSTALLED_KEEP+=("$pkg")
    fi
done
pacman -D --asexplicit "${INSTALLED_KEEP[@]}" >/dev/null
info "Whitelisted ${BOLD}${#INSTALLED_KEEP[@]}${NC} core packages."

step "[4/7] Removing Omarchy packages and all desktop/GUI/compiler/btrfs orphans..."
OMARCHY_PKGS=$(pacman -Qq | grep -i omarchy || true)
if [[ -n "$OMARCHY_PKGS" ]]; then
    pacman -Rdd --noconfirm $OMARCHY_PKGS 2>/dev/null || true
    info "Force-removed Omarchy packages."
fi

# Drop the Omarchy repo before any later -Sy/-Syu, or it re-syncs from pkgs.omarchy.org.
sed -i '/^\[omarchy\]$/,+1d' /etc/pacman.conf
rm -f /var/lib/pacman/sync/omarchy.db
info "Removed Omarchy pacman repository."

# Purge with -Qdtt, not -Qdt: -Qdt keeps packages that are only *optionally* required,
# which leaves base-devel and its whole toolchain (gcc, binutils, make, autoconf,
# automake, fakeroot, pkgconf, bison, flex...) installed as dead weight.
while [[ -n $(pacman -Qdttq) ]]; do
    pacman -Rns --noconfirm $(pacman -Qdttq) 2>/dev/null || break
done
info "All orphaned and optionally-required dependencies purged."

# The Omarchy template enables a desktop session unit; with Hyprland gone it fails at boot.
systemctl disable instabox-omarchy-session.service 2>/dev/null || true
rm -f /etc/systemd/system/multi-user.target.wants/instabox-omarchy-session.service \
      /etc/systemd/system/instabox-omarchy-session.service
info "Disabled the Omarchy desktop session unit."

step "[5/7] Wiping Omarchy rice, home bloat, and restoring clean Arch configs..."
if [[ -d "$HOME" ]]; then
    # Remove unused home directories, AI agent folders, and X11 dotfiles (keeps AGENTS.md, MACHINE.md, README.md, .ssh, .bash*)
    rm -rf "$HOME/"{.agents,.claude,.codex,.gemini,.hermes,.pi,.XCompose,Documents,Downloads,Music,Pictures,Projects,Videos,Work}

    # Clean ~/.config (keeps btop, git, systemd, tmux)
    rm -rf "$HOME/.config/"{alacritty,autostart,BraveSoftware,chromium,dconf,fastfetch,fcitx,fcitx5,foot,ghostty,google-chrome,google-chrome-beta,google-chrome-unstable,gtk-3.0,herdr,hypr,hyprland-preview-share-picker,ibus,imv,kitty,lazygit,microsoft-edge,microsoft-edge-dev,nvim,obsidian,omarchy,opencode,pulse,superwhisper,wireplumber,xdg-desktop-portal}
    rm -f "$HOME/.config/"{chromium-flags.conf,hyprland-mimeapps.list,mimeapps.list,starship.toml,user-dirs.dirs}

    # Clean ~/.local and ~/.cache
    rm -rf "$HOME/.local/share/"{omarchy,applications,icons,themes,fonts,hyprland,webkitgtk,flatpak,Trash,nvim,superwhisper,gvfs-metadata,mise}
    rm -rf "$HOME/.local/state/"{omarchy,herdr,superwhisper} "$HOME/.local/bin"
    rm -rf "$HOME/.cache/"*

    # Reset .bash_profile and .bashrc with a blue user@host, green path prompt
    rm -f "$HOME/.bashrc.omarchy.bak"
    cat << 'BASHPROFILE' > "$HOME/.bash_profile"
# ~/.bash_profile
[[ -f ~/.bashrc ]] && . ~/.bashrc
BASHPROFILE

    cat << 'BASHRC' > "$HOME/.bashrc"
# If not running interactively, don't do anything
[[ $- != *i* ]] && return

unset PROMPT_COMMAND
alias ls='ls --color=auto'
alias grep='grep --color=auto'

# Blue user@host, green path: user@host ~ $
# \x1B is not a PS1 escape (bash prints it literally); \e is, and \[...\] keeps
# readline from miscounting the invisible escape bytes.
PS1='\[\e[34m\]\u@\h\[\e[39m\] \[\e[32m\]\w\[\e[39m\] \$ '
BASHRC
    chown "$TARGET_USER":"$TARGET_USER" "$HOME/.bashrc" "$HOME/.bash_profile"
    info "Cleaned ${BOLD}$HOME${NC} and applied the blue/green prompt."
else
    warn "Directory $HOME not found; skipping user home cleanup."
fi

# Strip global Omarchy/starship/mise shell hooks from /etc
rm -f /etc/profile.d/*omarchy* /etc/profile.d/*mise* /etc/profile.d/*starship*
sed -i '/omarchy\|starship\|mise/d' /etc/profile /etc/bash.bashrc 2>/dev/null || true
rm -rf /usr/share/omarchy /etc/skel/.config /etc/skel/.local /etc/xdg/fastfetch /usr/share/fastfetch/presets/omarchy*

# Omarchy template files outside /usr/share: PAM stack, chromium policy, preboot hook,
# and the /usr/local scripts behind the session unit.
rm -f /etc/pam.d/omarchy-lock-password \
      /etc/chromium/policies/managed/omarchy.json \
      /etc/instabox/preboot.d/50-omarchy \
      /etc/ssh/ssh_config.d/20-omarchy-keepalive.conf \
      /etc/systemd/system/instabox-ssh-hostkeys.service.d/omarchy.conf \
      /usr/local/sbin/instabox-omarchy-session \
      /usr/local/sbin/instabox-ssh-hostkeys-omarchy
rmdir /etc/chromium/policies/managed /etc/chromium/policies /etc/chromium 2>/dev/null || true

# The Omarchy image downloads Node into /var/lib for provisioning; nothing needs it now.
rm -rf /var/lib/omarchy
info "Removed Omarchy template leftovers (PAM, chromium policy, preboot hook, /usr/local scripts)."

step "[6/7] Updating Arch keyring and upgrading remaining packages (pacman -Syu)..."
pacman -Sy --noconfirm archlinux-keyring
pacman -Syu --noconfirm

# Trim after the upgrade: -Syu rewrites man/doc/locale files for every upgraded package,
# so trimming before it would leave them behind.
# man-db itself is gone after the -Qdtt purge, so no man pages are reachable anyway.
find /usr/share/locale -mindepth 1 -maxdepth 1 ! -name 'en*' ! -name 'C*' -exec rm -rf {} + 2>/dev/null || true
rm -rf /usr/share/man /usr/share/info /usr/share/doc /usr/share/help
info "Trimmed locales (kept en/C), man, info, doc, and help pages."

# Re-assert stock Arch Linux /etc/os-release after 'filesystem' package upgrade
rm -f /etc/os-release /usr/lib/os-release
cat << 'OSREL' > /usr/lib/os-release
NAME="Arch Linux"
PRETTY_NAME="Arch Linux"
ID=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;23;147;209"
HOME_URL="https://archlinux.org/"
DOCUMENTATION_URL="https://wiki.archlinux.org/"
SUPPORT_URL="https://bbs.archlinux.org/"
BUG_REPORT_URL="https://gitlab.archlinux.org/groups/archlinux/-/issues"
LOGO=archlinux-logo
OSREL
ln -sf /usr/lib/os-release /etc/os-release
info "System upgraded and stock Arch Linux /etc/os-release verified."

step "[7/7] Enabling headless services and clearing pacman cache..."
systemctl set-default multi-user.target >/dev/null
systemctl enable --now sshd >/dev/null
systemctl enable --now docker >/dev/null
info "Enabled multi-user.target, sshd, and docker."

# Without this only root can use Docker: the socket is root:docker 0660 and the
# image never adds the login user to the docker group.
usermod -aG docker "$TARGET_USER"
info "Added ${BOLD}$TARGET_USER${NC} to the ${BOLD}docker${NC} group."

# pacman 7.1.0's -Scc --noconfirm answers only the second prompt ("remove unused
# repositories") and leaves the first ("remove ALL files from cache?") unanswered,
# so the package cache survives. Pipe explicit y answers instead.
yes | pacman -Scc >/dev/null 2>&1 || true
info "Cleared pacman package cache."

PKG_COUNT=$(pacman -Q | wc -l)
DISK_USED=$(df -h / | awk 'NR==2 {print $3 " / " $2 " (" $5 ")"}')

echo -e "\n${BOLD}${GREEN}======================================================${NC}"
echo -e "${BOLD}${GREEN}  All done! Instabox Omarchy debloat complete.${NC}"
echo -e "  ${CYAN}Packages remaining:${NC} ${BOLD}${PKG_COUNT}${NC}"
echo -e "  ${CYAN}Root disk usage:${NC}    ${BOLD}${DISK_USED}${NC}"
echo -e "  ${YELLOW}Next step:${NC}          Restart the terminal (${BOLD}↻${NC}) and run ${BOLD}sudo reboot${NC}"
echo -e "${BOLD}${GREEN}======================================================${NC}"
