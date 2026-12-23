#!/bin/zsh
# Runs HoverDock's tests: the core package (Swift Testing, headless) and the app's unit tests (hosted in
# the app, which stays inert under tests). Heavy builds go through the shared build slot.
set -u
cd "$(dirname "$0")/.."
echo "== HoverDockCore"
(cd Packages/HoverDockCore && swift test 2>&1 | tail -3) || exit 1
echo "== HoverDock app tests"
log="${TMPDIR:-/tmp}/hoverdock-test.log"
slot="${BUILD_SLOT:-}"
cmd=(xcodebuild -project HoverDock.xcodeproj -scheme HoverDock -configuration Debug
     -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/HoverDock-local" -allowProvisioningUpdates test)
if [ -x "$slot" ]; then "$slot" HoverDock -- "${cmd[@]}" > "$log" 2>&1; else "${cmd[@]}" > "$log" 2>&1; fi
code=$?
grep -E "✔|✘|passed|failed|skipped|error:" "$log" | grep -v "^Test Suite\|SourcePackages" | tail -30
echo "App tests exit $code (log: $log)"
exit $code
