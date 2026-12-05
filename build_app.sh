#!/bin/bash
# SRTN TV.app ve SRTN-TV.dmg uretir.  Kullanim: ./build_app.sh
set -euo pipefail
cd "$(dirname "$0")"
APP="dist/SRTN TV.app"
VER=$(grep -m1 '^SCRIPT_VERSION' srtntv_mac.py | sed 's/[^0-9]*\([0-9]*\).*/\1/')
rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp srtntv_mac.py update_url.txt icon.png "$APP/Contents/Resources/"
cp packaging/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>SRTN TV</string>
  <key>CFBundleDisplayName</key><string>SRTN TV</string>
  <key>CFBundleIdentifier</key><string>tv.srtn.player</string>
  <key>CFBundleExecutable</key><string>SRTN TV</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.$VER</string>
  <key>CFBundleVersion</key><string>$VER</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

cat > "$APP/Contents/MacOS/SRTN TV" <<'LAUNCH'
#!/bin/bash
# Uygulama dosyalari kullanici klasorunde calisir (yazilabilir -> config + otomatik guncelleme)
RES="$(cd "$(dirname "$0")/../Resources" && pwd)"
DATA="$HOME/Library/Application Support/SRTN TV"
mkdir -p "$DATA"
ver() { grep -m1 '^SCRIPT_VERSION' "$1" 2>/dev/null | sed 's/[^0-9]*\([0-9]*\).*/\1/'; }
B=$(ver "$RES/srtntv_mac.py"); L=$(ver "$DATA/srtntv_mac.py")
# kurulu kopya yoksa, paket daha yeniyse ya da ayni surumun farkli bir derlemesiyse guncelle
if [ ! -f "$DATA/srtntv_mac.py" ] || [ "${B:-0}" -gt "${L:-0}" ] || \
   { [ "${B:-0}" -eq "${L:-0}" ] && ! cmp -s "$RES/srtntv_mac.py" "$DATA/srtntv_mac.py"; }; then
  cp "$RES/srtntv_mac.py" "$DATA/srtntv_mac.py"
fi
cp "$RES/icon.png" "$DATA/icon.png" 2>/dev/null
[ -f "$DATA/update_url.txt" ] || cp "$RES/update_url.txt" "$DATA/update_url.txt"
for py in /opt/homebrew/bin/python3 /usr/local/bin/python3 \
          /Library/Frameworks/Python.framework/Versions/Current/bin/python3 /usr/bin/python3; do
  if [ -x "$py" ] && "$py" -c "import tkinter" 2>/dev/null; then
    cd "$DATA"; exec "$py" "$DATA/srtntv_mac.py" >>"$DATA/log.txt" 2>&1
  fi
done
osascript -e 'display dialog "SRTN TV icin Tkinter destekli Python 3 gerekli.\n\nTerminal: brew install python-tk\nveya python.org adresinden Python indirin." buttons {"Tamam"} with icon stop with title "SRTN TV"'
LAUNCH
chmod +x "$APP/Contents/MacOS/SRTN TV"
codesign --force --deep -s - "$APP" 2>/dev/null || true

# DMG (surukle-birak: Applications kisayolu ile)
STAGE=$(mktemp -d); cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "SRTN TV" -srcfolder "$STAGE" -ov -format UDZO "dist/SRTN-TV.dmg" >/dev/null
rm -rf "$STAGE"
echo "Hazir: $APP  ve  dist/SRTN-TV.dmg"
