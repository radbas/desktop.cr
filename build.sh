#!/usr/bin/env sh
# Release build for Linux and macOS. On Windows use build.bat.
set -e
cd "$(dirname "$0")"

shards install --production

if [ "$(uname)" = "Darwin" ]; then
  # the webview shard links `-lwebview.o` on macOS but only builds ext/webview.o
  ar rcs lib/webview/ext/libwebview.o.a lib/webview/ext/webview.o
fi

mkdir -p build
crystal build --release src/main.cr -o build/app
echo "built build/app"
