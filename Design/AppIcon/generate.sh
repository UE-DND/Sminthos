#!/bin/sh
set -eu

source_dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
iconset="$source_dir/../../Sminthos/Assets.xcassets/AppIcon.appiconset"
work=$(mktemp -d "${TMPDIR:-/tmp}/Sminthos-icon.XXXXXX")
trap 'rm -rf "$work"' EXIT

master="$work/Icon-512@2x.png"
sips -s format png -z 1024 1024 "$source_dir/AppIcon.svg" --out "$master" >/dev/null

for points in 16 32 128 256 512; do
    for scale in 1 2; do
        pixels=$((points * scale))
        [ "$pixels" -ne 1024 ] || continue
        sips -z "$pixels" "$pixels" "$master" --out "$work/Icon-${points}@${scale}x.png" >/dev/null
    done
done

install -m 644 "$work"/Icon-*.png "$iconset"
printf 'Updated %s\n' "$iconset"
