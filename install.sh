#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Installs git_toggle for the current user (Linux).
#
#   bash install.sh
#
# - copies git_toggle.sh (next to this file) to ~/.local/bin/gitog
# - asks for the default backup folder (saved in ~/.config/git_toggle/default_backup)
# - adds ~/.local/bin to the PATH in ~/.bashrc if needed (asks first)
# Nothing else is changed. No .git is moved.
set -euo pipefail

[[ $(uname -s) == Linux ]] || { echo "ERROR: git_toggle only supports Linux." >&2; exit 1; }
(( BASH_VERSINFO[0] >= 4 )) || { echo "ERROR: bash 4 or newer is required." >&2; exit 1; }

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
SRC="$HERE/git_toggle.sh"
BIN_DIR="$HOME/.local/bin"
DEST="$BIN_DIR/gitog"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/git_toggle"
SETTINGS="$CONF_DIR/default_backup"

[[ -f $SRC ]] || { echo "ERROR: $SRC not found (keep install.sh next to git_toggle.sh)." >&2; exit 1; }

ask_yes() { local a; read -rp "$1 [y/N]: " a || return 1; [[ ${a,,} == y || ${a,,} == yes ]]; }

# 1) The program
if [[ -e $DEST ]] && ! ask_yes "$DEST already exists. Replace it?"; then
  echo "Program not replaced."
else
  mkdir -p -- "$BIN_DIR"
  cp -- "$SRC" "$DEST"
  chmod +x -- "$DEST"
  echo "Installed: $DEST"
fi

# 2) Default backup folder (only if not set yet)
if [[ -s $SETTINGS ]]; then
  echo "Default backup folder already set: $(head -n 1 -- "$SETTINGS")"
else
  read -rep "Default backup folder for the .git [Enter = $HOME/git_toggle_backup]: " b || b=""
  b=${b:-$HOME/git_toggle_backup}
  b=${b/#\~/$HOME}
  b=$(realpath -m -- "$b")
  mkdir -p -- "$CONF_DIR"
  printf '%s\n' "$b" > "$SETTINGS"
  echo "Default backup folder: $b (saved in $SETTINGS)"
fi

# 3) PATH
case ":$PATH:" in
  *":$BIN_DIR:"*)
    echo "$BIN_DIR is already in your PATH." ;;
  *)
    line='export PATH="$HOME/.local/bin:$PATH"'
    if grep -qxF -- "$line" "$HOME/.bashrc" 2>/dev/null; then
      echo "$BIN_DIR is already added in ~/.bashrc (open a new terminal)."
    elif ask_yes "$BIN_DIR is not in your PATH. Add it to ~/.bashrc?"; then
      printf '\n# git_toggle\n%s\n' "$line" >> "$HOME/.bashrc"
      echo "Added to ~/.bashrc. Open a new terminal (or run: source ~/.bashrc)."
    else
      echo "PATH not changed. Run it with: $DEST"
    fi ;;
esac

echo
echo "Done. Type: gitog        (then ADD to register your first .git)"
