#!/usr/bin/env bash
################################################################
### 📜 Debian / Ubuntu APT Package Install & Update Script
################################################################
### Installs listed packages on Debian-based systems via apt-get
### Handles package alternatives (e.g., eza/exa, fastfetch/neofetch)
################################################################

PURPLE='\033[0;35m'
YELLOW='\033[0;93m'
CYAN_B='\033[1;96m'
LIGHT='\x1b[2m'
RESET='\033[0m'

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ ! -r "$SCRIPT_DIR/apps-common.sh" ]]; then
    SCRIPT_DIR="$HOME/.local/bin"
fi
if ! source "$SCRIPT_DIR/apps-common.sh"; then
    exit 1
fi

AUTO_YES=0
if [[ " $* " == *" --auto-yes "* ]]; then
    AUTO_YES=1
fi

echo -e "${PURPLE}Starting Debian/Ubuntu package install & update script${RESET}"
echo -e "${YELLOW}Before proceeding, ensure you are happy with the packages listed in ${0##*/}${RESET}\n"

if ! command -v apt &>/dev/null; then
    echo -e "${YELLOW}apt package manager non-existent on this system. Exiting.${RESET}"
    exit 1
fi

if [[ "$EUID" -ne 0 ]]; then
    if ! command -v sudo &>/dev/null; then
        echo -e "${YELLOW}sudo is not installed. Run this script as root, or install sudo first.${RESET}"
        exit 1
    fi
    echo -e "${PURPLE}Elevated permissions are required to install packages.${RESET}"
    echo -e "${CYAN_B}Please enter your password...${RESET}"
    if ! sudo -v; then
        echo -e "${YELLOW}Exiting, as sudo authentication failed.${RESET}"
        exit 1
    fi
fi

run_privileged() {
    if [[ "$EUID" -eq 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}

ensure_spotify_apt_key() {
    local key_file key_url="https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.gpg"
    if ! grep -Rqs 'repository.spotify.com' /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null; then
        return 0
    fi

    key_file="$(mktemp)"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$key_url" -o "$key_file"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$key_file" "$key_url"
    else
        rm -f "$key_file"
        echo -e "${YELLOW}Cannot update Spotify's apt key: curl or wget is required.${RESET}"
        return 1
    fi
    if ! command -v gpg >/dev/null 2>&1; then
        rm -f "$key_file"
        echo -e "${YELLOW}Cannot update Spotify's apt key: gpg is required.${RESET}"
        return 1
    fi

    if ! gpg --show-keys --with-colons "$key_file" 2>/dev/null \
        | awk -F: '$1 == "fpr" && substr($10, length($10) - 15) == "5384CE82BA52C83A" { found = 1 } END { exit !found }'; then
        rm -f "$key_file"
        echo -e "${YELLOW}Spotify's downloaded apt key did not match the expected key ID.${RESET}"
        return 1
    fi

    if ! gpg --dearmor --yes --output "$key_file.gpg" "$key_file" \
        || ! run_privileged install -m 0644 "$key_file.gpg" /etc/apt/trusted.gpg.d/spotify.gpg; then
        rm -f "$key_file" "$key_file.gpg"
        return 1
    fi
    rm -f "$key_file" "$key_file.gpg"
}

ensure_spotify_apt_key || echo -e "${YELLOW}[Warning] Could not refresh Spotify's apt key; continuing.${RESET}"

apt_package_available() {
    apt-cache show "$1" 2>/dev/null \
        | awk -v package="$1" '$1 == "Package:" && $2 == package { found = 1 } END { exit !found }'
}

apt_app_installed() {
    if command -v "$1" &>/dev/null || flatpak_app_installed "$1"; then
        APP_INSTALLED_NAME="$1"
        return 0
    fi
    return 1
}

apt_install_app() {
    APP_INSTALL_NAME="$1"
    run_privileged apt install -y "$1"
}

installed=()
skipped=()
failed=()
unavailable=()

# A fresh system has empty package lists, which makes every package look unavailable
APT_LISTS_DIR="${APT_LISTS_DIR:-/var/lib/apt/lists}"
apt_lists_empty() {
    ! find "$APT_LISTS_DIR" -maxdepth 1 -type f ! -name lock 2>/dev/null | grep -q .
}

# Update package database
if apt_lists_empty; then
    echo -e "${YELLOW}[Notice] The apt package lists are empty; updating them first.${RESET}"
    run_privileged apt update
elif option_enabled update_package_manager "Would you like to update package database?"; then
    echo -e "${PURPLE}Updating database...${RESET}"
    run_privileged apt update
fi

# Upgrade existing packages
if option_enabled upgrade_packages "Would you like to upgrade currently installed packages?"; then
    echo -e "${PURPLE}Upgrading installed packages...${RESET}"
    run_privileged apt upgrade -y
fi

# Install Debian APT Applications
if option_enabled install_app_list "Would you like to install listed apps?"; then
    echo -e "${PURPLE}Starting APT installation...${RESET}"
    install_apps_from_list apt_package_available apt_app_installed apt_install_app APT
    install_font_logos
fi

# Install Python CLI apps via pipx
if option_enabled install_python_apps "Would you like to install listed python apps via pipx?"; then
    echo -e "${PURPLE}Starting pipx installation...${RESET}"
    install_python_app_list separate
fi

# Clean cache
if option_enabled clear_package_cache "Would you like to clear unused package caches?"; then
    echo -e "${PURPLE}Freeing up disk space...${RESET}"
    run_privileged apt autoclean -y
fi

echo
echo -e "${PURPLE}========================================${RESET}"
echo -e "${PURPLE} Installation Summary${RESET}"
echo -e "${PURPLE}========================================${RESET}"

print_list "APT installed" "${installed[@]}"
print_list "APT skipped (already installed)" "${skipped[@]}"
print_list "APT failed" "${failed[@]}"
print_list "APT unavailable" "${unavailable[@]}"
print_list "pipx installed" "${pipx_installed[@]}"
print_list "pipx failed" "${pipx_failed[@]}"

echo
echo -e "${PURPLE}Finished installing / updating packages.${RESET}"
install_wordterm_if_go_installed
