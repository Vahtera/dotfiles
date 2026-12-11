#!/usr/bin/env bash
################################################################
### FreeBSD pkg Package Install & Update Script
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

echo -e "${PURPLE}Starting FreeBSD pkg package install & update script${RESET}"
echo -e "${YELLOW}Before proceeding, ensure you are happy with the packages listed in ${0##*/}${RESET}\n"

if ! command -v pkg &>/dev/null; then
    echo -e "${YELLOW}pkg package manager does not exist on this system. Exiting.${RESET}"
    exit 1
fi

if [[ "$EUID" -ne 0 ]]; then
    echo -e "${PURPLE}Elevated permissions are required to install packages.${RESET}"
    if ! command -v doas &>/dev/null; then
        echo -e "${YELLOW}doas is required to install packages. Exiting.${RESET}"
        exit 1
    fi
    echo -e "${CYAN_B}Please enter your password...${RESET}"
    if ! doas true; then
        echo -e "${YELLOW}Exiting, as doas authentication failed.${RESET}"
        exit 1
    fi
fi

run_privileged() {
    if [[ "$EUID" -eq 0 ]]; then
        "$@"
    else
        doas "$@"
    fi
}

installed=()
skipped=()
failed=()

if option_enabled update_package_manager "Would you like to refresh the pkg repository metadata?"; then
    run_privileged pkg update
fi

if option_enabled upgrade_packages "Would you like to upgrade currently installed packages?"; then
    run_privileged pkg upgrade -y
fi

pkg_package_available() {
    pkg search -e "$1" 2>/dev/null | grep -q .
}

pkg_app_installed() {
    if pkg info -e "$1" &>/dev/null; then
        APP_INSTALLED_NAME="$1"
        return 0
    fi
    return 1
}

pkg_install_app() {
    APP_INSTALL_NAME="$1"
    run_privileged pkg install -y "$1"
}

if option_enabled install_app_list "Would you like to install listed apps?"; then
    install_apps_from_list pkg_package_available pkg_app_installed pkg_install_app pkg
    install_font_logos
fi

if option_enabled clear_package_cache "Would you like to clear the pkg cache?"; then
    run_privileged pkg clean -ay
fi

echo -e "\n${PURPLE}========================================${RESET}"
echo -e "${PURPLE} Installation Summary${RESET}"
echo -e "${PURPLE}========================================${RESET}"
print_list "pkg installed" "${installed[@]}"
print_list "pkg skipped (already installed)" "${skipped[@]}"
print_list "pkg failed" "${failed[@]}"
echo -e "\n${PURPLE}Finished installing / updating packages.${RESET}"
install_wordterm_if_go_installed
