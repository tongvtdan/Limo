#!/bin/sh
# Checks the Blood engine, then assembles and signs dist/Limo.app.
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"
app=../dist/Limo.app
expected_blood=0.0.28
actual_blood=$(blood --version | awk 'NR == 1 {print $2}')
if [ "$actual_blood" != "$expected_blood" ]; then
    printf 'Build requires Blood %s (found %s). See CONTRIBUTING.md.\n' "$expected_blood" "${actual_blood:-none}" >&2
    exit 1
fi
mkdir -p "$app/Contents/MacOS"
blood check
blood lint
blood test
blood build -o "$app/Contents/MacOS/quota"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos15.0 shell/*.swift -o "$app/Contents/MacOS/Limo"
cp Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources"
cp brand/Limo/Limo.icns brand/Limo/LimoTemplate.svg brand/Limo/Limo-Logo-on-light.png brand/Limo/Limo-Logo-on-dark.png "$app/Contents/Resources/"
# Do not ship vendor artwork. Reject previously built bundles that contain it.
if [ -e "$app/Contents/Resources/logos" ]; then
    printf 'Build into a fresh source folder: this bundle contains legacy provider logos.\n' >&2
    exit 1
fi
codesign --force --sign - "$app/Contents/MacOS/quota"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "built $(cd ../dist && pwd)/Limo.app"