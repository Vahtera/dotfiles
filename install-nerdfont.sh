#!/usr/bin/env bash
# Installs Nerd Fonts listed in options.list into ~/.local/share/fonts/NerdFonts/<name>/
set -uo pipefail

NF_VERSION="v3.5.1"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -r "$SCRIPT_DIR/setup-common.sh" ]]; then
  source "$SCRIPT_DIR/setup-common.sh"
elif [[ -r "$HOME/.local/bin/setup-common.sh" ]]; then
  source "$HOME/.local/bin/setup-common.sh"
else
  echo "setup-common.sh not found next to this script or in ~/.local/bin." >&2
  exit 1
fi
if ! load_options; then
  exit 1
fi
if ! option_enabled install_nerdfonts "Install Nerd Fonts?"; then
  exit 0
fi

FONT_ROOT="$HOME/.local/share/fonts/NerdFonts"
BASE_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/$NF_VERSION"

if [[ "$(uname -s)" == "Haiku" ]]; then
  echo "Skipping Nerd Fonts: Haiku does not use ~/.local/share/fonts."
  exit 0
fi

for cmd in curl unzip; do
  command -v "$cmd" >/dev/null 2>&1 || { echo "$cmd is required." >&2; exit 1; }
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
changed=0
failed=()

mkdir -p "$FONT_ROOT"

# Checksums are optional: verify if the release provides them
curl -fsSL "$BASE_URL/SHA-256.txt" -o "$tmp/SHA-256.txt" 2>/dev/null \
  || echo "Warning: no checksum file found, skipping verification." >&2

# sha256sum is missing on FreeBSD/macOS; fall back to the tools they ship.
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  elif command -v sha256 >/dev/null 2>&1; then
    sha256 -q "$1"
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

install_font() {
  local name="$1" dir="$FONT_ROOT/$1" zip="$tmp/$1.zip" expected actual

  if [[ "$(cat "$dir/.version" 2>/dev/null)" == "$NF_VERSION" ]]; then
    echo "[Skipping] $name $NF_VERSION is already installed"
    return 0
  fi

  echo "[Installing] $name $NF_VERSION"
  curl -fL "$BASE_URL/$name.zip" -o "$zip" || return 1

  if [[ -s "$tmp/SHA-256.txt" ]]; then
    expected="$(awk -v f="$name.zip" '$2 == f { print $1 }' "$tmp/SHA-256.txt")"
    if [[ -n "$expected" ]]; then
      actual="$(sha256_of "$zip")"
      if [[ -z "$actual" ]]; then
        echo "Warning: no SHA-256 tool found; not verifying $name." >&2
      elif [[ "$expected" != "$actual" ]]; then
        echo "Checksum mismatch for $name" >&2
        return 1
      fi
    fi
  fi

  rm -rf "$dir" && mkdir -p "$dir"
  unzip -qo "$zip" -d "$dir" || return 1
  echo "$NF_VERSION" > "$dir/.version"
  changed=1
}

# Remove installed fonts that are no longer in the list
if [[ "${1:-}" == "--prune" ]]; then
  for dir in "$FONT_ROOT"/*/; do
    [[ -d "$dir" ]] || continue
    name="$(basename "$dir")"
    if [[ " ${nerdfonts[*]} " != *" $name "* ]]; then
      echo "[Removing] $name"
      rm -rf "$dir"
      changed=1
    fi
  done
fi

for font in "${nerdfonts[@]}"; do
  install_font "$font" || { echo "Failed to install $font" >&2; failed+=("$font"); }
done

if [[ "$changed" -eq 1 ]] && command -v fc-cache >/dev/null 2>&1; then
  fc-cache -f "$FONT_ROOT"
fi

if ((${#failed[@]})); then
  echo "Fonts not installed: ${failed[*]}" >&2
  exit 1
fi
echo "Fonts up to date."