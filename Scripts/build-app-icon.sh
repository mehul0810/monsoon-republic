#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source_png="$root/Art/Identity/MonsoonRepublic.png"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
setdir="$work/MonsoonRepublic.iconset"
mkdir "$setdir"
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ "$scale" == 2 ]]; then suffix="@2x"; fi
        sips -z "$((size * scale))" "$((size * scale))" "$source_png" \
            --out "$setdir/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$setdir" -o "$work/MonsoonRepublic.icns"
install -m 644 "$work/MonsoonRepublic.icns" "$root/Configuration/MonsoonRepublic.icns"
