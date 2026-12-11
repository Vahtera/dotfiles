#!/usr/bin/env bash
################################################################
### Haiku pkgman CLI Package Install & Update Script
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

echo -e "${PURPLE}Starting Haiku pkgman package install & update script${RESET}"
echo -e "${YELLOW}Before proceeding, ensure you are happy with the packages listed in ${0##*/}${RESET}\n"

if ! command -v pkgman &>/dev/null; then
    echo -e "${YELLOW}pkgman does not exist on this system. Exiting.${RESET}"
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

installed=()
skipped=()
failed=()

if option_enabled update_package_manager "Would you like to refresh the pkgman repository metadata?"; then
    run_privileged pkgman update
fi

if option_enabled upgrade_packages "Would you like to upgrade currently installed packages?"; then
    run_privileged pkgman full-sync
fi

package_installed() {
    pkgman search -i -s name "$1" 2>/dev/null \
        | awk -v package="$1" '$2 == package { found = 1 } END { exit !found }'
}

haiku_app_installed() {
    if package_installed "$1"; then
        APP_INSTALLED_NAME="$1"
        return 0
    fi
    return 1
}

haiku_install_app() {
    APP_INSTALL_NAME="$1"
    run_privileged pkgman install -y "$1"
}

haiku_package_available() {
    pkgman search -s name "$1" 2>/dev/null \
        | awk -v package="$1" '$2 == package { found = 1 } END { exit !found }'
}

if option_enabled install_app_list "Would you like to install listed apps?"; then
    install_apps_from_list haiku_package_available haiku_app_installed haiku_install_app Haiku
    install_font_logos
fi

echo -e "\n${PURPLE}========================================${RESET}"
echo -e "${PURPLE} Installation Summary${RESET}"
echo -e "${PURPLE}========================================${RESET}"
print_list "pkgman installed" "${installed[@]}"
print_list "pkgman skipped (already installed)" "${skipped[@]}"
print_list "pkgman failed" "${failed[@]}"
echo -e "\n${PURPLE}Finished installing / updating packages.${RESET}"
install_wordterm_if_go_installed
