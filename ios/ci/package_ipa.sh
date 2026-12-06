#!/usr/bin/env bash
# Упаковка неподписанной сборки в два .ipa для SideStore/AltStore.
#  - LIFE-OS-ios-full.ipa: приложение + виджеты + «Поделиться» (App Groups).
#  - LIFE-OS-ios.ipa: только приложение (одно App ID — бережёт лимит бесплатного Apple ID).
# Подпись «-» (ad-hoc) лишь вшивает entitlements в бинарник: SideStore/AltStore читают их
# и переподписывают приложение вашим Apple ID при установке.
set -euo pipefail
APP="$1"      # путь к «LIFE OS.app» из Release-iphoneos
OUT="$2"      # папка для .ipa
CFG="$(cd "$(dirname "$0")/../Config" && pwd)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d)"

sign() { codesign --force --sign - --timestamp=none --generate-entitlement-der "$@"; }

# Полная версия
mkdir -p "$WORK/full/Payload"
cp -R "$APP" "$WORK/full/Payload/"
FAPP="$WORK/full/Payload/$(basename "$APP")"
sign --entitlements "$CFG/LifeOSWidgets.entitlements" "$FAPP/PlugIns/LifeOSWidgets.appex"
sign --entitlements "$CFG/LifeOSShare.entitlements" "$FAPP/PlugIns/LifeOSShare.appex"
find "$FAPP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -exec codesign --force --sign - --timestamp=none {} \; 2>/dev/null || true
sign --entitlements "$CFG/LifeOS.entitlements" "$FAPP"
(cd "$WORK/full" && zip -qry "$OUT/LIFE-OS-ios-full.ipa" Payload)

# Основная версия: без расширений и без App Groups
mkdir -p "$WORK/main/Payload"
cp -R "$APP" "$WORK/main/Payload/"
MAPP="$WORK/main/Payload/$(basename "$APP")"
rm -rf "$MAPP/PlugIns"
/usr/libexec/PlistBuddy -c "Delete :ALTAppGroups" "$MAPP/Info.plist" || true
cat > "$WORK/main.entitlements" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.developer.healthkit</key><true/>
<key>com.apple.developer.healthkit.access</key><array/>
</dict></plist>
PL
find "$MAPP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -exec codesign --force --sign - --timestamp=none {} \; 2>/dev/null || true
sign --entitlements "$WORK/main.entitlements" "$MAPP"
(cd "$WORK/main" && zip -qry "$OUT/LIFE-OS-ios.ipa" Payload)

for f in "$OUT"/*.ipa; do
  echo "== $(basename "$f"): $(du -h "$f" | cut -f1)"
  unzip -l "$f" | grep -E "Info.plist$|\.appex/$" | head -5 || true
done
codesign -d --entitlements :- "$FAPP" 2>/dev/null | grep -A3 application-groups || true
rm -rf "$WORK"
