#!/bin/bash
# ============================================================
#  Ucretsiz Apple hesabinda uygulama 7 gun calisir. Bu betik Mac'e, uygulamayi
#  suresi dolmadan yeniden imzalayip iPhone'a yukleyen bir gorev kurar.
#
#  bash ios/otomatik_yenile.sh kur      gorevi kurar; ios/ ya da ui/ degisince tekrar calistirin
#  bash ios/otomatik_yenile.sh simdi    hemen yeniler
#  bash ios/otomatik_yenile.sh durum    son durumu gosterir
#  bash ios/otomatik_yenile.sh kaldir   gorevi durdurur (telefondaki uygulamaya dokunmaz)
# ============================================================
set -u
LABEL=com.srtn1986.srtntv.yenile
BUNDLE=com.srtn1986.srtntv
# launchd harici diski okuyamayabilir: kaynagin kopyasi Library altinda durur
HOME_DIR="$HOME/Library/Application Support/SRTN TV/ios-yenile"
BUILD_DIR="$HOME/Library/Caches/SRTN TV/ios-derleme"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME_DIR/yenile.log"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
DAY=86400

log() { echo "$(date '+%d.%m.%Y %H:%M:%S')  $*"; }
notify() { osascript -e "display notification \"$1\" with title \"SRTN TV (iPhone)\"" >/dev/null 2>&1; }
limit() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }   # sure siniri
expiry() {   # imza dosyasinin bitis zamani (saniye)
  local d; d=$(security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null) || return 1
  date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$d" +%s
}
until_expiry() { local e; e=$(cat "$HOME_DIR/bitis" 2>/dev/null || echo 0); echo $(( e - $(date +%s) )); }

fail() {   # sure azaldiysa gunde en cok bir kez haber ver
  log "OLMADI: $1"
  local last; last=$(cat "$HOME_DIR/bildirim" 2>/dev/null || echo 0)
  if [ "$(until_expiry)" -lt $(( 2 * DAY )) ] && [ $(( $(date +%s) - last )) -gt $DAY ]; then
    date +%s > "$HOME_DIR/bildirim"
    notify "Uygulamanin suresi doluyor. $1"
  fi
  exit 1
}

run() {
  local force=0 left device app prof bundle_id e
  [ -f "$HOME_DIR/zorla" ] && { force=1; mv -f "$HOME_DIR/zorla" "$HOME_DIR/zorla.son"; }
  left=$(until_expiry)
  [ $force = 0 ] && [ "$left" -gt $(( 4 * DAY )) ] && exit 0        # 3 gunde bir yenilenir
  device=$(cat "$HOME_DIR/cihaz")
  log "Basliyor (kalan: $(( left > 0 ? left / 3600 : 0 )) saat)"
  # "info details" telefon yokken de basarili doner; uygulama listesi gercekten baglanir
  limit 60 xcrun devicectl device info apps --device "$device" --bundle-id "$BUNDLE" --timeout 40 >/dev/null 2>&1 \
    || fail "iPhone'a ulasilamadi. Kilidini ac; kabloyla ya da ayni agda olmali."
  # Yukleme acik uygulamayi kapatir: izliyor olabilir, vakit varken bekle
  if [ $force = 0 ] && [ "$left" -gt $(( DAY * 3 / 2 )) ] \
     && limit 60 xcrun devicectl device info processes --device "$device" --timeout 40 2>/dev/null | grep -q 'SRTN%20TV\|SRTN TV'; then
    log "Uygulama acik, sonra denenecek"; exit 0
  fi

  # Eski imza dosyasi durdukca Xcode onu kullanir; kenara al ki 7 gunluk yenisini istesin
  mkdir -p "$HOME_DIR/eski-imza"
  for prof in "$PROFILES"/*.mobileprovision; do
    [ -f "$prof" ] || continue
    bundle_id=$(security cms -D -i "$prof" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null)
    case "$bundle_id" in *."$BUNDLE") mv -f "$prof" "$HOME_DIR/eski-imza/";; esac
  done
  if ! limit 1500 xcodebuild -project "$HOME_DIR/kaynak/ios/SRTNTV.xcodeproj" -scheme SRTNTV -configuration Release \
      -destination 'generic/platform=iOS' -derivedDataPath "$BUILD_DIR" -allowProvisioningUpdates build > "$HOME_DIR/derleme.log" 2>&1; then
    cp -n "$HOME_DIR/eski-imza/"*.mobileprovision "$PROFILES/" 2>/dev/null
    grep -E 'error:' "$HOME_DIR/derleme.log" | sort -u | head -5
    fail "Derlenemedi. Xcode'u acip Apple hesabini kontrol et."
  fi
  app="$BUILD_DIR/Build/Products/Release-iphoneos/SRTN TV.app"
  limit 300 xcrun devicectl device install app --device "$device" --timeout 240 "$app" > "$HOME_DIR/yukleme.log" 2>&1 \
    || { tail -5 "$HOME_DIR/yukleme.log"; fail "Telefona yuklenemedi. Kilidini acip bekle."; }
  e=$(expiry "$app/embedded.mobileprovision") || fail "Imza suresi okunamadi."
  echo "$e" > "$HOME_DIR/bitis"
  log "TAMAM: yeni bitis $(date -r "$e" '+%d.%m.%Y %H:%M')"
}

install_job() {
  local repo device
  repo="$(cd "$(dirname "$0")/.." && pwd)"
  grep -q 'DEVELOPMENT_TEAM = [A-Z0-9]' "$repo/ios/SRTNTV.xcodeproj/project.pbxproj" \
    || { echo "Once Xcode'da Signing & Capabilities > Team secin."; exit 1; }
  mkdir -p "$HOME_DIR/kaynak" "$BUILD_DIR" "$(dirname "$PLIST")"
  device=$(xcrun devicectl list devices 2>/dev/null | grep physical | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}' | head -1)
  [ -n "$device" ] && echo "$device" > "$HOME_DIR/cihaz"
  [ -s "$HOME_DIR/cihaz" ] || { echo "iPhone bulunamadi: kabloyla baglayip tekrar deneyin."; exit 1; }
  rsync -a --delete --exclude xcuserdata "$repo/ios" "$repo/ui" "$HOME_DIR/kaynak/"
  cp "$0" "$HOME_DIR/yenile.sh"
  cat > "$PLIST" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$HOME_DIR/yenile.sh</string><string>calistir</string></array>
<key>StartInterval</key><integer>3600</integer>
<key>StandardOutPath</key><string>$LOG</string>
<key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
P
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null; sleep 1
  launchctl bootstrap "gui/$(id -u)" "$PLIST" || exit 1
  echo "Gorev kuruldu. Saatte bir bakar, uc gunde bir yeniler."
}

case "${1:-}" in
  calistir) run ;;
  kur)      install_job ;;
  simdi)    touch "$HOME_DIR/zorla"; launchctl kickstart "gui/$(id -u)/$LABEL" && echo "Basladi. Izlemek icin: bash ios/otomatik_yenile.sh durum" ;;
  durum)    tail -8 "$LOG" 2>/dev/null; e=$(cat "$HOME_DIR/bitis" 2>/dev/null) && echo "Imza bitisi: $(date -r "$e" '+%d.%m.%Y %H:%M')" ;;
  kaldir)   launchctl bootout "gui/$(id -u)/$LABEL"; mv -f "$PLIST" "$HOME_DIR/"; echo "Gorev durduruldu." ;;
  *)        sed -n '2,11p' "$0" ;;
esac
