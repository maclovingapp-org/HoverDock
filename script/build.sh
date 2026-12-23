#!/bin/zsh
# Builds HoverDock through the shared build slot (see ../.parallel-build/RUN-NOTES.md), outside this SMB
# folder. Usage: script/build.sh [Debug|Release] [extra xcodebuild args…]; prints errors and warnings.
set -u
cd "$(dirname "$0")/.."
config="${1:-Debug}"; shift 2>/dev/null || true
log="${TMPDIR:-/tmp}/hoverdock-build-$config.log"
slot="${BUILD_SLOT:-}"
cmd=(xcodebuild -project HoverDock.xcodeproj -scheme HoverDock -configuration "$config"
     -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HoverDock-local" -allowProvisioningUpdates "$@" build)
if [ -x "$slot" ]; then "$slot" HoverDock -- "${cmd[@]}" > "$log" 2>&1; else "${cmd[@]}" > "$log" 2>&1; fi
code=$?
grep -E "(error|warning):" "$log" | grep -v "SourcePackages/checkouts" | sort -u
echo "Build $config exit $code (log: $log)"
exit $code
