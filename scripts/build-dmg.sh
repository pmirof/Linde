#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
bash scripts/build-app.sh

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
dmg="$PWD/dist/Linde-$version.dmg"
staging_dir="$(mktemp -d)"
trap 'rm -rf "$staging_dir"' EXIT

ditto dist/Linde.app "$staging_dir/Linde.app"
# La firma de desarrollo muestra el correo del certificado; el instalador lleva una firma sin identidad.
codesign --force --sign - "$staging_dir/Linde.app"
codesign --verify --strict "$staging_dir/Linde.app"
ln -s /Applications "$staging_dir/Aplicaciones"
cp Resources/LEEME.txt "$staging_dir/Llegeix-me - Léeme.txt"

hdiutil create -quiet -ov -volname Linde -fs HFS+ -format UDZO -srcfolder "$staging_dir" "$dmg"
hdiutil verify -quiet "$dmg"
printf '%s\n' "$dmg"
