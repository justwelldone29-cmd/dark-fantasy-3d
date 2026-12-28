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
  through BSShaderTextureSet plus shader type and UV offset/scale metadata.
  `normalised_diffuse_texture_path(mesh)` resolves only the documented
  BSShaderTextureSet slot 0 into a safe relative lookup key; other slots and
  missing/unsafe paths are never used as guessed diffuse materials. The
  caller must read the real DDS resource, decode/select the correct image
  and bind its index. The loader itself performs no filesystem operations.
  This is not complete Bethesda shader evaluation; shader UV transforms,
  alpha blending and the additional material slots are not applied here.
* append_nif_mesh() explicitly rejects skinned meshes and meshes without a
  resolvable supported root-to-mesh transform. M2 SceneFrame carries positions,
  RGB, normalized world-space normals, raw UV coordinates and rebased triangle
  indices. Normals use the inverse transpose of the composed world linear
  transform, followed by the same native-to-renderer axis conversion as the
  positions. Translation and positive unit scale never affect normals;
  mirrored transforms correct triangle winding and normal orientation.
  Missing/zero-length source normals use area-weighted geometric normals; a
  degenerate or unused vertex remains zero rather than inventing a normal.
  Source UVs are copied exactly, not flipped. Dynamic visibility, controller
  animation, skinning, shader effects and alpha-bearing vertex colors are
  not evaluated. SceneFrame RGB represents only the source RGB channels.
* The caller can set `append_nif_mesh(mesh, frame, units, texture_index)` with
  an existing `frame.textures` index or `-1` for untextured. A bound texture
  requires source UVs and a safe diffuse-slot path. Each appended mesh adds
  a triangle-aligned `MeshBatch`; a pre-existing legacy unbatched prefix
  becomes one untextured batch. Invalid prior batch coverage is rejected.
  This is the static diffuse sampling bridge only, not an implementation of
  all Skyrim lighting/material properties.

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
  **only**; CPU decode rejects these explicitly. Vulkan compressed texture
  support is not implemented by this module; the M2 bridge can use the
  supported CPU-decoded RGBA8 bytes.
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

Expected **31 tests pass**: all 24 M1 tests (both stream fixtures, real static mesh decode,
transform composition, graph root handling, every truncated prefix of all
three technical fixtures, corruption of block/version/type/tree/count/triangle
fields, skinned/unsupported diagnostics, safe texture paths and budgets,
known BC1/2/3/4/5 decode samples, DX10 metadata, cube-array mip ordering,
uncompressed RGB24 row padding, and 3000 bounded deterministic mutation probes),
plus seven M2 test groups covering exact UV/RGB transport, normals from both
NIF streams, inverse-transpose/rotation/mirror behavior, geometry-derived missing
normals, strict diffuse slot selection, mixed textured/untextured batch ranges,
and the 256×256 UV diagnostic DDS plus caller-provided RGBA round trip.

An AddressSanitizer + UndefinedBehaviorSanitizer build also passed all 31 test
groups and 3000 mutation probes with halt-on-error enabled. LeakSanitizer was
disabled after it reported its unsupported-under-ptrace environment constraint;
no independent leak-check claim is made.

The public synthetic fixture functions `make_test_nif(true/false)` and
`make_test_dds()` are unchanged from M1; they contain a single original three-vertex
primitive with actual texture UVs, its documented `textures/technical_fixture.dds`
diffuse reference, and a 4×4 BC1 block. M2 adds `make_technical_texture_dds()`:
a 256×256 DX10 RGBA8 sRGB diagnostic image whose red/green channels encode X/Y
and blue alternates in 32-pixel checker squares. These are binary unit/integration
tests, not a game, custom landscape, or proprietary resource. A bounded
`make_rgba8_dds(width,height,rgba,srgb)` helper also serializes caller-owned tight
RGBA8 pixels without resampling or changing their encoded color space.

## M2 integration example

```cpp
const auto nif = sky::assets::make_test_nif();
const auto document = sky::assets::parse_nif(nif);
const auto& mesh = document.meshes.at(0);
// For real Data, read exactly normalised_diffuse_texture_path(mesh) from
// the DataLibrary; the generated bytes below are a technical fixture only.
const auto dds = sky::assets::make_technical_texture_dds();
const auto info = sky::assets::parse_dds(dds);
sky::SceneFrame frame;
frame.textures.push_back({info.width, info.height,
    sky::assets::decode_dds_rgba8(dds,info), info.srgb});
sky::assets::append_nif_mesh(mesh,frame,1.0f,0);
```

Actual world-reference placement and renderer upload/material behavior are
separate modules. This asset module's tests establish decoding and CPU frame
transport; they do not establish device FPS, complete Skyrim material rendering,
or real-game compatibility.
