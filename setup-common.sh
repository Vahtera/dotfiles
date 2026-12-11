#!/usr/bin/env bash
###############################################################################
# Shared helpers for setup.sh and the setup-<shell>.sh scripts. Source this file.
#
# Callers set SCRIPT_DIR to the repository directory when running from a local
# clone; leave it empty to download files from GitHub instead.
###############################################################################

# Colors
PURPLE="${PURPLE:-\033[0;35m}"
CYAN="${CYAN:-\033[1;36m}"
GREEN="${GREEN:-\033[0;32m}"
YELLOW="${YELLOW:-\033[0;33m}"
RESET="${RESET:-\033[0m}"

REPO_RAW_URL="${REPO_RAW_URL:-https://raw.githubusercontent.com/Vahtera/dotfiles/main}"
LOCAL_BIN="${LOCAL_BIN:-$HOME/.local/bin}"
CONFIG_DIR="${CONFIG_DIR:-$HOME/.config}"

# fetch_file NAME DEST - copy NAME from the local clone, or download it from GitHub.
# Returns non-zero (and leaves DEST untouched) when the file could not be fetched.
fetch_file() {
    local filename="$1"
    local dest="$2"

    if [ -n "${SCRIPT_DIR:-}" ] && [ -f "$SCRIPT_DIR/$filename" ]; then
        cp "$SCRIPT_DIR/$filename" "$dest"
        return
    fi

    local tmp rc=0
    tmp="$(mktemp)" || return 1
    if command -v curl &>/dev/null; then
        curl -fsSL "$REPO_RAW_URL/$filename" -o "$tmp" || rc=$?
    elif command -v wget &>/dev/null; then
        wget -qO "$tmp" "$REPO_RAW_URL/$filename" || rc=$?
    else
        echo -e "${YELLOW}❌ Error: Could not locate $filename locally nor via curl/wget.${RESET}"
        rc=1
    fi

    if [ "$rc" -eq 0 ]; then
        cat "$tmp" > "$dest" || rc=$?
    else
        echo -e "${YELLOW}❌ Could not download $filename (exit $rc).${RESET}"
    fi
    rm -f "$tmp"
    return "$rc"
}

# ensure_source_line FILE LINE NAME - append LINE to FILE unless it is already there.
ensure_source_line() {
    local file="$1" line="$2" name="$3"
    if ! grep -qF -- "$line" "$file"; then
        printf '\n%s\n' "$line" >> "$file"
        echo -e "  ${GREEN}✓ Added the $name source line to $file${RESET}"
    else
        echo -e "  ${YELLOW}The $name source line already exists in $file.${RESET}"
    fi
}

# deploy_bash_aliases - bash and zsh share ~/.bash_aliases.
deploy_bash_aliases() {
    if fetch_file "bash_aliases" "$HOME/.bash_aliases"; then
        echo -e "  ${GREEN}✓ Copied .bash_aliases to $HOME/.bash_aliases${RESET}"
    else
        return 1
    fi
}

load_options() {
    local options_file option value
    if [[ -n "${OPTIONS_FILE:-}" && -r "$OPTIONS_FILE" ]]; then
        options_file="$OPTIONS_FILE"
    elif [[ -n "${SCRIPT_DIR:-}" && -r "$SCRIPT_DIR/options.list" ]]; then
        options_file="$SCRIPT_DIR/options.list"
    elif [[ -r "$LOCAL_BIN/options.list" ]]; then
        options_file="$LOCAL_BIN/options.list"
    else
        echo "Could not find options.list next to this script or in $LOCAL_BIN." >&2
        return 1
    fi

    source "$options_file"
    for option in \
        setup_ssh disable_ipv6 install_settings update_package_manager upgrade_packages \
        install_apps install_app_list install_python_apps clear_package_cache install_extras \
        setup_bash setup_zsh setup_nushell install_nerdfonts install_gaming_apps build_wordterm; do
        if ! [[ -v "$option" ]]; then
            echo "Missing '$option' in $options_file." >&2
            return 1
        fi
        value="${!option}"
        case "$value" in
            always|never|ask_no|ask_yes) ;;
            *)
                echo "Invalid value '$value' for '$option' in $options_file." >&2
                return 1
                ;;
        esac
    done
    if ! declare -p nerdfonts &>/dev/null; then
        echo "Missing nerdfonts array in $options_file." >&2
        return 1
    fi
    OPTIONS_FILE="$options_file"
}

option_enabled() {
    local option="$1" prompt="$2" value reply default_yes=0 suffix
    if ! [[ -v "$option" ]]; then
        echo "Unknown option '$option'." >&2
        return 2
    fi
    if [[ "$option" == install_settings && "${DOTFILES_INSTALL_SETTINGS_APPROVED+x}" ]]; then
        [[ "$DOTFILES_INSTALL_SETTINGS_APPROVED" == 1 ]]
        return
    fi
    value="${!option}"
    case "$value" in
        always) return 0 ;;
        never) return 1 ;;
        ask_yes) default_yes=1; suffix='(Y/n)' ;;
        ask_no) suffix='(y/N)' ;;
        *)
            echo "Invalid value '$value' for '$option'." >&2
            return 2
            ;;
    esac

    if [[ "${AUTO_YES:-0}" == 1 ]]; then
        echo -e "${CYAN:-}${prompt} (auto-yes)${RESET:-}"
        return 0
    fi
    echo -e "${CYAN:-}${prompt} $suffix${RESET:-}"
    reply=""
    if [[ -t 0 ]]; then
        read -r -t "${PROMPT_TIMEOUT:-15}" -n 1 reply || true
    elif [[ -c /dev/tty ]] && ( : < /dev/tty ) 2>/dev/null; then
        read -r -t "${PROMPT_TIMEOUT:-15}" -n 1 reply < /dev/tty || true
    fi
    echo
    if [[ "$reply" =~ ^[Yy]$ ]]; then
        return 0
    elif [[ "$reply" =~ ^[Nn]$ ]]; then
        return 1
    fi
    [[ "$default_yes" -eq 1 ]]
}
