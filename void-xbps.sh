#!/usr/bin/env bash
################################################################
### Void Linux XBPS Package Install & Update Script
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

echo -e "${PURPLE}Starting Void Linux XBPS package install & update script${RESET}"
echo -e "${YELLOW}Before proceeding, ensure you are happy with the packages listed in ${0##*/}${RESET}\n"

if ! command -v xbps-install &>/dev/null; then
    echo -e "${YELLOW}xbps-install does not exist on this system. Exiting.${RESET}"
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

package_installed() {
    xbps-query -p pkgver "$1" &>/dev/null
}

xbps_package_available() {
    xbps-query -Rs "^$1-[0-9]" 2>/dev/null | grep -q .
}

xbps_app_installed() {
    if package_installed "$1" || flatpak_app_installed "$1"; then
        APP_INSTALLED_NAME="$1"
        return 0
    fi
    return 1
}

xbps_install_app() {
    APP_INSTALL_NAME="$1"
    run_privileged xbps-install -y "$1"
}

installed=()
skipped=()
failed=()

if option_enabled update_package_manager "Would you like to synchronize the XBPS package index?"; then
    run_privileged xbps-install -S
fi

if option_enabled upgrade_packages "Would you like to upgrade currently installed packages?"; then
    run_privileged xbps-install -Su
fi

if option_enabled install_app_list "Would you like to install listed apps?"; then
    install_apps_from_list xbps_package_available xbps_app_installed xbps_install_app XBPS
    install_font_logos
fi

if option_enabled install_python_apps "Would you like to install listed Python apps via pipx?"; then
    install_python_app_list combined
fi

if option_enabled clear_package_cache "Would you like to clear the XBPS package cache?"; then
    run_privileged xbps-remove -O
fi

echo -e "\n${PURPLE}========================================${RESET}"
echo -e "${PURPLE} Installation Summary${RESET}"
echo -e "${PURPLE}========================================${RESET}"
print_list "XBPS installed" "${installed[@]}"
print_list "XBPS skipped (already installed)" "${skipped[@]}"
print_list "XBPS failed" "${failed[@]}"
install_wordterm_if_go_installed
echo -e "\n${PURPLE}Finished installing / updating packages.${RESET}"
