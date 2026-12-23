#!/bin/zsh
# Builds HoverDock and launches the real app bundle. `--release` builds the Release configuration.
# Builds go through the shared build slot and DerivedData stays outside this SMB folder.
#   script/build_and_run.sh [--release] [app arguments…]
set -eu
cd "$(dirname "$0")/.."
config=Debug
if [ "${1:-}" = "--release" ]; then config=Release; shift; fi
script/build.sh "$config" >/dev/null || { script/build.sh "$config"; exit 1; }
app="$HOME/Library/Developer/Xcode/DerivedData/HoverDock-local/Build/Products/$config/HoverDock.app"
pkill -x HoverDock 2>/dev/null || true
open -n "$app" --args "$@"
echo "Launched $app"
