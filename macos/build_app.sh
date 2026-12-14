#!/bin/bash
# ============================================================
#  SRTN TV - macOS uygulamasini kurar / gunceller
#  Kullanim:  bash macos/build_app.sh
#  - /Applications/SRTN TV.app olusturur (program dosyalari paketin icinde)
#  - pywebview ortamini ~/Library/Application Support/SRTN TV/venv icine kurar
#  - Ayarlar: ~/Library/Application Support/SRTN TV/config.json
#  Gerekenler: Homebrew Python (brew install python-tk), VLC
# ============================================================
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
APP="/Applications/SRTN TV.app"
SUPPORT="$HOME/Library/Application Support/SRTN TV"
VENV="$SUPPORT/venv"
BREW_PY=/opt/homebrew/bin/python3

if [ ! -x "$BREW_PY" ]; then
  echo "Homebrew Python bulunamadi. Once:  brew install python-tk" >&2
  exit 1
fi

mkdir -p "$SUPPORT"

# 1) pywebview ortami (Python surumu degistiyse yeniden kurulur)
VER="$("$BREW_PY" -c 'import sys;print("%d.%d"%sys.version_info[:2])')"
if [ ! -d "$VENV/lib/python$VER/site-packages/webview" ]; then
  echo "pywebview kuruluyor (Python $VER)..."
  rm -rf "$VENV"
  "$BREW_PY" -m venv "$VENV"
  "$VENV/bin/pip" install -q --disable-pip-version-check pywebview
fi

# 2) eski ayarlar (repo klasorundeki config.json) bir kez tasinir
if [ ! -f "$SUPPORT/config.json" ] && [ -f "$REPO/config.json" ]; then
  cp "$REPO/config.json" "$SUPPORT/config.json"
  echo "Ayarlar tasindi: $SUPPORT/config.json"
fi

# 3) uygulama paketi
echo "Uygulama olusturuluyor: $APP"
pkill -f "SRTN TV.app/Contents/MacOS/srtntv-python" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/app"
cp "$REPO/macos/AppIcon.icns" "$APP/Contents/Resources/"
cp "$REPO/srtntv_app.py" "$REPO/srtntv_mac.py" "$APP/Contents/Resources/app/"
cp -R "$REPO/ui" "$APP/Contents/Resources/app/ui"

APPVER="$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo dev)"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>SRTN TV</string>
  <key>CFBundleDisplayName</key><string>SRTN TV</string>
  <key>CFBundleIdentifier</key><string>com.srtn.srtntv</string>
  <key>CFBundleExecutable</key><string>SRTN TV</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>3</string>
  <key>CFBundleVersion</key><string>$APPVER</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key><true/>
    <key>NSAllowsArbitraryLoadsInWebContent</key><true/>
  </dict>
</dict>
</plist>
PLIST

cat > "$APP/Contents/MacOS/SRTN TV" <<'LAUNCH'
#!/bin/bash
# SRTN TV baslatici (macos/build_app.sh tarafindan olusturuldu)
HERE="$(cd "$(dirname "$0")" && pwd)"
RES="$HERE/../Resources/app"
SUPPORT="$HOME/Library/Application Support/SRTN TV"
CHK=/opt/homebrew/bin/python3   # kontroller icin GUI'siz Python

alert() { osascript -e "display alert \"SRTN TV\" message \"$1\" as critical" >/dev/null 2>&1; }
if [ ! -x "$CHK" ]; then alert "Homebrew Python bulunamadi. Terminalde: brew install python-tk"; exit 1; fi

# Homebrew Python'un GUI calistiricisi paketin icine kopyalanir; boylece menu cubugunda
# ve Dock'ta "Python" yerine "SRTN TV" gorunur. Yalnizca Python surumu degisince yenilenir.
REAL="$(readlink -f "$CHK")"
SRC="$(dirname "$REAL")/../Resources/Python.app/Contents/MacOS/Python"
DST="$HERE/srtntv-python"; MARK="$HERE/srtntv-python.src"
PY="$CHK"
if [ -f "$SRC" ]; then
  if [ ! -x "$DST" ] || [ "$(cat "$MARK" 2>/dev/null)" != "$REAL" ]; then
    cp -f "$SRC" "$DST" 2>/dev/null && echo "$REAL" > "$MARK"
  fi
  [ -x "$DST" ] && PY="$DST"
fi

VER="$("$CHK" -c 'import sys;print("%d.%d"%sys.version_info[:2])' 2>/dev/null)"
SP="$SUPPORT/venv/lib/python$VER/site-packages"
cd "$RES"
if [ -d "$SP/webview" ]; then
  export PYTHONPATH="$SP"
  exec "$PY" "$RES/srtntv_app.py"
fi
alert "Yeni arayuz icin kurulum gerekli (Python surumu degismis olabilir). Depo klasorunde: bash macos/build_app.sh"
exec "$PY" "$RES/srtntv_mac.py"
LAUNCH
chmod +x "$APP/Contents/MacOS/SRTN TV"

# Python calistiricisini simdiden kopyala
REAL="$(readlink -f "$BREW_PY")"
cp -f "$(dirname "$REAL")/../Resources/Python.app/Contents/MacOS/Python" "$APP/Contents/MacOS/srtntv-python"
echo "$REAL" > "$APP/Contents/MacOS/srtntv-python.src"

codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" >/dev/null 2>&1 || true
echo "Tamam. SRTN TV'yi Uygulamalar klasorunden acabilirsin."
