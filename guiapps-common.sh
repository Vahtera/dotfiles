#!/usr/bin/env bash

set -euo pipefail

PACKAGE_MANAGER="${1:?package manager is required}"
SCRIPT_DIR="${SCRIPT_DIR:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)}"
APPS_FILE="$SCRIPT_DIR/apps.list"
if [[ ! -r "$APPS_FILE" ]]; then
    APPS_FILE="$HOME/.local/bin/apps.list"
fi
if [[ ! -r "$APPS_FILE" ]]; then
    echo "Could not find apps.list next to guiapps-common.sh or in ~/.local/bin." >&2
    exit 1
fi
source "$APPS_FILE"

SETUP_COMMON_FILE="$SCRIPT_DIR/setup-common.sh"
if [[ ! -r "$SETUP_COMMON_FILE" ]]; then
    SETUP_COMMON_FILE="$HOME/.local/bin/setup-common.sh"
fi
if [[ ! -r "$SETUP_COMMON_FILE" ]]; then
    echo "Could not find setup-common.sh next to guiapps-common.sh or in ~/.local/bin." >&2
    exit 1
fi
source "$SETUP_COMMON_FILE"
if ! load_options; then
    exit 1
fi

FLATHUB_URL="https://flathub.org/repo/flathub.flatpakrepo"
export PACKAGE_MANAGER FLATHUB_URL
export SCRIPT_DIR
FAILED_APPS=()

run_privileged() {
    if [[ "$EUID" -eq 0 ]]; then
        "$@"
    elif [[ "$PACKAGE_MANAGER" == pkg ]]; then
        doas "$@"
    else
        sudo "$@"
    fi
}

install_native() {
    case "$PACKAGE_MANAGER" in
        apt) run_privileged apt install -y "$@" ;;
        dnf) run_privileged dnf install -y "$@" ;;
        xbps) run_privileged xbps-install -y "$@" ;;
        pkg) run_privileged pkg install -y "$@" ;;
    esac
}

native_package_available() {
    case "$PACKAGE_MANAGER" in
        apt) apt-cache show "$1" >/dev/null 2>&1 ;;
        dnf) dnf -q list --available "$1" >/dev/null 2>&1 ;;
        xbps) xbps-query -Rs "^$1-[0-9]" 2>/dev/null | grep -q . ;;
        pkg) pkg search -e "$1" >/dev/null 2>&1 ;;
    esac
}

native_package_installed() {
    case "$PACKAGE_MANAGER" in
        apt) [[ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null || true)" == 'install ok installed' ]] ;;
        dnf) rpm -q "$1" >/dev/null 2>&1 ;;
        xbps) xbps-query -p pkgver "$1" >/dev/null 2>&1 ;;
        pkg) pkg info -e "$1" >/dev/null 2>&1 ;;
    esac
}

ensure_flatpak() {
    if ! command -v flatpak >/dev/null 2>&1; then
        if [[ "$PACKAGE_MANAGER" == pkg ]]; then
            echo "Flatpak is unavailable on FreeBSD; Linux-only apps will be skipped."
            return 1
        fi
        install_native flatpak
    fi

    if ! flatpak remote-list --user --columns=name 2>/dev/null | grep -qx flathub; then
        flatpak remote-add --user --if-not-exists flathub "$FLATHUB_URL" || return 1
    fi
}

install_flatpak() {
    local app_id="$1"
    if flatpak info --user "$app_id" >/dev/null 2>&1 || flatpak info --system "$app_id" >/dev/null 2>&1; then
        echo "Already installed: $app_id"
    else
        flatpak install --user -y flathub "$app_id"
    fi
}

install_desktop_app() {
    local package="$1" app_id="$2"
    if command -v flatpak >/dev/null 2>&1 \
        && { flatpak info --user "$app_id" >/dev/null 2>&1 || flatpak info --system "$app_id" >/dev/null 2>&1; }; then
        echo "Already installed: $app_id"
        return
    fi
    if [[ -n "$package" ]] && native_package_available "$package"; then
        if install_native "$package"; then
            return 0
        fi
        echo "Native installation failed for $package; trying Flatpak."
    fi
    if ensure_flatpak; then
        install_flatpak "$app_id"
    else
        return 1
    fi
}

install_conky() {
    local package
    for package in conky conky-all; do
        if native_package_installed "$package"; then
            echo "Already installed: $package"
            return 0
        fi
        if native_package_available "$package" && install_native "$package"; then
            return 0
        fi
    done
    echo "Neither conky nor conky-all could be found or installed."
    return 1
}

install_vscode_from_repository() {
    case "$PACKAGE_MANAGER" in
        apt)
            install_native wget gpg || return 1
            wget -qO- https://packages.microsoft.com/keys/microsoft.asc \
                | run_privileged gpg --dearmor --yes -o /usr/share/keyrings/microsoft.gpg || return 1
            printf '%s\n' 'Types: deb' 'URIs: https://packages.microsoft.com/repos/code' 'Suites: stable' 'Components: main' 'Architectures: amd64,arm64,armhf' 'Signed-By: /usr/share/keyrings/microsoft.gpg' \
                | run_privileged tee /etc/apt/sources.list.d/vscode.sources >/dev/null || return 1
            run_privileged apt update || return 1
            install_native code
            ;;
        dnf)
            run_privileged rpm --import https://packages.microsoft.com/keys/microsoft.asc || return 1
            printf '%s\n' '[code]' 'name=Visual Studio Code' 'baseurl=https://packages.microsoft.com/yumrepos/vscode' 'enabled=1' 'autorefresh=1' 'type=rpm-md' 'gpgcheck=1' 'gpgkey=https://packages.microsoft.com/keys/microsoft.asc' \
                | run_privileged tee /etc/yum.repos.d/vscode.repo >/dev/null || return 1
            local status
            if run_privileged dnf check-update; then
                :
            else
                status=$?
                [[ "$status" -eq 100 ]] || return 1
            fi
            install_native code
            ;;
        *) return 1 ;;
    esac
}

install_vscode() {
    if command -v flatpak >/dev/null 2>&1 \
        && { flatpak info --user com.visualstudio.code >/dev/null 2>&1 || flatpak info --system com.visualstudio.code >/dev/null 2>&1; }; then
        echo "Already installed: com.visualstudio.code"
        return
    fi
    if install_vscode_from_repository; then
        return 0
    fi
    echo "Native installation of Visual Studio Code failed; trying Flatpak."
    install_desktop_app '' com.visualstudio.code
}

install_helium() {
    case "$PACKAGE_MANAGER" in
        apt)
            if ! dpkg-query -W -f='${Status}' helium-bin 2>/dev/null | grep -q 'install ok installed'; then
                command -v curl >/dev/null 2>&1 || install_native curl
                command -v gpg >/dev/null 2>&1 || install_native gnupg
                local key_file
                key_file="$(mktemp)"
                curl -fsSL https://raw.githubusercontent.com/imputnet/helium-linux/main/pubkey.asc | gpg --dearmor > "$key_file"
                run_privileged install -D -m 0644 "$key_file" /usr/share/keyrings/helium.gpg
                rm -f "$key_file"
                printf '%s\n' 'deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/helium.gpg] https://pkg.helium.computer/deb stable main' \
                    | run_privileged tee /etc/apt/sources.list.d/helium.list >/dev/null
                run_privileged apt update
                install_native helium-bin
            fi
            ;;
        dnf)
            if ! rpm -q helium-bin >/dev/null 2>&1; then
                dnf copr --help >/dev/null 2>&1 || install_native dnf-plugins-core
                run_privileged dnf copr enable -y imput/helium
                install_native helium-bin
            fi
            ;;
        *)
            echo "Helium's official Linux packages support Debian/Ubuntu and Fedora; skipping on $PACKAGE_MANAGER."
            ;;
    esac
}

install_sniffnet() {
    local arch release_data asset_name asset_url digest package_file suffix
    case "$PACKAGE_MANAGER" in
        apt|dnf) ;;
        *) echo "Sniffnet's official Linux packages support Debian/Ubuntu and Fedora; skipping on $PACKAGE_MANAGER."; return 0 ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) echo "Sniffnet has no supported release for $(uname -m); skipping."; return 0 ;;
    esac
    command -v curl >/dev/null 2>&1 || install_native curl
    command -v jq >/dev/null 2>&1 || install_native jq

    case "$PACKAGE_MANAGER" in
        apt)
            asset_name="Sniffnet_LinuxDEB_$([[ "$arch" == x86_64 ]] && printf amd64 || printf arm64).deb"
            suffix=.deb
            ;;
        dnf)
            asset_name="Sniffnet_LinuxRPM_${arch}.rpm"
            suffix=.rpm
            ;;
    esac

    release_data="$(curl -fsSL https://api.github.com/repos/GyulyVGC/sniffnet/releases/latest)" || {
        echo "Could not query Sniffnet's latest release; skipping."
        return 0
    }
    asset_url="$(jq -r --arg name "$asset_name" '.assets[] | select(.name == $name) | .browser_download_url' <<< "$release_data" | head -n 1)"
    digest="$(jq -r --arg name "$asset_name" '.assets[] | select(.name == $name) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)"
    if [[ -z "$asset_url" || -z "$digest" || "$digest" == null ]]; then
        echo "Could not find a verifiable Sniffnet package; skipping."
        return 0
    fi

    package_file="$(mktemp --suffix="$suffix")"
    curl -fL "$asset_url" -o "$package_file"
    if ! printf '%s  %s\n' "$digest" "$package_file" | sha256sum -c -; then
        rm -f "$package_file"
        echo "Sniffnet package checksum did not match; not installing."
        return 1
    fi

    case "$PACKAGE_MANAGER" in
        apt)
            chmod 644 "$package_file"
            run_privileged apt install -y "$package_file"
            ;;
        dnf)
            run_privileged dnf install -y "$package_file"
            ;;
    esac
    rm -f "$package_file"
}

install_appimagelauncher() {
    local arch api_url release_data asset_url digest package_file
    if native_package_available appimagelauncher; then
        install_native appimagelauncher
        return
    fi
    if [[ "$PACKAGE_MANAGER" == pkg ]]; then
        echo "AppImageLauncher is not available for FreeBSD; skipping."
        return 0
    fi

    case "$(uname -m)" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) echo "AppImageLauncher has no supported release for $(uname -m); skipping."; return 0 ;;
    esac
    command -v curl >/dev/null 2>&1 || install_native curl
    command -v jq >/dev/null 2>&1 || install_native jq
    api_url="https://api.github.com/repos/TheAssassin/AppImageLauncher/releases/latest"
    release_data="$(curl -fsSL "$api_url")"

    case "$PACKAGE_MANAGER:$arch" in
        apt:x86_64) asset_url="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_amd64.deb")) | .browser_download_url' <<< "$release_data" | head -n 1)"; digest="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_amd64.deb")) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)" ;;
        apt:aarch64) asset_url="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_arm64.deb")) | .browser_download_url' <<< "$release_data" | head -n 1)"; digest="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_arm64.deb")) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)" ;;
        dnf:x86_64) asset_url="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_x86_64.rpm")) | .browser_download_url' <<< "$release_data" | head -n 1)"; digest="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_x86_64.rpm")) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)" ;;
        dnf:aarch64) asset_url="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_aarch64.rpm")) | .browser_download_url' <<< "$release_data" | head -n 1)"; digest="$(jq -r '.assets[] | select(.name | startswith("appimagelauncher_") and endswith("_aarch64.rpm")) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)" ;;
        xbps:*) asset_url="$(jq -r --arg arch "$arch" '.assets[] | select(.name | startswith("appimagelauncher-lite-") and endswith("-" + $arch + ".AppImage")) | .browser_download_url' <<< "$release_data" | head -n 1)"; digest="$(jq -r --arg arch "$arch" '.assets[] | select(.name | startswith("appimagelauncher-lite-") and endswith("-" + $arch + ".AppImage")) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)" ;;
        *) echo "AppImageLauncher is not supported on $PACKAGE_MANAGER; skipping."; return 0 ;;
    esac
    if [[ -z "$asset_url" || -z "$digest" || "$digest" == null ]]; then
        echo "Could not find a verifiable AppImageLauncher package; skipping."
        return 0
    fi

    if [[ "$PACKAGE_MANAGER" == xbps ]]; then
        package_file="$HOME/.local/bin/appimagelauncher-lite.AppImage"
        mkdir -p "$HOME/.local/bin"
        curl -fL "$asset_url" -o "$package_file"
        printf '%s  %s\n' "$digest" "$package_file" | sha256sum -c -
        chmod +x "$package_file"
        "$package_file" install
    else
        package_file="$(mktemp --suffix="$([[ "$PACKAGE_MANAGER" == apt ]] && printf .deb || printf .rpm)")"
        curl -fL "$asset_url" -o "$package_file"
        printf '%s  %s\n' "$digest" "$package_file" | sha256sum -c -
        if [[ "$PACKAGE_MANAGER" == apt ]]; then
            chmod 644 "$package_file"
            run_privileged apt install -y "$package_file"
        else
            run_privileged dnf install -y "$package_file"
        fi
        rm -f "$package_file"
    fi
}

install_if_available() {
    local package="$1"
    if native_package_available "$package"; then
        install_native "$package"
    else
        echo "No native package found for $package; skipping."
    fi
}

setup_kitty_config() {
    local config_dir="$HOME/.config/kitty"
    mkdir -p "$config_dir"
    if [[ ! -e "$config_dir/kitty.conf" ]]; then
        install -m 0644 "$SCRIPT_DIR/kitty.conf" "$config_dir/kitty.conf"
        echo "Installed Kitty config in $config_dir/kitty.conf"
    else
        echo "Keeping existing Kitty config: $config_dir/kitty.conf"
    fi
}

install_ge_proton() {
    local arch api_url release_data release_tag asset_url digest archive steam_dir target_dir
    case "$(uname -m)" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) echo "GE-Proton has no supported release for $(uname -m); skipping."; return 0 ;;
    esac
    command -v curl >/dev/null 2>&1 || install_native curl
    command -v jq >/dev/null 2>&1 || install_native jq
    api_url="https://api.github.com/repos/GloriousEggroll/proton-ge-custom/releases/latest"
    release_data="$(curl -fsSL "$api_url")"
    release_tag="$(jq -r '.tag_name' <<< "$release_data")"
    if flatpak info --user com.valvesoftware.Steam >/dev/null 2>&1 || flatpak info --system com.valvesoftware.Steam >/dev/null 2>&1; then
        steam_dir="$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam"
    elif [[ -d "$HOME/.steam/root" ]]; then
        steam_dir="$HOME/.steam/root"
    else
        steam_dir="$HOME/.local/share/Steam"
    fi
    target_dir="$steam_dir/compatibilitytools.d"
    if [[ -d "$target_dir/$release_tag" ]]; then
        echo "Already installed: $release_tag"
        return 0
    fi
    asset_url="$(jq -r --arg arch "$arch" '.assets[] | select(.name | endswith("-" + $arch + ".tar.gz")) | .browser_download_url' <<< "$release_data" | head -n 1)"
    digest="$(jq -r --arg arch "$arch" '.assets[] | select(.name | endswith("-" + $arch + ".tar.gz")) | .digest' <<< "$release_data" | head -n 1 | cut -d: -f2)"
    if [[ -z "$asset_url" || -z "$digest" || "$digest" == null ]]; then
        echo "Could not find a verifiable GE-Proton archive for $arch; skipping."
        return 0
    fi

    mkdir -p "$target_dir"
    archive="$(mktemp --suffix=.tar.gz)"
    curl -fL "$asset_url" -o "$archive"
    printf '%s  %s\n' "$digest" "$archive" | sha256sum -c -
    tar -xzf "$archive" -C "$target_dir"
    rm -f "$archive"
}

run_app() {
    local app="$1" status
    shift
    if "$BASH" -euo pipefail -c '"$@"' bash "$@"; then
        return 0
    else
        status=$?
        printf 'ERROR: %s was not installed (exit status %s); continuing.\n' "$app" "$status" >&2
        FAILED_APPS+=("$app")
    fi
}

install_guiapps() {
    local condition="$1" entry
    local -a app_spec
    for entry in "${guiapps[@]}"; do
        IFS='|' read -r -a app_spec <<< "$entry"
        if [[ "${app_spec[1]}" == "$condition" ]]; then
            run_app "${app_spec[0]}" "${app_spec[@]:2}"
        fi
    done
}

if ! command -v "$PACKAGE_MANAGER" >/dev/null 2>&1; then
    echo "Required package manager '$PACKAGE_MANAGER' was not found."
    exit 1
fi

echo "Installing GUI applications for $PACKAGE_MANAGER..."
export -f $(compgen -A function)
install_guiapps always

if option_enabled install_gaming_apps "Is this a gaming setup?"; then
    install_guiapps gaming
fi

if ((${#FAILED_APPS[@]})); then
    printf 'Apps not installed: %s\n' "${FAILED_APPS[*]}" >&2
fi
echo "GUI application setup complete."