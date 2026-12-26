# Original Fantasy Demo: graphics assets

**No extracted game files.** All source art was obtained from Poly Haven's public CC0 API or authored directly for this demo. The actual APK world's plugin is the responsibility of integration/world agents; these files supply its art data. Data is deliberately outside Git to keep the repository small.

## Payload

| Relative mesh | Geometry | Approx. bounds (W×D×H, engine units) | Source |
|---|---:|---|---|
| `meshes/fantasy/cottage_01.dae` | 5,204 tris | 452×375×381 | Original half-timber house; recessed casements, stepped door frame, shingles and stone chimney; CC0 wood/stone textures. Front faces -Y. |
| `meshes/fantasy/ruin_wall_01.dae` | 540 | 270×56×159 | Original offset stone courses, squared plinth and irregular damaged crown with moss masonry. |
| `meshes/fantasy/pine_01.dae` | 3,480 | 279×269×520 | Original tapered bark trunk, articulated branch tiers and bent needle sprays; true mesh silhouette, no billboard/shader dependency. |
| `meshes/fantasy/moss_rock_01.dae` | 1,840 | 96×78×41 | Real CC0 [Rock Moss Set 02](https://polyhaven.com/a/rock_moss_set_02), decimated 8,000-face source. |
| `meshes/fantasy/moss_rock_02.dae` | 1,736 | 108×67×40 | Second distinct source rock, decimated. |
| `meshes/fantasy/fern_01.dae` | 784 | 49×55×26 | Real CC0 [Fern 02](https://polyhaven.com/a/fern_02), geometry/UVs preserved, base-color + source alpha merged. |

All models are Z-up with centered ground origin (small pine trunk base overlap ~0.36 units). Units are raw OpenMW coordinate units (placement convention ≈64 per meter). The total 18 art files use **9,120,405 bytes** before APK compression. `textures/fantasy/grass.dds`, `path.dds`, `paving.dds` are 1K DXT1 with full mip chains. Original graphics use diffuse textures and geometry, not a PBR pipeline (no promise of advanced shader support). VFS-relative references are written as `textures/fantasy/file` because OpenMW 0.52's `loadNonNif` uses stream-based DAE loading and an `ImageReadCallback` to read VFS keys (see `components/resource/scenemanager.cpp`).

## Reproduction

The matching source/processed inventory, raw MD5 + SHA256, exact URLs, creator names from the API, and CC0 license evidence are in `FANTASY_ASSETS.json`. The text notice is `FANTASY_ASSETS.txt`, copied into the runtime asset pack. Requires Python 3 + Pillow, curl, ImageMagick (`convert`), Blender 4.3.2 and libassimp 5 (independent host importer). From repository root on Linux:

```sh
export ART=/tmp/openmw-demo-assets
python3 -B game-assets/fetch_polyhaven.py "$ART"
python3 -B game-assets/build_textures.py "$ART"
python3 -B game-assets/meshgen.py "$ART"
blender -b -t 2 -noaudio -P game-assets/import_cc0.py -- "$ART"
python3 -B game-assets/test_dae.py "$ART"
python3 -B game-assets/make_manifest.py "$ART"
```

The fetch verifies the current provider's file sizes/MD5 and the committed source SHA-256 values; no oversized dependency is accepted. Processed asset hashes are in the versioned manifest, with possible differences across Blender/encoder versions; perform an explicit comparison rather than assuming byte identity. Only copies of `$ART/data/` are packaged, never `$ART/download/` (raw glTF/unused shader texture inputs).

## Verified scope

- 17 actual upstream byte payloads validated against Poly Haven API sizes/MD5, SHA-256 recorded.
- 6 DAE imported on this Linux host with independent Assimp 5.4.3, all declared faces loaded, finite positions, normals and UVs present, all referenced images resolve in data root and decode. (System Blender 4.3 is built without COLLADA import; source glTF import/export conversion was tested in Blender; DAE parser verification used Assimp instead.)
- Three DDS files independently decoded, DXT1, 1024×1024, 11 mip levels each.
- Evidence: `HOST_MESH_TEST.txt`, `FANTASY_ASSETS.json`.
- No Android scene draw, OSG runtime load, physical FPS, collision or shader correctness claim. These require real runtime tests.
