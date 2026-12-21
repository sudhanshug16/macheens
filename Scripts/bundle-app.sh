#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="macheens"
BUNDLE_ID="com.sudhanshug16.macheens"
BASE_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
VERSION="${BASE_VERSION}.0"
BUILD_NUMBER="1"
DIST_DIR="$ROOT_DIR/dist"
UNIVERSAL=false

SIGN_IDENTITY="${APPLE_SIGNING_IDENTITY:-}"
KEYCHAIN_PATH="${APPLE_KEYCHAIN_PATH:-}"
NOTARIZE_KEY="${ASC_API_KEY_PATH:-}"
NOTARIZE_KEY_ID="${ASC_KEY_ID:-}"
NOTARIZE_ISSUER="${ASC_ISSUER_ID:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="$2"
      shift 2
      ;;
    --build)
      BUILD_NUMBER="$2"
      shift 2
      ;;
    --dist-dir)
      DIST_DIR="$2"
      shift 2
      ;;
    --universal)
      UNIVERSAL=true
      shift
      ;;
    --sign-identity)
      SIGN_IDENTITY="$2"
      shift 2
      ;;
    --keychain)
      KEYCHAIN_PATH="$2"
      shift 2
      ;;
    --notarize-key)
      NOTARIZE_KEY="$2"
      shift 2
      ;;
    --notarize-key-id)
      NOTARIZE_KEY_ID="$2"
      shift 2
      ;;
    --notarize-issuer)
      NOTARIZE_ISSUER="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

NOTARIZE_ENABLED=false
if [[ -n "$NOTARIZE_KEY" || -n "$NOTARIZE_KEY_ID" || -n "$NOTARIZE_ISSUER" ]]; then
  if [[ -z "$SIGN_IDENTITY" || "$SIGN_IDENTITY" == "-" ]]; then
    echo "Error: notarization requires a Developer ID --sign-identity." >&2
    exit 1
  fi
  if [[ -z "$NOTARIZE_KEY" || -z "$NOTARIZE_KEY_ID" || -z "$NOTARIZE_ISSUER" ]]; then
    echo "Error: --notarize-key, --notarize-key-id, and --notarize-issuer must all be provided together." >&2
    exit 1
  fi
  if [[ ! -f "$NOTARIZE_KEY" ]]; then
    echo "Error: notarization API key file not found at $NOTARIZE_KEY" >&2
    exit 1
  fi
  NOTARIZE_ENABLED=true
fi

mkdir -p "$DIST_DIR"

echo "==> Building ${APP_NAME} v${VERSION} (build ${BUILD_NUMBER})..."
cd "$ROOT_DIR"

if [[ "$UNIVERSAL" == true ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN_PATH="$ROOT_DIR/.build/apple/Products/Release/${APP_NAME}"
else
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Expected binary not found at: $BIN_PATH" >&2
  exit 1
fi

APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"

# Generate AppIcon.icns
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ICONSET_DIR="$TMP_DIR/AppIcon.iconset"
swift "$ROOT_DIR/Scripts/generate-icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

KEYCHAIN_ARGS=()
if [[ -n "$KEYCHAIN_PATH" ]]; then
  KEYCHAIN_ARGS+=(--keychain "$KEYCHAIN_PATH")
fi

if [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
  echo "==> Signing ${APP_BUNDLE} with Developer ID (Hardened Runtime, no App Sandbox)..."
  codesign \
    --force \
    --deep \
    --options runtime \
    --timestamp \
    ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} \
    --sign "$SIGN_IDENTITY" \
    "$APP_BUNDLE"

  echo "==> Verifying app signature..."
  codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

  if [[ "$NOTARIZE_ENABLED" == true ]]; then
    APP_NOTARIZE_ZIP="$TMP_DIR/${APP_NAME}-notarize.zip"
    echo "==> Submitting ${APP_BUNDLE} for notarization..."
    ditto -c -k --keepParent "$APP_BUNDLE" "$APP_NOTARIZE_ZIP"
    xcrun notarytool submit "$APP_NOTARIZE_ZIP" \
      --key "$NOTARIZE_KEY" \
      --key-id "$NOTARIZE_KEY_ID" \
      --issuer "$NOTARIZE_ISSUER" \
      --wait

    echo "==> Stapling and validating ${APP_BUNDLE}..."
    xcrun stapler staple "$APP_BUNDLE"
    xcrun stapler validate "$APP_BUNDLE"
    spctl --assess --type exec --verbose "$APP_BUNDLE"
  fi
else
  echo "==> Ad-hoc code signing ${APP_BUNDLE} (local fallback)..."
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

ZIP_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-macos.zip"
DMG_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-macos.dmg"
rm -f "$ZIP_PATH" "$DMG_PATH"

echo "==> Packaging ${ZIP_PATH}..."
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> Packaging ${DMG_PATH}..."
DMG_STAGE="$TMP_DIR/dmg-stage"
mkdir -p "$DMG_STAGE"
cp -R "$APP_BUNDLE" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"
hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

if [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
  echo "==> Signing ${DMG_PATH} with Developer ID..."
  codesign \
    --force \
    --timestamp \
    ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} \
    --sign "$SIGN_IDENTITY" \
    "$DMG_PATH"

  codesign --verify --verbose=2 "$DMG_PATH"

  if [[ "$NOTARIZE_ENABLED" == true ]]; then
    echo "==> Submitting ${DMG_PATH} for notarization..."
    xcrun notarytool submit "$DMG_PATH" \
      --key "$NOTARIZE_KEY" \
      --key-id "$NOTARIZE_KEY_ID" \
      --issuer "$NOTARIZE_ISSUER" \
      --wait

    echo "==> Stapling and validating ${DMG_PATH}..."
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
  fi
fi

echo "==> Generating SHA256SUMS.txt..."
(
  cd "$DIST_DIR"
  shasum -a 256 "$(basename "$ZIP_PATH")" "$(basename "$DMG_PATH")" > SHA256SUMS.txt
)

echo "==> Done! Artifacts in ${DIST_DIR}:"
ls -lh "$ZIP_PATH" "$DMG_PATH" "$DIST_DIR/SHA256SUMS.txt"
