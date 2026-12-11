#!/usr/bin/env bash
################################################################
### Arch Linux / Arch-based Pacman Package Install & Update Script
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

echo -e "${PURPLE}Starting Arch Linux/Arch-based Pacman package install & update script${RESET}"
echo -e "${YELLOW}Before proceeding, ensure you are happy with the packages listed in ${0##*/}${RESET}\n"

if ! command -v pacman &>/dev/null; then
    echo -e "${YELLOW}pacman package manager does not exist on this system. Exiting.${RESET}"
    exit 1
fi

if [[ "$EUID" -ne 0 ]]; then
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

arch_package_name() {
    case "$1" in
        gh) echo github-cli ;;
        golang) echo go ;;
        pipx|python3-pipx|py311-pipx) echo python-pipx ;;
        python3-full|python3|python311) echo python ;;
        *) echo "$1" ;;
    esac
}

arch_package_available() {
    local package
    package="$(arch_package_name "$1")"
    pacman -Si "$package" &>/dev/null
}

package_installed() {
    local package
    package="$(arch_package_name "$1")"
    pacman -Q "$package" &>/dev/null
}

arch_app_installed() {
    if package_installed "$1"; then
        APP_INSTALLED_NAME="$(arch_package_name "$1")"
        return 0
    elif command -v "$1" &>/dev/null || flatpak_app_installed "$1"; then
        APP_INSTALLED_NAME="$1"
        return 0
    fi
    return 1
}

arch_install_app() {
    APP_INSTALL_NAME="$(arch_package_name "$1")"
    run_privileged pacman -S --needed --noconfirm "$APP_INSTALL_NAME"
}

installed=()
skipped=()
failed=()

if option_enabled upgrade_packages "Would you like to synchronize package databases and upgrade the system?"; then
    run_privileged pacman -Syu --noconfirm
fi

if option_enabled install_app_list "Would you like to install listed apps?"; then
    install_apps_from_list arch_package_available arch_app_installed arch_install_app Pacman
    install_font_logos
fi

if option_enabled install_python_apps "Would you like to install listed Python apps via pipx?"; then
    install_python_app_list combined
fi

if option_enabled clear_package_cache "Would you like to clear the Pacman package cache?"; then
    run_privileged pacman -Sc --noconfirm
fi

echo -e "\n${PURPLE}========================================${RESET}"
echo -e "${PURPLE} Installation Summary${RESET}"
echo -e "${PURPLE}========================================${RESET}"
print_list "Pacman installed" "${installed[@]}"
print_list "Pacman skipped (already installed)" "${skipped[@]}"
print_list "Pacman failed or unavailable" "${failed[@]}"
echo -e "\n${PURPLE}Finished installing / updating packages.${RESET}"
install_wordterm_if_go_installed
