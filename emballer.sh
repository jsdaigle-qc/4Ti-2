#!/bin/sh
# Prépare les fichiers à télécharger : build/4Ti-2-<version>.dmg et .zip
set -e
cd "$(dirname "$0")"
./construire-app.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)"
DMG="build/4Ti-2-$VERSION.dmg"
ZIP="build/4Ti-2-$VERSION.zip"
DOSSIER="$(mktemp -d)/4Ti-2"
mkdir -p "$DOSSIER"
cp -R build/4Ti-2.app "$DOSSIER/"
ln -s /Applications "$DOSSIER/Applications"   # glisser l'app sur ce raccourci pour l'installer
rm -f "$DMG" "$ZIP"
hdiutil create -volname "4Ti-2" -srcfolder "$DOSSIER" -ov -format UDZO "$DMG" >/dev/null
ditto -c -k --keepParent build/4Ti-2.app "$ZIP"
shasum -a 256 "$DMG" "$ZIP"
echo "OK → $DMG et $ZIP"
