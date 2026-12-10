#!/bin/bash
#
# Remove File Converter: the Quick Action and the installed scripts.
# Homebrew packages are left alone, because other apps may use them.
#
# Usage: bash uninstall.sh

set -euo pipefail

SERVICE_NAME="Convert File"
APP_DIR="$HOME/Library/Application Support/FileConverter"
WORKFLOW="$HOME/Library/Services/$SERVICE_NAME.workflow"

removed=0

if [ -e "$WORKFLOW" ]; then
  if grep -q "Application Support/FileConverter/convert.sh" "$WORKFLOW/Contents/document.wflow" 2>/dev/null; then
    rm -rf "$WORKFLOW"
    echo "Removed the \"$SERVICE_NAME\" Quick Action."
    removed=1
  else
    echo "Left \"$WORKFLOW\" alone: it wasn't made by install.sh."
  fi
fi

if [ -d "$APP_DIR" ]; then
  rm -rf "$APP_DIR"
  echo "Removed $APP_DIR"
  removed=1
fi

/System/Library/CoreServices/pbs -update >/dev/null 2>&1 || true

if [ "$removed" -eq 0 ]; then
  echo "File Converter wasn't installed. Nothing to remove."
fi

cat <<MSG

The log file, if you want to delete it too: ~/Library/Logs/FileConverter.log
To remove the Homebrew tools as well (only if nothing else needs them):
  brew uninstall imagemagick poppler
  brew uninstall --cask libreoffice
MSG
