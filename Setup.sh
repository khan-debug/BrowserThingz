#!/usr/bin/env bash
# BrowserThingz for Linux - bootstrap.
#   bash <(curl -fsSL https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main/setup.sh)
#   curl -fsSL <url>/setup.sh | bash -s -- --install LibreWolf --debloat Brave --password-manager KeePassXC
# Run as your normal user. sudo is used only for the steps that need it.
set -euo pipefail

BASE="https://raw.githubusercontent.com/khan-debug/BrowserThingz/refs/heads/main"
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

if [ "$(uname -s)" != "Linux" ]; then
    echo "This is the Linux version. On Windows use Setup.ps1." >&2
    exit 1
fi

# --- python3 is the only dependency ---
if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 not found - installing it..."
    . /etc/os-release
    case " ${ID:-} ${ID_LIKE:-} " in
        *" arch "*)                 $SUDO pacman -S --noconfirm --needed python ;;
        *" debian "*|*" ubuntu "*)  $SUDO apt-get update && $SUDO apt-get install -y python3 ;;
        *" fedora "*|*" rhel "*)    $SUDO dnf install -y python3 ;;
        *) echo "Unsupported distro. Install python3 manually." >&2; exit 1 ;;
    esac
fi

# --- get the program: local copy next to this script, else download ---
if [ -n "$SELF_DIR" ] && [ -f "$SELF_DIR/browserthingz.py" ]; then
    PY="$SELF_DIR/browserthingz.py"
else
    TMP="$(mktemp -d)"
    PY="$TMP/browserthingz.py"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$BASE/browserthingz.py" -o "$PY"
    else
        wget -qO "$PY" "$BASE/browserthingz.py"
    fi
fi

# menus read from the terminal even when this script was piped in
if [ ! -t 0 ] && [ -r /dev/tty ]; then
    exec python3 "$PY" "$@" </dev/tty
fi
exec python3 "$PY" "$@"
