#!/bin/sh
# Makes mac/FolioDual.icns from mac/folio-dual.svg, on a Mac. Run when the icon changes.
set -e
cd "$(dirname "$0")"
work=$(mktemp -d)
qlmanage -t -s 1024 -o "$work" folio-dual.svg > /dev/null
mkdir "$work/FolioDual.iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size "$work/folio-dual.svg.png" --out "$work/FolioDual.iconset/icon_${size}x${size}.png" > /dev/null
  sips -z $((size * 2)) $((size * 2)) "$work/folio-dual.svg.png" --out "$work/FolioDual.iconset/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$work/FolioDual.iconset" -o FolioDual.icns
rm -rf "$work"
