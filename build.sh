#!/bin/bash
set -e

APP_NAME="Glimpse"
APP_DIR="$APP_NAME.app"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "Building $APP_NAME..."

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

swiftc -O main.swift -o "$APP_DIR/Contents/MacOS/$APP_NAME"

cp Info.plist "$APP_DIR/Contents/Info.plist"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

echo ""
echo "Built: $APP_DIR"
echo ""
echo "To install:"
echo "  mv \"$APP_DIR\" /Applications/"
