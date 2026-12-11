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