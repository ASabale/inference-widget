#!/usr/bin/env bash
# Build build/InferenceWidget.app (arm64, ad-hoc signed).
#
# Usage: scripts/build-app.sh [--zip] [--install]
#   --zip      also write build/InferenceWidget-<version>-arm64.zip
#   --install  copy the app to /Applications (replacing an existing copy)
#
# Environment:
#   VERSION   version string (default: `git describe --tags` without leading v, else 0.1.0)
#   SDKROOT   honored by swift build if set; otherwise the default SDK is used
set -euo pipefail

APP_NAME="InferenceWidget"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"

DO_ZIP=0
DO_INSTALL=0
for arg in "$@"; do
  case "$arg" in
    --zip) DO_ZIP=1 ;;
    --install) DO_INSTALL=1 ;;
    -h|--help)
      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "error: unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

cd "$ROOT"

if [[ -z "${VERSION:-}" ]]; then
  VERSION="$(git describe --tags 2>/dev/null || true)"
  VERSION="${VERSION#v}"
  [[ -n "$VERSION" ]] || VERSION="0.1.0"
fi
echo "==> Version: $VERSION"

if [[ -n "${SDKROOT:-}" ]]; then
  echo "==> Using SDKROOT=$SDKROOT"
  export SDKROOT
fi

echo "==> swift build -c release --arch arm64"
if swift build -c release --arch arm64; then
  BIN="$(swift build -c release --arch arm64 --show-bin-path)/$APP_NAME"
else
  # Some Command Line Tools installs ship a broken swift-package; fall back to plain swiftc.
  echo "==> swift build failed; falling back to swiftc"
  mkdir -p "$BUILD_DIR/swiftc"
  BIN="$BUILD_DIR/swiftc/$APP_NAME"
  swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -parse-as-library \
    "$ROOT"/Sources/InferenceWidget/*.swift -o "$BIN"
fi
if [[ ! -x "$BIN" ]]; then
  echo "error: built executable not found at $BIN" >&2
  exit 1
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
sed "s/__VERSION__/$VERSION/g" "$ROOT/packaging/Info.plist" > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> Ad-hoc codesigning"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --verbose=1 "$APP"

if [[ "$DO_ZIP" -eq 1 ]]; then
  ZIP="$BUILD_DIR/$APP_NAME-$VERSION-arm64.zip"
  echo "==> Creating $ZIP"
  rm -f "$ZIP"
  (cd "$BUILD_DIR" && ditto -c -k --keepParent "$APP_NAME.app" "$ZIP")
fi

if [[ "$DO_INSTALL" -eq 1 ]]; then
  DEST="/Applications/$APP_NAME.app"
  if [[ -e "$DEST" ]]; then
    echo "==> Removing existing $DEST"
    rm -rf "$DEST"
  fi
  echo "==> Copying $APP -> $DEST"
  ditto "$APP" "$DEST"
  echo "==> Installed. Launch with: open \"$DEST\""
fi

echo "==> Done: $APP"
