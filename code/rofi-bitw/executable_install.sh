#!/usr/bin/env bash
# install.sh [email] — link codes into ~/bin and point rbw at the rofi pinentry.
# Safe to run again. Pass your Bitwarden email the first time.
set -euo pipefail

DIR=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
BIN=${CODES_BIN_DIR:-$HOME/bin}
EMAIL=${1:-}
NEVER_LOCK=31536000 # one year; rbw has no "never", and the agent stops at logout anyway

chmod +x "$DIR/codes" "$DIR/pinentry-rofi"

# Keep whatever was at ~/bin/codes before (the old bwmenu wrapper).
mkdir -p "$BIN"
if [[ -e $BIN/codes && ! -L $BIN/codes ]]; then
  mkdir -p "$DIR/legacy"
  mv "$BIN/codes" "$DIR/legacy/codes.$(date +%Y%m%d-%H%M%S)"
  echo "Moved the old $BIN/codes into $DIR/legacy/"
fi
ln -sfn "$DIR/codes" "$BIN/codes"
echo "Linked $BIN/codes -> $DIR/codes"

missing=()
for cmd in rofi rbw wl-copy wl-paste wtype notify-send jq; do
  command -v "$cmd" >/dev/null || missing+=("$cmd")
done
if ((${#missing[@]})); then
  echo "Missing programs: ${missing[*]}"
  echo "Install them (rbw: sudo pacman -S rbw), then run this script again."
  exit 1
fi

rbw config set pinentry "$DIR/pinentry-rofi"
rbw config set lock_timeout "$NEVER_LOCK"
[[ -n $EMAIL ]] && rbw config set email "$EMAIL"
echo "Configured rbw: rofi pinentry, vault stays unlocked until logout."

if [[ $(rbw config show | jq -r '.email // empty') == "" ]]; then
  echo "No Bitwarden email set yet. Run: $0 you@example.com"
  exit 1
fi

echo "Done. Run 'codes' (or 'rbw unlock') to log in with your master password."
