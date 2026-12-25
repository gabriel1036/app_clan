#!/bin/bash
# Packages a universal (Apple silicon + Intel) App Clan for download into "build/release/".
# Does not touch "build/App Clan.app" or a running App Clan. Not notarized by Apple.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
out="build/release"
app="$out/App Clan.app"
rm -rf "$out"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# The two builds use separate folders, so they can run at the same time.
build() {
  # The prefix map keeps this Mac's folder names out of the published binary.
  swift build -c release --product AppClan --triple "$1-apple-macosx14.0" --scratch-path ".build/package-$1" \
    -Xswiftc -file-prefix-map -Xswiftc "$root=."
}
binary() { echo "$(swift build -c release --triple "$1-apple-macosx14.0" --scratch-path ".build/package-$1" --show-bin-path)/AppClan"; }
build arm64 & arm=$!
build x86_64 & intel=$!
wait "$arm"
wait "$intel"
slices=("$(binary arm64)" "$(binary x86_64)")
lipo -create "${slices[@]}" -output "$app/Contents/MacOS/AppClan"
strip -S -x "$app/Contents/MacOS/AppClan"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
name="${APPCLAN_SIGN_IDENTITY:-App Clan Local Signing}"
identity=$(security find-identity -p codesigning | awk -v n="\"$name\"" 'index($0, n) { print $2; exit }')
codesign --force --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "App Clan" -srcfolder "$stage" -format UDZO "$out/AppClan-$version.dmg"
echo "OK: $out/AppClan-$version.dmg"
