#!/usr/bin/env bash
# Builds a universal (arm64 + x86_64) "VolumeSplit.app" and signs it ad hoc.
#
# Usage:  scripts/bundle.sh [--zip] [--dmg]
#   --zip           also create dist/VolumeSplit-<version>.zip and print its SHA-256
#   --dmg           also create dist/VolumeSplit-<version>.dmg, a disk image with the app
#                   and a shortcut to /Applications, to install by dragging
# Environment:
#   DIST_DIR        output folder (default "dist"). Use another folder to build without
#                   replacing an app that is running from dist.
#   SIGN_IDENTITY   codesign identity (default "-", ad hoc). Use a local self-signed
#                   certificate during development so the audio permission is kept
#                   across rebuilds.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Volume Split"        # name shown to the user (Launchpad, Spotlight, disk image)
BUNDLE_NAME="VolumeSplit"      # file name of the app: no space
EXECUTABLE="VolumeSplit"
BUNDLE_ID="io.github.elkwaet.VolumeSplit"
IDENTITY="${SIGN_IDENTITY:--}"
DIST="${DIST_DIR:-dist}"
APP="$DIST/$BUNDLE_NAME.app"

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

# Application icon: drop a 1024 x 1024 PNG in Resources/AppIcon.png and it is turned into
# an .icns file. Without it the app simply keeps the generic macOS icon.
if [[ -f Resources/AppIcon.png ]]; then
    width="$(sips -g pixelWidth Resources/AppIcon.png | awk '/pixelWidth/ {print $2}')"
    height="$(sips -g pixelHeight Resources/AppIcon.png | awk '/pixelHeight/ {print $2}')"
    if [[ "$width" != "$height" || "$width" -lt 1024 ]]; then
        echo "Resources/AppIcon.png must be square and at least 1024 x 1024 (it is ${width} x ${height})." >&2
        exit 1
    fi
    iconset="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$iconset"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" Resources/AppIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
        sips -z "$((size * 2))" "$((size * 2))" Resources/AppIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$APP/Contents/Resources/AppIcon.icns"
    rm -rf "$(dirname "$iconset")"
fi

# Menu bar icon (optional): a black shape on a transparent background, 18 points high.
# Resources/MenuBarIcon.png is the 1x image (18 px) and MenuBarIcon@2x.png the 2x one (36 px).
for name in MenuBarIcon.png MenuBarIcon@2x.png; do
    if [[ -f "Resources/$name" ]]; then
        cp "Resources/$name" "$APP/Contents/Resources/$name"
    fi
done

codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --strict "$APP"

echo "Built $APP (version $VERSION, architectures: $(lipo -archs "$APP/Contents/MacOS/$EXECUTABLE"))"

for option in "$@"; do
    case "$option" in
        --zip)
            zip_path="$DIST/VolumeSplit-$VERSION.zip"
            ditto -c -k --keepParent "$APP" "$zip_path"
            echo "Created $zip_path"
            shasum -a 256 "$zip_path"
            ;;
        --dmg)
            dmg_path="$DIST/VolumeSplit-$VERSION.dmg"
            staging="$(mktemp -d)"
            ditto "$APP" "$staging/$BUNDLE_NAME.app"
            ln -s /Applications "$staging/Applications"
            hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$staging" \
                -fs HFS+ -format UDZO -ov "$dmg_path"
            rm -rf "$staging"
            echo "Created $dmg_path"
            shasum -a 256 "$dmg_path"
            ;;
        *)
            echo "Unknown option $option" >&2
            exit 2
            ;;
    esac
done
