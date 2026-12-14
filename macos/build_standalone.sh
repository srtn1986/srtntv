#!/bin/bash
# ============================================================
#  SRTN TV - baska Mac'e tasinabilir, kendi Python'unu iceren paket
#  Kullanim:  bash macos/build_standalone.sh [cikti_klasoru]
#  Sonuc:     <cikti>/SRTN TV.app  ve  <cikti>/SRTN-TV-macOS.zip  (AirDrop icin)
#  Hedef Mac'te Homebrew/Python gerekmez; yalnizca VLC gerekir.
#  Not: Bu Mac'in islemci mimarisi icin derlenir (Apple Silicon -> arm64).
# ============================================================
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$REPO/dist}"
BUILD="$(mktemp -d)"
BREW_PY=/opt/homebrew/bin/python3

echo "Derleme ortami hazirlaniyor..."
"$BREW_PY" -m venv "$BUILD/venv"
"$BUILD/venv/bin/pip" install -q --disable-pip-version-check pyinstaller pywebview

echo "Paketleniyor..."
cd "$REPO"
"$BUILD/venv/bin/pyinstaller" --noconfirm --clean --windowed \
  --name "SRTN TV" \
  --icon "$REPO/macos/AppIcon.icns" \
  --osx-bundle-identifier com.srtn.srtntv \
  --add-data "$REPO/ui:ui" \
  --distpath "$BUILD/dist" --workpath "$BUILD/work" --specpath "$BUILD" \
  "$REPO/srtntv_app.py" >/dev/null

APP="$BUILD/dist/SRTN TV.app"
PL="$APP/Contents/Info.plist"
PB=/usr/libexec/PlistBuddy
VER="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo dev)"
$PB -c "Set :CFBundleDisplayName SRTN TV" "$PL" 2>/dev/null || $PB -c "Add :CFBundleDisplayName string SRTN TV" "$PL"
$PB -c "Set :CFBundleShortVersionString 3" "$PL" 2>/dev/null || $PB -c "Add :CFBundleShortVersionString string 3" "$PL"
$PB -c "Delete :CFBundleVersion" "$PL" 2>/dev/null || true
$PB -c "Add :CFBundleVersion string $VER" "$PL"
$PB -c "Delete :NSAppTransportSecurity" "$PL" 2>/dev/null || true
$PB -c "Add :NSAppTransportSecurity dict" \
    -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoads bool true" \
    -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoadsInWebContent bool true" "$PL"
$PB -c "Delete :LSMinimumSystemVersion" "$PL" 2>/dev/null || true
$PB -c "Add :LSMinimumSystemVersion string 11.0" "$PL"

codesign --force --deep -s - "$APP"

mkdir -p "$OUT"
rm -rf "$OUT/SRTN TV.app" "$OUT/SRTN-TV-macOS.zip"
ditto "$APP" "$OUT/SRTN TV.app"
ditto -c -k --keepParent "$OUT/SRTN TV.app" "$OUT/SRTN-TV-macOS.zip"
rm -rf "$BUILD"
echo "Tamam:"
echo "  $OUT/SRTN TV.app"
echo "  $OUT/SRTN-TV-macOS.zip"
