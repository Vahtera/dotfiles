#!/usr/bin/env bash

APPS_COMMON_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APPS_FILE="$APPS_COMMON_DIR/apps.list"
if [[ ! -r "$APPS_FILE" ]]; then
    APPS_FILE="$HOME/.local/bin/apps.list"
fi
if [[ ! -r "$APPS_FILE" ]]; then
    echo "Could not find apps.list next to apps-common.sh or in ~/.local/bin." >&2
    return 1
fi
source "$APPS_FILE"

SETUP_COMMON_FILE="$APPS_COMMON_DIR/setup-common.sh"
if [[ ! -r "$SETUP_COMMON_FILE" ]]; then
    SETUP_COMMON_FILE="$HOME/.local/bin/setup-common.sh"
fi
if [[ ! -r "$SETUP_COMMON_FILE" ]]; then
    echo "Could not find setup-common.sh next to apps-common.sh or in ~/.local/bin." >&2
    return 1
fi
source "$SETUP_COMMON_FILE"
if ! load_options; then
    return 1
fi

# True only when a flatpak with exactly this application id is installed. (A substring
# match would treat e.g. "go" as installed because of com.google.Chrome.)
flatpak_app_installed() {
    command -v flatpak >/dev/null 2>&1 || return 1
    flatpak list --columns=application 2>/dev/null | grep -qixF "$1"
}

GO_INSTALLED=0

mark_go_installed() {
    if [[ "$1" == "go" || "$1" == "golang" ]]; then
        GO_INSTALLED=1
    fi
}

install_wordterm_if_go_installed() {
    if [[ "$GO_INSTALLED" -ne 1 ]]; then
        # Go was not installed in this run (re-run, or Go was already there). Still offer
        # to build Wordterm when Go is available and Wordterm is not installed yet.
        command -v go >/dev/null 2>&1 || return 0
        [[ -e "$HOME/.local/bin/wordterm" ]] && return 0
        declare -F option_enabled >/dev/null 2>&1 || return 0
        option_enabled build_wordterm "Go is installed but Wordterm is not. Build Wordterm now?" || return 0
    fi

    local installer="$APPS_COMMON_DIR/install-wordterm.sh"
    if [[ ! -f "$installer" ]]; then
        installer="$HOME/.local/bin/install-wordterm.sh"
    fi
    if [[ ! -f "$installer" ]]; then
        echo "Wordterm installer not found; skipping Wordterm installation." >&2
        return 1
    fi

    echo "Installing Wordterm..."
    bash "$installer"
}

parse_app_alternatives() {
    local part
    local -a parsed=()
    IFS=',' read -r -a parsed <<< "$1"
    APP_ALTERNATIVES=()
    for part in "${parsed[@]}"; do
        part="${part#"${part%%[![:space:]]*}"}"
        part="${part%"${part##*[![:space:]]}"}"
        [[ -n "$part" ]] && APP_ALTERNATIVES+=("$part")
    done
}

select_available_app() {
    local availability_check="$1" candidate
    local app_line="$2"
    parse_app_alternatives "$app_line"
    APP_SELECTED=""
    for candidate in "${APP_ALTERNATIVES[@]}"; do
        if "$availability_check" "$candidate"; then
            APP_SELECTED="$candidate"
            return 0
        fi
    done
    return 1
}

install_apps_from_list() {
    local availability_check="$1" installed_check="$2" install_package="$3" backend="$4"
    local app_line candidate installed_app app
    for app_line in "${apps[@]}"; do
        parse_app_alternatives "$app_line"
        app="${APP_ALTERNATIVES[0]}"
        installed_app=""
        for candidate in "${APP_ALTERNATIVES[@]}"; do
            APP_INSTALLED_NAME=""
            if "$installed_check" "$candidate"; then
                installed_app="${APP_INSTALLED_NAME:-$candidate}"
                break
            fi
        done
        if [[ -n "$installed_app" ]]; then
            echo -e "${YELLOW:-}[Skipping]${LIGHT:-} $installed_app is already installed${RESET:-}"
            skipped+=("$app_line")
        elif select_available_app "$availability_check" "$app_line"; then
            app="$APP_SELECTED"
            APP_INSTALL_NAME="$app"
            if [[ "$backend" == APT ]]; then
                echo -e "${PURPLE:-}[Installing]${LIGHT:-} Downloading $app...${RESET:-}"
            fi
            if "$install_package" "$app"; then
                installed+=("$APP_INSTALL_NAME")
                mark_go_installed "$APP_INSTALL_NAME"
            else
                echo -e "${YELLOW:-}[Warning]${LIGHT:-} Could not install $APP_INSTALL_NAME from $backend repositories.${RESET:-}"
                failed+=("$APP_INSTALL_NAME")
            fi
        elif [[ "$backend" == APT ]]; then
            echo -e "${YELLOW:-}[Notice]${LIGHT:-} No package in '$app_line' was found in apt repos, skipping.${RESET:-}"
            unavailable+=("$app_line")
        else
            echo -e "${YELLOW:-}[Warning]${LIGHT:-} No package in '$app_line' was found in $backend repositories.${RESET:-}"
            failed+=("$app_line")
        fi
    done
}

install_python_app_list() {
    local result_mode="$1" app
    pipx_installed=()
    pipx_failed=()
    if ! command -v pipx &>/dev/null; then
        echo -e "${YELLOW:-}pipx is not installed. Skipping Python CLI apps.${RESET:-}"
        return 0
    fi

    for app in "${python_apps[@]}"; do
        if [[ "$result_mode" == separate ]]; then
            echo -e "${PURPLE:-}[Installing]${LIGHT:-} Downloading $app via pipx...${RESET:-}"
        fi
        if pipx install "$app"; then
            pipx_installed+=("$app")
            if [[ "$result_mode" == combined ]]; then
                installed+=("pipx:$app")
            fi
        else
            pipx_failed+=("$app")
            if [[ "$result_mode" == combined ]]; then
                failed+=("pipx:$app")
            fi
        fi
    done
    pipx ensurepath
}

install_font_logos() {
    if command -v npm &>/dev/null; then
        if npm install --prefix "$HOME/.local/share/font-logos" font-logos; then
            if mkdir -p "$HOME/.local/share/fonts" \
                && cp "$HOME/.local/share/font-logos/node_modules/font-logos/assets/font-logos.ttf" "$HOME/.local/share/fonts/"; then
                if command -v fc-cache &>/dev/null; then
                    fc-cache -f "$HOME/.local/share/fonts" \
                        || echo -e "${YELLOW:-}[Notice] Could not refresh the font cache.${RESET:-}"
                fi
            else
                echo -e "${YELLOW:-}[Warning] Could not install the Font Logos font file.${RESET:-}"
            fi
        else
            echo -e "${YELLOW:-}[Warning] Could not install font-logos via npm.${RESET:-}"
        fi
    else
        echo -e "${YELLOW:-}[Notice] npm is unavailable; skipping font-logos.${RESET:-}"
    fi
    return 0
}

print_list() {
    local title="$1"
    shift
    echo -e "\n${CYAN_B:-${CYAN:-}}${title} (${#@}):${RESET:-}"
    if [[ "$#" -eq 0 ]]; then
        echo "  None"
    else
        printf '  - %s\n' "$@"
    fi
}