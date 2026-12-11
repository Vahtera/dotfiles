#!/bin/bash

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
APPS_FILE="$SCRIPT_DIR/apps.list"
if [[ ! -r "$APPS_FILE" ]]; then
    APPS_FILE="$HOME/.local/bin/apps.list"
fi
if [[ ! -r "$APPS_FILE" ]]; then
    echo "Could not find apps.list next to install-extra.sh or in ~/.local/bin." >&2
    exit 1
fi
source "$APPS_FILE"

SETUP_COMMON_FILE="$SCRIPT_DIR/setup-common.sh"
if [[ ! -r "$SETUP_COMMON_FILE" ]]; then
    SETUP_COMMON_FILE="$HOME/.local/bin/setup-common.sh"
fi
if [[ ! -r "$SETUP_COMMON_FILE" ]]; then
    echo "Could not find setup-common.sh next to install-extra.sh or in ~/.local/bin." >&2
    exit 1
fi
source "$SETUP_COMMON_FILE"
if ! load_options; then
    exit 1
fi
if ! option_enabled install_extras "Install extra CLI tools?"; then
    exit 0
fi

# Installers put binaries in ~/.local/bin, which is not always on PATH yet (fresh systems).
export PATH="$PATH:$HOME/.local/bin"

failed=()
for entry in "${extras[@]}"; do
    name="${entry%%::*}"   # everything before the first ::
    cmd="${entry#*::}"     # everything after it

    if command -v "$name" >/dev/null 2>&1; then
        echo "$name already installed, skipping."
        continue
    fi

    echo "Installing $name..."
    if bash -o pipefail -c "$cmd"; then
        if ! command -v "$name" >/dev/null 2>&1; then
            echo "Note: $name is not on PATH yet; open a new shell, or check where its installer put it."
        fi
    else
        echo "Failed to install $name."
        failed+=("$name")
    fi
done

if [ ${#failed[@]} -gt 0 ]; then
    echo "Failed: ${failed[*]}"
    exit 1
fi