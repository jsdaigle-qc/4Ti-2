#!/bin/sh
# Construit « build/4Ti-2.app » : universelle (Apple Silicon + Intel), macOS 14 et plus.
# Il faut seulement les outils de ligne de commande Xcode (xcode-select --install).
# OUTILS=1 ./construire-app.sh ajoute les options de test (--capture, --sons, --test-import).
set -e
cd "$(dirname "$0")"
APP="build/4Ti-2.app"
TMP="$(mktemp -d)"
DRAPEAUX=""
[ "$OUTILS" = "1" ] && DRAPEAUX="-D OUTILS"

rm -rf "$APP" "build/Porte Soupirante.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/sons"
for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library $DRAPEAUX -target "$ARCH-apple-macos14.0" App/Sources/*.swift -o "$TMP/4Ti-2-$ARCH"
done
lipo -create "$TMP/4Ti-2-arm64" "$TMP/4Ti-2-x86_64" -output "$APP/Contents/MacOS/4Ti-2"

cp App/Info.plist "$APP/Contents/"
cp -R App/Ressources/en.lproj App/Ressources/fr.lproj "$APP/Contents/Resources/"
cp -R sons/triste sons/heureux "$APP/Contents/Resources/sons/"
cp sons/CREDITS.md "$APP/Contents/Resources/"

# Icône : l'app dessine elle-même ses yeux en pixel art, puis iconutil en fait un .icns
"$APP/Contents/MacOS/4Ti-2" --generer-icone "$TMP/AppIcon.iconset"
iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

# Signature locale (ad hoc) avec le « hardened runtime » demandé par macOS pour les apps distribuées.
# Avec un certificat Developer ID : SIGNATURE="Developer ID Application: …" ./construire-app.sh
codesign --force --options runtime --timestamp=none --sign "${SIGNATURE:--}" "$APP"
rm -rf "$TMP"
echo "OK → $APP"
