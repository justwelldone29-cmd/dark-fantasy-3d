# Native Vulkan mesh/material rendering — M3.1

## Scope and implementation

This is an original C++20 native Vulkan backend for inspecting imported
Skyrim-compatible mesh and texture data, **not** an independent game or
a graphics emulator. The renderer contains no game scenery, art, or
proprietary data. M2 adds textured imported meshes and technical terrain
inspection. M3 adds a small, independently streamed dynamic mesh for the
third-person controller/animation inspection proxy; original Skyrim content
is still pending legal local files.

- Android API 26+ on ARM64. `ANativeWindow` is acquired/released by the
  renderer; the caller serializes lifecycle events and rendering on one
  thread.
- Native Vulkan 1.0 instance, Android surface, physical-device selection,
  graphics/presentation queues (including separate queue families),
  swapchain, per-image views and framebuffer, one depth buffer, color/depth
  render pass, triangle pipeline, command pool/buffer, push constants,
  mapped vertex/index buffers, semaphores, and fence.
- FIFO presentation, SRGB color format preference, current surface
  transform, supported composite alpha, dynamic viewport/scissor.
  M3.1 addresses a physical phone report of a sideways/stretched 3D image
  while the native Java overlay remained upright. The logical current
  window extent and the actual image extent are separate. At 90/270
  degrees (or reflected quarter turns), natural image dimensions exchange
  axes. Camera aspect always uses logical width/height, and the clip-space
  camera matrix is pre-multiplied by the current clockwise rotation (and
  horizontal mirror before rotation when required). The selected Vulkan
  `preTransform` equals `currentTransform` whenever supported with the
  corresponding natural image extent. Otherwise select compositor-handled
  `IDENTITY` if supported, keeping the logical dimensions. `INHERIT` leaves
  native presentation properties to the platform; an unsupported layout
  fails explicitly. Do not treat raw swapchain buffer dimensions as touch
  coordinates. `surface_diagnostics()` reports both extents and transform
  flag values for comparing with Android UI dimensions.
- Meshes use `sky::Vertex {position, color, normal, uv}` and `uint32_t`
  triangle indices. Both indexed and non-indexed triangles work; empty
  meshes clear the surface. Indexed `MeshBatch` ranges bind their own
  diffuse texture (or `texture_index=-1` for the one-pixel white fallback).
  Empty batches retain the previous untextured whole-mesh behavior.
  Reject non-finite fields including normals and UVs, invalid camera/FOV,
  out-of-range indices/batches, partial triangles, invalid texture indices,
  inconsistent RGBA8 sizes, and oversized inputs before upload.
- Actual sampled-image textures accept CPU-decoded, tightly packed RGBA8
  data from the asset component. SRGB and linear UNORM formats are selected
  from metadata. UVs are used as supplied (V=0 corresponds to decoded
  row 0); repeat address mode. For each changed texture, a complete
  box-filtered mip chain is generated on CPU and uploaded through a
  mapped staging buffer into an optimal-tiled device image. SRGB RGB
  channels are averaged in linear-light space via a lookup table; alpha
  and linear textures are byte-averaged. Odd-size rows/columns are kept.
  Descriptor sets bind all levels, and linear/trilinear mip filtering is
  used when supported (nearest fallback if the format cannot linear filter).
  Bounds: 64 textures, max 4096 by 4096 each, 64 MiB total base RGBA8 data;
  expanded mip-chain total is capped to ~85.33 MiB, plus tiny white fallback.
  Unusual thin images may have more than 33% relative overhead, but the
  global expanded byte budget still applies.
- Static directional + ambient light and distance fog are opt-in via
  `SceneFrame.terrain_lighting`. Uses imported/derived world-space normals
  and a zero-normal neutral factor fallback; vertex RGB modulates sampled
  RGB, alpha remains opaque. Fog starts 20 metres away and blends into
  clear color with density 0.0065 per metre. These are inspection shaders,
  not Skyrim weather, lighting, or material semantics.
- Right-handed Y-up world; yaw=0 faces -Z, yaw/pitch are radians, positive
  yaw faces +X and positive pitch looks up. Matrix uses Vulkan depth [0,1]
  and flips projection Y for a conventional positive-height viewport.
- One graphics frame in flight, reusable geometrically growing host-visible
  vertex/index buffers, exact texture-content cache, and one transfer
  submission for all changed texture images; transient texture staging
  memory is freed after its upload fence. Explicit flush if memory is not
  host-coherent. `draw_cached(frame, content_revision)` lets a stable
  technical probe update camera/clear/light without rescanning or copying
  the static mesh and texture bytes. The caller must advance the revision
  for ANY vertex/index/batch/texture change; addresses/sizes are also
  checked. Legacy `draw(frame)` revalidates/uploads mesh data and compares
  texture content exactly; stable textures are retained across resize.
  M3 `draw_cached(frame, content_revision, dynamic_mesh)` adds a separate
  world-space CPU-posed mesh (vertex RGB/normals, white fallback material),
  indexed or non-indexed, in the same camera/light/fog/depth pass. Dynamic
  buffers grow geometrically and are reused after the graphics fence; only
  the pose vertices and indices are copied for actor-camera movement.
  The static scene revision stays unchanged when the pose changes, and
  an empty dynamic mesh hides the previous actor. Dynamic mesh bounds are
  65,536 vertices and 196,608 indices; malformed/non-finite pose geometry
  returns `InvalidFrame` before touching GPU data. There is no GPU skeletal
  animation or dynamic texture support in this path. One present
  semaphore per acquired swapchain image, reused only after acquisition of
  that image. Graphics fence reset only immediately before submission; a
  zero-size surface, acquire timeout, or out-of-date swapchain cannot leave
  a frame fence unsignaled.
- Resize/out-of-date and suboptimal surfaces request swapchain recreation;
  `Retry` means try again on a later loop iteration; `SurfaceLost` requires
  reinitialization with a valid window; `InvalidFrame` allows the caller
  to fix input; `Fatal` requires shutdown. Renderer rejects Vulkan CPU
  devices in a shipping Android build.

### Caller contract

```cpp
#include <sky/render.hpp>
sky::render::Renderer renderer;
if (!renderer.initialize(native_window)) {
    // Surface/device unavailable: report renderer.last_error(), no fallback.
}
// Supply real SceneFrame vertex/index data or an intentionally minimal
// technical terrain or NIF test mesh. For a stable probe:
// renderer.draw_cached(frame, revision); // advance revision on content change
// For an independently posed inspection mesh, fill these two arrays with
// world-space Y-up vertices and indices. They may change on every frame.
sky::render::DynamicMesh actor;
// renderer.draw_cached(frame, revision, actor);
// Otherwise renderer.draw(frame) validates and uploads new content.
// Call notify_resize() on NativeActivity resize and handle DrawResult.
// On APP_CMD_TERM_WINDOW:
renderer.shutdown();
```

The two translation units are `src/render/render_core.cpp` and
`src/render/vulkan_android.cpp`. Android linking uses `-lvulkan -landroid
-llog`. Shaders are checked in as original GLSL and generated SPIR-V 1.0
words (`src/render/shaders/mesh_spirv.hpp`), so no shader compiler or
resource files are needed on Android. To regenerate, set the `GLSLANG`
environment variable to a Khronos glslang executable and run
`src/render/shaders/compile.sh`; Python 3 is only needed for generation.
The checked-in shader was generated with glslang 16.7.0. No glslang
binaries are distributed.

## Verification

### 1. Independent host core checks

Run from the project root:

```sh
g++ -std=c++20 -Wall -Wextra -Werror -Iinclude \\
  tests/test_render.cpp src/render/render_core.cpp -o /tmp/sky-render-core-test
/tmp/sky-render-core-test
```

Result: **82 checks passed**, including malformed mesh/index/vertex/normal/UV fields, texture and batch limits, mip-chain layout,
camera translation, yaw/pitch, near/far Vulkan depth, aspect ratio, Y flip,
dynamic mesh bounds/validation, all eight rotation/reflection transforms,
preserved physical aspect/depth, identity fallback and invalid extent rejection,
and explicit rejection of a host presentation fallback.

### 2. ARM64 compile/link check (real Android NDK)

Using official NDK r27d (27.3.13750724) installed only in the project
toolchain working directory (not a system install):

```sh
NDK=tools/android-sdk-local/ndk/android-ndk-r27d
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
CXX="$BIN/aarch64-linux-android26-clang++"
"$CXX" -std=c++20 -Wall -Wextra -Werror -Wno-missing-field-initializers \\
  -fPIC -Iinclude -c src/render/render_core.cpp -o /tmp/sky-render-core.o
"$CXX" -std=c++20 -Wall -Wextra -Werror -Wno-missing-field-initializers \\
  -fPIC -Iinclude -c src/render/vulkan_android.cpp -o /tmp/sky-render-vulkan.o
"$CXX" -shared -static-libstdc++ -Wl,--no-undefined,-z,max-page-size=16384 \\
  /tmp/sky-render-core.o /tmp/sky-render-vulkan.o \\
  -lvulkan -landroid -llog -o /tmp/sky-render-arm64.so
"$BIN/llvm-readelf" -h -d -l /tmp/sky-render-arm64.so
```

Result: real AArch64 Android API 26 shared ELF, all Vulkan/Android symbols
resolved, `DT_NEEDED` references the Android system Vulkan and Android
libraries. All LOAD segments align to 0x4000 (16 KiB). This is only
cross-compilation/link verification; it is **not** a device launch or a
GPU-performance measurement.

### 3. Optional actual host Vulkan WSI/readback smoke

This test opts into `SKY_RENDER_TEST_HEADLESS`, switching only the platform
surface adapter to `VK_EXT_headless_surface` and enabling test-only
swapchain readback. The renderer's instance/device/queue, pipeline,
buffer uploads, depth test, command submission, synchronization,
swapchain creation/recreation, and presentation code execute on a real
Vulkan implementation. Android builds reject the test macro at compile time.

The test used Debian 13 (trixie) x86_64, system Vulkan loader 1.4.309,
Mesa llvmpipe 25.0.7 with LLVM 19.1.7 and the Khronos validation layer
1.4.309.0. The host driver is software and **does not qualify as Android
GPU or performance verification**. The official package files were
extracted only under /tmp, without installing anything globally or
including the binaries in the source repository.

To reproduce with an existing Vulkan SDK/loader and ICD that advertises
`VK_EXT_headless_surface`:

```sh
# Copy just the NDK Vulkan headers if native Vulkan development headers
# are not installed; do not put the Android libc sysroot ahead of host libc.
HEADERS="$(mktemp -d)"
SYSROOT="$NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/include"
cp -r "$SYSROOT/vulkan" "$HEADERS/"
if [ -d "$SYSROOT/vk_video" ]; then cp -r "$SYSROOT/vk_video" "$HEADERS/"; fi
g++ -std=c++20 -Wall -Wextra -Werror -Wno-missing-field-initializers \\
  -DSKY_RENDER_TEST_HEADLESS -Iinclude -I"$HEADERS" \\
  tests/test_render.cpp src/render/render_core.cpp src/render/vulkan_android.cpp \\
  -Wl,-l:libvulkan.so.1 -o /tmp/sky-render-vulkan-smoke
# Set VK_ICD_FILENAMES and VK_LAYER_PATH for your local driver/layer if needed.
VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation \\
VK_LAYER_ENABLES=VK_VALIDATION_FEATURE_ENABLE_SYNCHRONIZATION_VALIDATION_EXT \\
  /tmp/sky-render-vulkan-smoke
```

For the exact temporary Mesa/validation setup used in this verification,
fetch the official Debian packages matching your system:

- [mesa-vulkan-drivers 25.0.7-2+deb13u1 amd64](https://deb.debian.org/debian/pool/main/m/mesa/mesa-vulkan-drivers_25.0.7-2+deb13u1_amd64.deb)
- [vulkan-validationlayers 1.4.309.0-1 amd64](https://deb.debian.org/debian/pool/main/v/vulkan-validationlayers/vulkan-validationlayers_1.4.309.0-1_amd64.deb)

Use `dpkg-deb -x` to an isolated /tmp directory, copy
`lvp_icd.json` and set its `ICD.library_path` to the absolute extracted
`libvulkan_lvp.so` path. Set `VK_ICD_FILENAMES` to that copied manifest,
`VK_LAYER_PATH` to the extracted validation layer's explicit_layer.d
directory, `LD_LIBRARY_PATH` to the extracted layer's lib directory,
and `XDG_CACHE_HOME` to a writable /tmp cache. Dependencies must match
your system. No driver binary is needed in the Android APK.

Result: **78 core checks plus 62 actual Vulkan pixel/lifecycle checks**.
The test reads back the swapchain image: depth sorting, clear/background,
12 repeated presentations, malformed-index rejection and recovery,
zero extent, resize, non-indexed geometry, and shutdown/reinitialization.
M2 additional readback proves UV/row ordering from a 2x2 RGBA texture,
different sampled textures on two batches, white fallback, actual texture
change/re-upload, cached camera/resize frames with zero geometry/texture
reuploads (test-only counters), normal-dependent light including zero
normals, distance fog, and sRGB vs linear texture views. A heavily minified
63x65 checker matches the gamma-aware average reference at two separated
pixels; a linear checker matches byte-average reference, proving mip
minification. Bulk test-only readback returns `HeadlessTestImage
{width,height,rgba8}` in standard RGBA top-to-bottom order for actual
technical fixture previews. Khronos validation layer insertion was observed
(loader debug output); synchronization validation was requested via layer
environment settings. No validation errors or VUID diagnostics were
reported in this run.
M3 checks actual dynamic draw pixels in front of and behind a static textured
surface, actor motion, non-indexed pose rendering, invalid pose rejection and
recovery, camera change and resize, empty/hidden actor, and a dynamic-only
scene. Test-only counters prove no static geometry/texture reupload or dynamic
buffer reallocation during stable-size pose and camera movement.
M3.1 additionally presents a non-square 96x64 upright reference containing
four distinct colored markers, and all eight pretransform orientations. The
same renderer layout/matrix code creates 64x96 raw buffers for quarter
turns and 96x64 otherwise, comparing every returned framebuffer pixel with
the corresponding mathematical reference transformation (at most four
edge-pixel tolerance). No geometry or texture reupload on orientation
changes. The actual headless WSI surface still advertises identity, because
the host driver has no Android compositor; this is real Vulkan geometry,
aspect and raw-image verification, **not** a device preTransform test.

### 4. Integrated M3 location and controller preview

The host-only `tools/location_preview.cpp` exercises the same location
import, runtime controller, camera and NIF-derived rigid posed-mesh path
as the Android shell, then reads the actual Vulkan framebuffer. Build with
the same host headers/ICD setup as above:

```sh
g++ -std=c++20 -O2 -DSKY_RENDER_TEST_HEADLESS -Iinclude -I"$HEADERS" \
  tools/location_preview.cpp src/data/*.cpp src/assets/*.cpp \
  src/world/*.cpp src/runtime/*.cpp src/library.cpp src/import.cpp src/probe.cpp \
  src/render/render_core.cpp src/render/vulkan_android.cpp \
  -Wl,-l:libvulkan.so.1 -lz -pthread -o /tmp/sky-location-preview
# Reuse the Vulkan ICD/layer environment from the headless smoke test.
/tmp/sky-location-preview /tmp/sky-location-work /tmp/location.ppm 2
```

The final argument is seconds of forward/run input. The tool performs fixed
60 Hz simulation ticks and samples actual Vulkan poses every 20 ticks. It
does not manufacture a screenshot or claim host simulation FPS. It checks
that the same static mesh, texture uploads and dynamic capacities persist
through the running sequence. The two-second verification imported all
184 placed references in nine cells, 62,241 world vertices/120,392
triangles. Native runtime simulated 120 steps, moved 9.63006 m at 5.4 m/s
(grounded, unblocked), assembled the 1,144-vertex/2,248-triangle technical
proxy from ten NIF-imported parts, and rendered seven poses at 960x540:
one static geometry upload total, seven dynamic uploads, and only the two
initial dynamic-buffer allocations. This proves technical integration
through the host Vulkan pipeline, not Android device performance or original
Skyrim character animation.

## Limitations and future work

- Actual Android GPU launch, swapchain rotation behavior across phones,
  device-loss handling, performance, and thermal profiling need physical
  device testing. Host software Vulkan proves pipeline/lifecycle logic only.
- Vulkan 1.0 baseline recreation/shutdown uses the common conservative
  `vkDeviceWaitIdle` method. On an implementation without present-fence
  extensions this is not a formal guarantee of WSI presentation completion.
  A production next milestone should use `VK_EXT_swapchain_maintenance1`
  present fences where supported, and deferred swapchain retirement on
  older drivers. Per-image semaphore reuse in normal frames is not subject
  to that limitation.
- RGBA8 diffuse-only sampling, not full Skyrim shaders: no normal/specular/
  parallax maps, alpha/cutout semantics, cubemaps, animated material state,
  original authored mip levels, anisotropy, material blending, shadows,
  weather, skeletal skinning, occlusion/LOD, or multi-frame streaming. M3
  uses a bounded world-space CPU-posed mesh for technical animation tests,
  not Skyrim skeletons, animation graphs or NPC behavior.
  Image staging uses device-local-preferred texture memory; geometry uses
  mapped host-visible memory in M2. A swapchain SRGB format is preferred;
  the non-SRGB fallback does not perform explicit output transfer encoding
  yet, so color appearance can vary by surface format.
- Technical terrain verification uses synthetic WRLD/CELL/LAND and legally
  open CC0 test texture data assembled through the genuine format parsers;
  no original Skyrim Data file has been supplied or rendered.
- DDS parsing/decoding and NIF structural parsing are separate components.
  M2's ability to draw their supported subset does not establish Skyrim
  material, world, quest or gameplay compatibility.

## Primary references

Original code written from the following technical references, not copied
from game binaries or another engine:

- [Android NDK ANativeWindow API](https://developer.android.com/ndk/reference/group/a-native-window)
- [Android Vulkan overview](https://developer.android.com/games/develop/vulkan/overview)
- [Android Vulkan device orientation and pre-rotation](https://developer.android.com/games/optimize/vulkan-prerotation)
- [Khronos surface rotation sample](https://docs.vulkan.org/samples/latest/samples/performance/surface_rotation/README.html)
- [Khronos Vulkan WSI specification](https://docs.vulkan.org/spec/latest/chapters/VK_KHR_surface/wsi.html)
- [Khronos swapchain semaphore reuse](https://docs.vulkan.org/guide/latest/swapchain_semaphore_reuse.html)
- [Khronos swapchain recreation tutorial](https://docs.vulkan.org/tutorial/latest/03_Drawing_a_triangle/04_Swap_chain_recreation.html)
- [Khronos push constants guide](https://docs.vulkan.org/guide/latest/push_constants.html)
- [Khronos glslang compiler](https://github.com/KhronosGroup/glslang) (external tool; not distributed)
