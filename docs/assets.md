# Skyrim asset interoperability: NIF and DDS

## Scope and status

Original read-only C++20 loaders. No Skyrim game files, sample game meshes, executable
code, texture pixels, or proprietary SDK components are used. The Android importer
will accept user-provided legitimately obtained game data later. All current test
payloads are tiny, newly serialized technical fixtures. Successful test-fixture parsing
does not establish that all Skyrim meshes or textures load correctly.

### NIF (geometry and structural metadata)

Supported NIF versions: Gamebryo **20.2.0.7**, little-endian, User Version **12**,
Bethesda stream **83** (original Skyrim) or **100** (Skyrim Special Edition asset
format, also used in Anniversary Edition). Other versions and big endian are
rejected explicitly.

* Validates the version line plus binary version, export strings, number/name/type
  of blocks, block type index array, declared block sizes, string table, groups
  range, and footer root references. Unknown object types may be skipped only
  within their bounded block ranges.
* Reads the common NiObjectNET/NiAVObject fields and traverses supported NiNode
  and BSFadeNode hierarchy. Parent/local transforms are composed in native
  NIF axes before static vertices are converted from Z-up into the engine's Y-up
  basis (x,z,-y). The NIF-to-metre scaling factor must be supplied by the
  importer. No assumed real-world unit constant is baked into the loader.
* Static **NiTriShape + NiTriShapeData**: vertices, normals, one UV set, vertex
  colors, triangle indices, validated tangent/bitangent array lengths and
  match-group bounds. For geometry with an additional-data reference, or absent
  vertices/triangle data, mesh extraction is explicitly skipped.
* Static stream-100 **BSTriShape**: descriptor-based stride and enabled attribute
  offsets, inline float32 position, half-float UV, packed byte normal/color, and
  triangle list. Known tangent, bitangent auxiliary, skinning, eye-data field
  widths are consumed as applicable; only static unskinned rendering is
  implemented. Missing inline geometry (e.g. data stored in skin partitions),
  nonzero particle data, unknown attributes/strides/offsets are diagnosed as
  unsupported instead of guessed.
* Retains raw texture paths from the common prefix of BSLightingShaderProperty
  through BSShaderTextureSet. This is path metadata only, not reconstructed
  texture content or complete shader evaluation. Call normalise_texture_path()
  before constructing any relative texture lookup key; malformed/absolute/
  parent traversal paths are rejected. The loader itself performs no filesystem
  operations.
* append_nif_mesh() explicitly rejects skinned meshes and meshes without a
  resolvable supported root-to-mesh transform. It does not evaluate visibility,
  controller animation, skinning, shader effects, normals in lighting, or
  materials; the M0 SceneFrame contains positions, debug vertex colors, and
  triangle indices for the native renderer.

Not implemented: NiTriStrips, BSLODTriShape, BSSubIndexTriShape, BSDynamicTriShape,
BSMeshLODTriShape, unsupported node variants, instanced/multiple-parent graphs,
skin partitions, bone remapping/weights evaluation, morph animation, collision
mesh/Havok physics, particles, LOD selection, shader-specific material features,
multilayer textures, or full Bethesda material rendering. Skinned geometry may
be extracted as raw data when inline, but cannot be appended as static geometry.
Root paths through unsupported nodes remain unresolved. No real-game NIF has been
tested as of this milestone.

### DDS (texture metadata and selected CPU decoding)

* Validates legacy magic and header structure and supports optional DX10 header
  for 2D textures, arrays, complete six-face cubes, cube arrays, and mip chains.
* Computes checked, bounded row pitch, byte offsets and sizes for every
  layer/face/mip subresource; for BC compression uses block dimensions rounded
  up to at least one 4×4 block. Compressed pitch header is not trusted.
* Legacy RGB contiguous masks with non-overlapping channels (8/16/24/32 bits),
  optional alpha mask, tight rows and DWORD-aligned legacy rows. DXGI
  RGBA8/BGRA8/BGRX8 and 565/5551/4444 packed RGB layouts. SRGB declaration is
  retained for supported DXGI formats; legacy FourCC does not by itself
  declare color space.
* BC1 (DXT1), BC2 (DXT2/3), BC3 (DXT4/5), unsigned BC4 (ATI1/BC4U),
  unsigned BC5 (ATI2/BC5U) metadata **and CPU decoding** into tightly packed
  RGBA8 bytes. Premultiplied-alpha DXT2/4 metadata retained; CPU decoding
  returns encoded channel values without un-premultiplication or sRGB
  conversion. BC4 decodes to (R,0,0,255); BC5 to (R,G,0,255).
* Signed BC4/5, BC6H and BC7: exact metadata and subresource ranges
  **only**; CPU decode rejects these explicitly. Vulkan format support and
  sampled texture upload are separate integration milestones.
* Unknown/typeless formats, 1D/volume resources, partial legacy cubes,
  arbitrary row padding, and unsupported pixel layouts fail explicitly.
  If uncompressed legacy mip row padding is ambiguous, exact payload size
  distinguishes tight from DWORD rows when possible; otherwise defaults to
  the common tight layout. Extra trailing bytes are not interpreted; data_end
  identifies the verified payload boundary.

### Boundaries

All ranges are checked before reading, counts/byte arithmetic checked for
overflow, and finite float/half values required. Configurable budgets cover
input bytes, blocks, strings, copied metadata, meshes, vertices, indices,
texture slots, graph edges/depth, DDS dimensions/subresources and decoded
RGBA8 bytes. Unsupported object/format cases are not equated with compatibility.
The mutable DDS metadata argument is revalidated against input on decode.

## Public technical reference sources

These are references for file-format facts; no reference implementation code
or XML schema was vendored, linked, or copied into this module.

* [NifTools NIF XML specification](https://github.com/niftools/nifxml/blob/develop/nif.xml),
  schema version 0.10.0.0 (develop branch head 292bb9403cbf4052c58d66e80906b6bde1700779,
  consulted 2026-12-28; retrieved XML SHA-256
  752c79786ceb217641fd7e94be4033898c97e9aa38025bf05f2cbee9cffbbf0d). The reference
  repository declares GPL-3.0; only its public structural format descriptions
  were consulted to implement independent C++ readers, not its GPL XML or code.
  Relevant definitions: Header, BSStreamHeader, NiObjectNET, NiAVObject,
  NiGeometryData, NiTriShapeData, BSTriShape, BSVertexDesc, BSVertexDataSSE,
  NiNode, BSShaderTextureSet, BSLightingShaderProperty and Footer.
* Microsoft Learn:
  [DDS programming guide](https://learn.microsoft.com/en-us/windows/win32/direct3ddds/dx-graphics-dds-pguide),
  [DDS_HEADER](https://learn.microsoft.com/en-us/windows/win32/direct3ddds/dds-header),
  [DDS_HEADER_DXT10](https://learn.microsoft.com/en-us/windows/win32/direct3ddds/dds-header-dxt10),
  [DDS_PIXELFORMAT](https://learn.microsoft.com/en-us/windows/win32/direct3ddds/dds-pixelformat).
  Used documented field widths, FourCC/DXGI values and texture ordering.

## Reproduce the host test

From the repository root:

```sh
g++ -std=c++20 -Wall -Wextra -Wpedantic -Wconversion -O2 -I include \
    tests/test_assets.cpp src/assets/assets.cpp -o /tmp/skyrim-test-assets
/tmp/skyrim-test-assets
```

Expected **24 tests pass**: both stream fixtures, real static mesh decode,
transform composition, graph root handling, every truncated prefix of all
three technical fixtures, corruption of block/version/type/tree/count/triangle
fields, skinned/unsupported diagnostics, safe texture paths and budgets,
known BC1/2/3/4/5 decode samples, DX10 metadata, cube-array mip ordering,
uncompressed RGB24 row padding, and 3000 bounded deterministic mutation probes.

An AddressSanitizer + UndefinedBehaviorSanitizer build also passed all 24 test
groups and 3000 mutation probes with halt-on-error enabled. LeakSanitizer was
disabled after it reported its unsupported-under-ptrace environment constraint;
no independent leak-check claim is made.

The public synthetic fixture functions make_test_nif(true/false) and
make_test_dds() are available in sky::assets for native Android probe integration.
They contain a single original three-vertex primitive and a 4×4 BC1 block, not
a demonstration game or custom landscape.
