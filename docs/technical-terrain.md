# M2 technical terrain fixture
The terrain probe is a synthetic TES5-format plugin (WRLD, CELL, LAND) with nine connected heightfield cells, created for streaming, normals, texture sampling and Android camera diagnostics. It is not a standalone RPG or a recreation of a Skyrim location. No characters, cities, quests, objects from Skyrim or Bethesda assets are included.

One open texture is used in the test BSA: [Leafy Grass](https://polyhaven.com/a/leafy_grass), Charlotte Baglioni via Poly Haven, CC0 1.0. Original diffuse source is 4096² JPEG; converted to 512² BC1 DDS with Pillow and compiled as an original fixture byte array (source color image is sRGB). The test intentionally passes these bytes through the BSA index/extraction and DDS decoder before Vulkan sampling. No Skyrim texture is included. Texture width represents approximately 2 m. The tech fixture heightfield is generated from analytical functions and encoded in Skyrim LAND VHGT layout. Any resemblance to a world location is incidental.

The full game's terrain material system (BTXT/ATXT/VTXT, LTEX/TXST, layers/normal maps and shader models), LOD/land seams, water, shadows and weather have not been integrated. Actual Skyrim files and performance remain unverified.

Reproduction: obtain the diffuse JPEG from the official CC0 asset page, then run `python3 tools/build_technical_grass.py /path/to/leafy_grass_diff_4k.jpg` with Pillow and its DDS encoder. The checked-in byte array is sufficient for ordinary builds. No network download at runtime.

## Host Vulkan capture (not Android GPU evidence)
After `make -j2 all`, with the temporary Mesa headless Vulkan setup described in `docs/render.md`, build the preview using the real renderer backend and host core objects:

```sh
g++ -std=c++20 -O2 -DSKY_RENDER_TEST_HEADLESS -Iinclude -I/path/to/vulkan/headers \
  tools/terrain_preview.cpp src/render/render_core.cpp src/render/vulkan_android.cpp \
  $(find build/host/src -name '*.o' ! -path '*/render/*') \
  -Wl,-l:libvulkan.so.1 -lz -pthread -o /tmp/sky-terrain-preview
VK_ICD_FILENAMES=/path/to/lvp.json /tmp/sky-terrain-preview build/host/preview-terrain /tmp/sky-terrain-preview.ppm
```

This runs the same Vulkan rendering path with a software host driver and reads back the swapchain pixels. It does not claim physical phone performance. M1 was verified by a user screenshot of the diagnostic triangle on their phone; M2 requires a new phone test.
