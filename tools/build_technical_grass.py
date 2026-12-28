#!/usr/bin/env python3
"""Regenerate the CC0 Leafy Grass test DDS/header; no Skyrim content.
Requires Pillow with DDS DXT1 encoder. Supply the official Poly Haven diffuse JPEG:
https://polyhaven.com/a/leafy_grass (Charlotte Baglioni, CC0).
"""
from pathlib import Path
from PIL import Image
import argparse
parser=argparse.ArgumentParser()
parser.add_argument("leafy_grass_jpeg",type=Path)
args=parser.parse_args()
root=Path(__file__).resolve().parents[1]
dst=root/"fixtures/cc0/leafy_grass_512_bc1.dds"
dst.parent.mkdir(parents=True,exist_ok=True)
im=Image.open(args.leafy_grass_jpeg).convert("RGBA").resize((512,512),Image.Resampling.LANCZOS)
im.save(dst,pixel_format="DXT1")
d=dst.read_bytes()
assert d[:4]==b"DDS " and d[84:88]==b"DXT1" and len(d)==131200
p=root/"include/sky/technical_grass.hpp"
with p.open("w") as f:
 f.write("#pragma once\n#include <array>\n#include <cstdint>\n// Poly Haven Leafy Grass, Charlotte Baglioni, CC0. Resized 4K diffuse to 512x512 BC1 DDS.\n// https://polyhaven.com/a/leafy_grass — technical material only, no Bethesda files.\nnamespace sky::fixture {\ninline constexpr std::array<std::uint8_t,"+str(len(d))+"> leafy_grass_dds={\n")
 for i in range(0,len(d),24):
  f.write("  "+",".join("0x%02x"%x for x in d[i:i+24])+",\n")
 f.write("};\n}\n")
print(p)
