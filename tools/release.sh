#!/bin/sh
# Build the Windows and Mac downloads into export/:
#   export/Flagline-windows.zip  (Flagline.exe, everything embedded)
#   export/Flagline-mac.zip      (Flagline.app, universal, ad-hoc signed)
# Needs Godot 4.7 as `godot` and its export templates
# (Godot editor: Editor > Manage Export Templates > Download and Install).
set -e
cd "$(dirname "$0")/.."
rm -rf export
mkdir -p export/windows export/mac
godot --headless --import >/dev/null 2>&1 || true
godot --headless --export-release "Windows" export/windows/Flagline.exe
godot --headless --export-release "macOS" export/mac/Flagline.zip
(cd export/windows && zip -q -r ../Flagline-windows.zip Flagline.exe)
mv export/mac/Flagline.zip export/Flagline-mac.zip
ls -lh export/*.zip
