#!/usr/bin/env bash
################################################################
### Fedora / RHEL-family DNF Package Install & Update Script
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

echo -e "${PURPLE}Starting Fedora/RHEL DNF package install & update script${RESET}"
echo -e "${YELLOW}Before proceeding, ensure you are happy with the packages listed in ${0##*/}${RESET}\n"

if ! command -v dnf &>/dev/null; then
    echo -e "${YELLOW}dnf package manager does not exist on this system. Exiting.${RESET}"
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

dnf_package_available() {
    dnf -q list --available "$1" 2>/dev/null \
        | awk -v package="$1" '$1 == package || index($1, package ".") == 1 { found = 1 } END { exit !found }'
}

package_installed() {
    rpm -q "$1" &>/dev/null
}

dnf_app_installed() {
    if package_installed "$1" || flatpak_app_installed "$1"; then
        APP_INSTALLED_NAME="$1"
        return 0
    fi
    return 1
}

dnf_install_app() {
    APP_INSTALL_NAME="$1"
    run_privileged dnf install -y "$1"
}

installed=()
skipped=()
failed=()

if option_enabled update_package_manager "Would you like to refresh the DNF package metadata?"; then
    run_privileged dnf makecache
fi

if option_enabled upgrade_packages "Would you like to upgrade currently installed packages?"; then
    run_privileged dnf upgrade -y
fi

if option_enabled install_app_list "Would you like to install listed apps?"; then
    if package_installed terra-release; then
        echo -e "${YELLOW}[Skipping]${LIGHT} Terra repository is already enabled.${RESET}"
        skipped+=(terra-release)
    elif run_privileged dnf install --nogpgcheck --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' -y terra-release; then
        installed+=(terra-release)
    else
        echo -e "${YELLOW}[Warning]${LIGHT} Could not enable the Terra repository.${RESET}"
        failed+=(terra-release)
    fi

    install_apps_from_list dnf_package_available dnf_app_installed dnf_install_app DNF
    install_font_logos
fi

if option_enabled install_python_apps "Would you like to install listed Python apps via pipx?"; then
    install_python_app_list combined
fi

if option_enabled clear_package_cache "Would you like to clear the DNF package cache?"; then
    run_privileged dnf clean all
fi

echo -e "\n${PURPLE}========================================${RESET}"
echo -e "${PURPLE} Installation Summary${RESET}"
echo -e "${PURPLE}========================================${RESET}"
print_list "DNF installed" "${installed[@]}"
print_list "DNF skipped (already installed)" "${skipped[@]}"
print_list "DNF failed" "${failed[@]}"
echo -e "\n${PURPLE}Finished installing / updating packages.${RESET}"
install_wordterm_if_go_installed
