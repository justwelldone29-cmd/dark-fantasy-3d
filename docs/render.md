# Native Vulkan mesh-rendering milestone

## Scope and implementation

This is an original minimal C++20 Vulkan backend for inspecting imported
Skyrim-compatible mesh data, **not** an independent game or a graphics
emulator. It deliberately ships no scenery, art, or proprietary data.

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
- Meshes use `sky::Vertex {position, color}` and `uint32_t` triangle indices.
  Both indexed and non-indexed triangles work; empty meshes clear the
  surface. Reject non-finite fields, invalid camera/FOV, out-of-range indices,
  partial triangle lists, and oversized inputs before upload.
- Right-handed Y-up world; yaw=0 faces -Z, yaw/pitch are radians, positive
  yaw faces +X and positive pitch looks up. Matrix uses Vulkan depth [0,1]
  and flips projection Y for a conventional positive-height viewport.
- One frame in flight, reusable geometrically growing host-visible mapped
  buffers, explicit flush if memory is not host-coherent. One present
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
// technical test mesh. Call notify_resize() on NativeActivity resize.
// Handle return status from draw(frame), as described in render.hpp.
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

Result: **23 checks passed**, including malformed mesh/index/vertex data,
camera translation, yaw/pitch, near/far Vulkan depth, aspect ratio, Y flip,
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

Result: **21 core checks plus 11 actual Vulkan pixel/lifecycle checks**.
The test reads back the swapchain image: the foreground red indexed triangle
remains visible over a later-drawn overlapping blue farther triangle,
proving depth testing; background corner is green. It then executes 12
repeated presentations, rejects a bad index and recovers, defers a zero
extent, resizes 64x64 to 96x72, verifies non-indexed blue geometry and
magenta clear-only output, and shuts down/reinitializes successfully.
Khronos validation layer insertion was observed (loader debug output);
synchronization validation was requested via layer environment settings.
No validation errors or VUID diagnostics were reported in this run.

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
- No DDS sampling, UV/material bindings, lighting model, shadows, fog,
  weather, skeletal skinning, asset caching, occlusion/LOD, or device-local
  staging yet. The current pipeline renders imported colored triangles only.
  DDS parsing/decoding and NIF structural parsing are separate components;
  neither alone means the original Skyrim materials render.
- Only minimal generated validation geometry was used. Compatibility with
  original Skyrim Data is untested until the legal game files are supplied.

## Primary references

Original code written from the following technical references, not copied
from game binaries or another engine:

- [Android NDK ANativeWindow API](https://developer.android.com/ndk/reference/group/a-native-window)
- [Android Vulkan overview](https://developer.android.com/games/develop/vulkan/overview)
- [Khronos Vulkan WSI specification](https://docs.vulkan.org/spec/latest/chapters/VK_KHR_surface/wsi.html)
- [Khronos swapchain semaphore reuse](https://docs.vulkan.org/guide/latest/swapchain_semaphore_reuse.html)
- [Khronos swapchain recreation tutorial](https://docs.vulkan.org/tutorial/latest/03_Drawing_a_triangle/04_Swap_chain_recreation.html)
- [Khronos push constants guide](https://docs.vulkan.org/guide/latest/push_constants.html)
- [Khronos glslang compiler](https://github.com/KhronosGroup/glslang) (external tool; not distributed)
