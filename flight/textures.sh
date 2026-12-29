#!/bin/bash
set -e
mkdir -p cache
a=${ASSETS:-../../afterrain/assets}
for pair in 'wall dirty_concrete_diff_2k' 'brick red_brick_03_diff_2k' 'rust roof_rusty_metal_02_diff' 'bark flora_willow' 'concrete roof_cracked_concrete_diff' 'moss roof_concrete_moss_diff' 'lime worn_mossy_plasterwall_diff_2k'; do
    set -- $pair
    size=512
    if [[ $1 == concrete ]]; then size=1024; fi
    convert "$a/$2.jpg" -resize "${size}x$size" -quality 83 -strip "cache/$1.jpg"
done
convert ../Eastbank-1.png -resize 960x540 -quality 78 -strip cache/poster.jpg
