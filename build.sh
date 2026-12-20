#!/bin/zsh
# EkranKamera.app derler. Kullanım: ./build.sh   (sonra: open build/EkranKamera.app)
set -euo pipefail
cd "$(dirname "$0")"

APP=build/EkranKamera.app
SDK=$(xcrun --sdk macosx --show-sdk-path)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun --sdk macosx swiftc \
  -sdk "$SDK" \
  -target arm64-apple-macos15.0 \
  -swift-version 5 \
  -O \
  -parse-as-library \
  -o "$APP/Contents/MacOS/EkranKamera" \
  Sources/*.swift

cp Info.plist "$APP/Contents/Info.plist"

# İsteğe bağlı uygulama simgesi: proje köküne AppIcon.icns koyarsan pakete eklenir
if [[ -f AppIcon.icns ]]; then cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi

# Ad-hoc imza. Gereksinimi paket kimliğine bağlıyoruz ki yeniden derlemede
# kamera/mikrofon/ekran kaydı izinleri sıfırlanmasın.
codesign --force --deep --sign - --entitlements entitlements.plist \
  -r='designated => identifier "local.enes.EkranKamera"' "$APP"

echo "Hazır: $PWD/$APP"
