#!/bin/bash
# Copy the extension protocol out of Tinycast at the commit in TINYCAST_COMMIT.
# Usage: ./scripts/sync-protocol.sh <path to a Tinycast checkout at that commit>
set -euo pipefail
cd "$(dirname "$0")/.."

commit="$(cat TINYCAST_COMMIT)"
checkout="${1:?usage: $0 <path to a Tinycast checkout>}"
actual="$(git -C "$checkout" rev-parse HEAD)"
if [[ "$actual" != "$commit" ]]; then
    echo "$checkout is at $actual, not $commit" >&2
    exit 1
fi

mkdir -p Sources/TinycastProtocol
find Sources/TinycastProtocol -name '*.swift' -delete
cp "$checkout"/Tinycast/Features/Extensions/Model/Protocol/*.generated.swift Sources/TinycastProtocol/
cp "$checkout/Sources/ProcessIO/PipeFraming.swift" Sources/TinycastProtocol/
echo "Copied the protocol from Tinycast $commit."
