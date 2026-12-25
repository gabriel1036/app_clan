#!/bin/bash
# Builds "build/App Clan.app" for local use. Signs with the certificate named below if this Mac
# has it, so macOS keeps the app's permissions between builds; otherwise signs ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product AppClan
app="build/App Clan.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/AppClan "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
name="${APPCLAN_SIGN_IDENTITY:-App Clan Local Signing}"
identity=$(security find-identity -p codesigning | awk -v n="\"$name\"" 'index($0, n) { print $2; exit }')
codesign --force --sign "${identity:--}" "$app"
if [ -n "$identity" ]; then echo "Signed: $name"; else echo "Signed: ad hoc"; fi
echo "OK: $app"

# If App Clan is running, quit it normally (so it shows the group's apps again) and open the new build.
if pgrep -x AppClan >/dev/null; then
  osascript -l JavaScript >/dev/null <<'JS'
ObjC.import("AppKit");
const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier("dev.appclan.mac");
for (let i = 0; i < apps.count; i++) apps.objectAtIndex(i).terminate;
JS
  for _ in {1..20}; do pgrep -x AppClan >/dev/null || break; sleep 0.5; done
  if pgrep -x AppClan >/dev/null; then
    echo "App Clan did not quit; quit it yourself, then open: $app" >&2
    exit 1
  fi
  open "$app"
  echo "Reopened: $app"
fi
