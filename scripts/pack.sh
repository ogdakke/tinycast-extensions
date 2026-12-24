#!/bin/bash
# Build extensions into .build/tcext/<id>.tcext. With --link, Tinycast Dev also picks them up.
# Usage: ./scripts/pack.sh <id>|--all [--link]
set -euo pipefail
cd "$(dirname "$0")/.."

target="${1:-}"
if [[ "$target" == "--all" ]]; then
    ids=()
    for folder in extensions/*/; do ids+=("$(basename "$folder")"); done
elif [[ -n "$target" && -f "extensions/$target/extension.json" ]]; then
    ids=("$target")
else
    echo "usage: $0 <id>|--all [--link], where extensions/<id>/extension.json exists" >&2
    exit 2
fi

for id in "${ids[@]}"; do
    source="extensions/$id"
    swift build -c release --product "$id"
    binary="$(swift build -c release --show-bin-path)/$id"

    rm -rf ".build/tcext/${id:?}.tcext"
    bundle="$PWD/.build/tcext/$id.tcext"
    mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
    cp "$binary" "$bundle/Contents/MacOS/$id"
    cp -R "$source/assets" "$bundle/Contents/Resources/assets"
    # The source manifest leaves out the protocol version; the packed copy must carry it.
    awk 'NR == 1 { print "{\n  \"api\": \"1.0\","; next } { print }' \
        "$source/extension.json" > "$bundle/Contents/Resources/extension.json"
    echo "Packed $bundle"

    if [[ "${2:-}" == "--link" ]]; then
        folder="$HOME/Library/Application Support/com.abueammar.tinycast.dev/DeveloperExtensions"
        mkdir -p "$folder"
        ln -sfn "$bundle" "$folder/$id.tcext"
        echo "Linked into $folder"
    fi
done
