#!/bin/sh
# Builds, runs the failure tests, then installs to ~/Applications and relaunches.
set -eu
cd "$(dirname "$0")"
app="$HOME/Applications/Limo.app"
bundle_id=$(plutil -extract CFBundleIdentifier raw -o - Info.plist)
if [ -L "$app" ] || { [ -e "$app" ] &&
    [ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null || true)" != "$bundle_id" ]; }; then
    printf 'Install destination is occupied by a different app: %s\nMove it aside before installing Limo.\n' "$app" >&2
    exit 1
fi
sh build.sh
/usr/bin/python3 -B integration.py

# Stage the complete bundle first; do not merge old executable or resource files.
mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.limo-install.XXXXXXXX")
ditto ../dist/Limo.app "$stage/Limo.app"
codesign --verify --deep --strict "$stage/Limo.app"
test ! -L "$app"
if [ -e "$app" ]; then
    test "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" = "$bundle_id"
    exe="$app/Contents/MacOS/Limo"
    # Restrict termination to this user's exact installed executable, never test runs.
    /usr/bin/python3 -B - "$exe" <<'PY'
import os, re, signal, subprocess, sys, time
pattern = '^' + re.escape(sys.argv[1]) + '$'
def running():
    p = subprocess.run(['pgrep', '-u', str(os.getuid()), '-f', pattern], capture_output=True, text=True)
    if p.returncode not in (0, 1): raise SystemExit(p.stderr)
    return [int(pid) for pid in p.stdout.split()]
for pid in running():
    os.kill(pid, signal.SIGTERM)
for _ in range(50):
    if not running(): break
    time.sleep(0.1)
else: raise SystemExit('Application still running; installation cancelled.')
PY
    # Preserve the directory identity for macOS bookmarks on reinstall.
    mkdir "$stage/previous"
    mv "$app/Contents" "$stage/previous/Contents"
    if ! mv "$stage/Limo.app/Contents" "$app/Contents"; then
        mv "$stage/previous/Contents" "$app/Contents"
        open "$app"
        exit 1
    fi
    rmdir "$stage/Limo.app"
    touch "$app"
else
    mv "$stage/Limo.app" "$app"
fi
codesign --verify --deep --strict "$app"
open "$app"
if [ -d "$stage/previous" ]; then
    backup=$(mktemp -d "${TMPDIR:-$HOME/Library/Caches}/Limo-rollback.XXXXXXXX")
    mv "$stage/previous" "$backup/previous"
    echo "Previous bundle retained at $backup/previous"
fi
rmdir "$stage"