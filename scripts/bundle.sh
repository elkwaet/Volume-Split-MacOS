#!/usr/bin/env bash
# Builds a universal (arm64 + x86_64) "Volume Split.app" and signs it ad hoc.
#
# Usage:  scripts/bundle.sh [--zip]
#   --zip           also create dist/VolumeSplit-<version>.zip and print its SHA-256
# Environment:
#   SIGN_IDENTITY   codesign identity (default "-", ad hoc). Use a local self-signed
#                   certificate during development so the audio permission is kept
#                   across rebuilds.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Volume Split"
EXECUTABLE="VolumeSplit"
BUNDLE_ID="io.github.elkwaet.VolumeSplit"
IDENTITY="${SIGN_IDENTITY:--}"
DIST="dist"
APP="$DIST/$APP_NAME.app"

VERSION="$(tr -d '[:space:]' < VERSION)"
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]$ ]]; then
    echo "Invalid VERSION '$VERSION': expected x.y with y between 0 and 9." >&2
    exit 1
fi

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Build each architecture on its own and merge the results:
# this works with the Command Line Tools alone (no Xcode needed).
binaries=()
for arch in arm64 x86_64; do
    echo "Building $arch..."
    swift build -c release --arch "$arch" -q
    bin_dir="$(swift build -c release --arch "$arch" --show-bin-path)"
    binaries+=("$bin_dir/$EXECUTABLE")
done
lipo -create "${binaries[@]}" -output "$APP/Contents/MacOS/$EXECUTABLE"

sed "s/__VERSION__/$VERSION/g" Resources/Info.plist.in > "$APP/Contents/Info.plist"

codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict "$APP"

echo "Built $APP (version $VERSION, architectures: $(lipo -archs "$APP/Contents/MacOS/$EXECUTABLE"))"

if [[ "${1:-}" == "--zip" ]]; then
    zip_path="$DIST/VolumeSplit-$VERSION.zip"
    ditto -c -k --keepParent "$APP" "$zip_path"
    echo "Created $zip_path"
    shasum -a 256 "$zip_path"
fi
