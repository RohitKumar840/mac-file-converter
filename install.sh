#!/bin/bash
#
# Install File Converter:
#   1. Homebrew tools: ImageMagick, Poppler, Python and LibreOffice
#   2. The scripts, in ~/Library/Application Support/FileConverter
#   3. A Python virtual environment there, with python-pptx and Pillow
#   4. The "Convert File" Quick Action, in ~/Library/Services
#
# Usage: bash install.sh [--skip-brew]
#   --skip-brew   don't install or update Homebrew packages

set -euo pipefail

SERVICE_NAME="Convert File"
APP_DIR="$HOME/Library/Application Support/FileConverter"
SERVICES_DIR="$HOME/Library/Services"
WORKFLOW="$SERVICES_DIR/$SERVICE_NAME.workflow"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

skip_brew=0
for arg in "$@"; do
  case $arg in
    --skip-brew) skip_brew=1 ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die()  { printf '\n\033[31mError:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "File Converter only runs on macOS."

# Homebrew lives in /opt/homebrew on Apple silicon and /usr/local on Intel.
for prefix in /opt/homebrew /usr/local; do
  if [ -x "$prefix/bin/brew" ]; then
    eval "$("$prefix/bin/brew" shellenv)"
    break
  fi
done

# ----------------------------------------------------------- 1. Homebrew --
if [ "$skip_brew" -eq 0 ]; then
  if ! command -v brew >/dev/null 2>&1; then
    die "Homebrew isn't installed. Install it from https://brew.sh, then run this again."
  fi

  step "Installing ImageMagick, Poppler and Python with Homebrew"
  # Poppler is a formula (brew install poppler), not a cask.
  brew install imagemagick poppler python

  step "Checking for LibreOffice"
  if [ -d /Applications/LibreOffice.app ] || [ -d "$HOME/Applications/LibreOffice.app" ]; then
    echo "LibreOffice is already installed."
  else
    brew install --cask libreoffice
  fi
fi

# Pick a Python 3: Homebrew's first, then the system one.
PYTHON=""
for candidate in "$(command -v python3 || true)" /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
  if [ -n "$candidate" ] && [ -x "$candidate" ] && "$candidate" -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null; then
    PYTHON=$candidate
    break
  fi
done
[ -n "$PYTHON" ] || die "Python 3.9 or newer wasn't found. Run: brew install python"

# ------------------------------------------------------------ 2. Scripts --
step "Copying scripts to $APP_DIR"
mkdir -p "$APP_DIR"
cp "$REPO_DIR/src/convert.sh" "$REPO_DIR/src/make_pptx.py" "$REPO_DIR/requirements.txt" "$APP_DIR/"
chmod +x "$APP_DIR/convert.sh" "$APP_DIR/make_pptx.py"
xattr -d com.apple.quarantine "$APP_DIR/convert.sh" "$APP_DIR/make_pptx.py" 2>/dev/null || true

# ------------------------------------------------------- 3. Python venv --
# A private virtual environment avoids pip's "externally-managed-environment" error.
step "Setting up Python packages (python-pptx, Pillow)"
if [ ! -x "$APP_DIR/venv/bin/python" ]; then
  "$PYTHON" -m venv "$APP_DIR/venv"
fi
"$APP_DIR/venv/bin/python" -m pip install --quiet --upgrade pip
"$APP_DIR/venv/bin/python" -m pip install --quiet -r "$APP_DIR/requirements.txt"

# ------------------------------------------------------ 4. Quick Action --
step "Installing the \"$SERVICE_NAME\" Quick Action"
mkdir -p "$SERVICES_DIR"
if [ -e "$WORKFLOW" ]; then
  if grep -q "Application Support/FileConverter/convert.sh" "$WORKFLOW/Contents/document.wflow" 2>/dev/null; then
    rm -rf "$WORKFLOW"      # our own earlier install: replace it
  else
    backup="$HOME/Desktop/$SERVICE_NAME (old $(date +%Y%m%d-%H%M%S)).workflow"
    mv "$WORKFLOW" "$backup"
    echo "Moved your existing \"$SERVICE_NAME\" Quick Action to: $backup"
  fi
fi
# \$HOME is written literally so the action works for whoever runs it.
bash "$REPO_DIR/scripts/build_workflow.sh" "$WORKFLOW" '$HOME/Library/Application Support/FileConverter/convert.sh'

# Ask macOS to pick up the new Quick Action.
/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

step "Done!"
cat <<MSG
Right-click any file in Finder and choose:
  Quick Actions > $SERVICE_NAME
(On older macOS it's under Services > $SERVICE_NAME.)

If it doesn't show up, open System Settings > Keyboard > Keyboard Shortcuts >
Services (or Extensions > Finder) and make sure "$SERVICE_NAME" is ticked.

Log file: ~/Library/Logs/FileConverter.log
MSG
