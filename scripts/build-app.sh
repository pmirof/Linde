#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
project_dir="$PWD"
mkdir -p "$project_dir/dist"
staging_dir="$(mktemp -d "$project_dir/dist/.build.XXXXXX")"
trap 'rm -rf "$staging_dir"' EXIT

bundle="$staging_dir/Linde.app"
module_cache="$project_dir/.build/module-cache"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
# Include nested modules as well as the original top-level sources (macOS Bash 3 compatible).
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Sources/Linde -type f -name '*.swift' -print0)
xcrun swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "$module_cache" "${sources[@]}" -o "$bundle/Contents/MacOS/Linde"
cp "$project_dir/Resources/Info.plist" "$bundle/Contents/Info.plist"

xcrun swift -module-cache-path "$module_cache" "$project_dir/scripts/make-icon.swift" \
    "$project_dir/AppIcon.png" "$bundle/Contents/Resources/Linde.icns"
identity="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)"
codesign --force --sign "${identity:--}" "$bundle"
codesign --verify --strict "$bundle"

destination="$project_dir/dist/Linde.app"
if [[ -e "$destination" ]]; then
    mv "$destination" "$staging_dir/Previous.app"
fi
if ! mv "$bundle" "$destination"; then
    if [[ -e "$staging_dir/Previous.app" ]]; then
        mv "$staging_dir/Previous.app" "$destination"
    fi
    exit 1
fi
printf '%s\n' "$destination"
