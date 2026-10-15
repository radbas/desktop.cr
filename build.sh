#!/usr/bin/env sh
# Release build for Linux and macOS. On Windows use build.bat.
#   Linux: build/<id>, build/<id>.desktop, build/<id>.png
#   macOS: build/<name>.app
set -e
cd "$(dirname "$0")"

# from src/app_info.cr
value() { sed -n "s/^$1 *= *\"\(.*\)\"\$/\1/p" src/app_info.cr; }
APP_NAME=$(value APP_NAME)
APP_ID=$(value APP_ID)
BUNDLE_ID=$(value BUNDLE_ID)
VERSION=$(shards version)

# the page is embedded at compile time
(cd view && pnpm install --frozen-lockfile && pnpm build)

shards install --production

if [ "$(uname)" = "Darwin" ]; then
  # the webview shard links `-lwebview.o` on macOS but only builds ext/webview.o
  ar rcs lib/webview/ext/libwebview.o.a lib/webview/ext/webview.o
fi

mkdir -p build
crystal build --release src/main.cr -o "build/$APP_ID"

if [ "$(uname)" = "Darwin" ]; then
  APP="build/$APP_NAME.app"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  mv "build/$APP_ID" "$APP/Contents/MacOS/$APP_ID"

  ICONSET="build/app.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z $size $size src/assets/app.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) src/assets/app.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/app.icns"
  rm -rf "$ICONSET"

  cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$APP_ID</string>
  <key>CFBundleIconFile</key><string>app</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

  # ad-hoc signature, enough to run locally; distributing needs a
  # Developer ID certificate and notarization
  codesign --force --sign - "$APP"
  echo "built $APP"
else
  cp src/assets/app.png "build/$APP_ID.png"
  cat > "build/$APP_ID.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$APP_NAME
Exec=$APP_ID
Icon=$APP_ID
Categories=Utility;
StartupWMClass=$APP_ID
EOF
  echo "built build/$APP_ID (+ .desktop, .png)"
fi
