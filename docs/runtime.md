# Papyrus, save and numerical runtime compatibility

This module is a C++20 compatibility component, not a game. It uses no proprietary code, scripts, models, save files, or other Bethesda assets. All binary fixtures are newly constructed numerical/format probes. `include/sky/runtime.hpp`, `src/runtime/runtime.cpp` and `tests/test_runtime.cpp` contain the implementation and tests. The public API takes bounded byte spans; the module has no network or filesystem I/O and depends only on the C++ standard library and the engine's vector type.

## Compatibility status

| Component | Implemented and exercised | Unimplemented / not established |
|---|---|---|
| PEX | Big-endian magic `FA57C0DE`, 3.1/3.2 and Skyrim game ID 1. Header, source path, string table, optional debug metadata, flag names, objects, object parent/state/variables/properties, auto/manual property handlers, states/functions, locals, parameters, typed instruction operands and variadic calls. All 36 Skyrim opcode encodings are recognized. | Other games/versions; decompilation, compiler, linking and authentic Skyrim corpus testing. Compiler username and machine fields are discarded, not retained. |
| Papyrus execution | Single isolated frame; 29 of 36 opcodes implemented (0–22, 26–27, 30–33). Bounded local/parameter slots, scalar values, arithmetic, boolean negation, comparison, branch, return, assignment, restricted casts and concatenation; local scalar-array creation, length, get/set with assignment aliasing. | Calls (method, parent, static), object/native APIs, properties, object references, instance variables, array find/reverse-find, external mutable array references, inheritance dispatch, state transition/event scheduling, latent/asynchronous functions, quest and VMAD binding, save/restore, SKSE. |
| ESS | Read-only header recognition for `TESV_SAVEGAME` version 9 (classic PC) and 12 (SE-family); save number, level, screenshot byte extent, body offset, and SE compression identifier (`0` none, `1` zlib, `2` LZ4). | Actual screenshot decoding, compressed body, plugin list, global data, changeforms, Papyrus heap, VM stacks and resume. Version 12 alone does not establish exact AE/VR/Switch compatibility. |
| Animation | Uniform-scale transform composition, normalized quaternion shortest-arc interpolation, time-sampled ordered keys, parented skeleton world poses with cycle/index validation. | NIF skinning linkage, bone palette and inverse bind import, HKX data readers, Havok behavior graphs, animation blending layers, ragdolls. |
| Physics primitives | Axis-aligned bounding boxes, inclusive overlap, ray/AABB intersection with metric distance after direction normalization and entry normal. | Collision mesh decoding, shape/compound import, Havok dynamics, constraint solver, character controller and world integration. |

These are **synthetically verified foundations**, not a working full Papyrus runtime, Havok replacement, save loader, or evidence that the game starts on Android. Returning `Unsupported` is intentional: there are no fake native API return values, object handles or invented quest behaviors. Tests must be repeated with legally supplied original Data files; compiled scripts should initially be parsed and inventoried without running world-facing operations.

## Public API and bounded parsing

`parse_pex(std::span<const uint8_t>, Limits)` returns a typed `PexFile`. `ParseError` reports `Malformed`, `Truncated`, `Limit` or `Unsupported`, including the byte offset. Parsing checks each read, table count, aggregate member count, string index, object extent, operand kind, flags, function argument encoding and trailing data. The default limits include a 32 MiB PEX size, 8 MiB aggregate string bytes, 4096 objects, 262144 aggregate members, 524288 instructions, 1048576 operands and debug lines each, and 256 arguments per call. Callers may impose tighter limits. Unsupported layouts are rejected, not skipped blindly.

`execute(file, function, args, VmLimits)` returns an `ExecutionResult` with status, instruction count and PC. Only a selected function in its own local frame runs. A return must match its declared type; missing/incorrect slots, out-of-bounds indices and invalid branch targets produce `InvalidProgram`. The default budget is 100000 instructions, 1024 slots, 128 elements per scalar array and 8192 cumulatively allocated values, per-string length 65535 bytes and 2 MiB cumulative string bytes. Nonfinite floating values, signed integer overflow and division by zero are rejected. Budget exhaustion produces `BudgetExceeded`. Casts cover numeric and boolean scalars, integer-string parsing, and Int/Bool-to-String; other conversions explicitly fail. Identifier lookup is ASCII case-insensitive; string literal comparison is byte equality in this milestone. Exact original VM coercion, overflow, localization and string behavior are not verified yet. Array and arithmetic limits are conservative engine limits, not claims about all official Papyrus edge cases.

The `inspect_ess()` API intentionally discards personal/player-location strings and exposes only technical fields. It validates screenshot size with multiplication bounds and validates the header's declared byte extent, but does not touch the body after the screenshot. The returned offsets enable a separate future payload reader. Its limits guard header and screenshot bytes independently, and no decompression is attempted.

An original in-memory PEX fixture supplies a numerical function `SumLoop(10) == 45` for repeatable host/Android diagnostics. No asset directories or visual level are created by this module:

```cpp
#include "sky/runtime.hpp"
#include <array>

using namespace sky::runtime;
auto bytes = make_technical_pex_fixture();
auto file = parse_pex(bytes);
if (const auto* fn = find_function(file, "Technical", "", "SumLoop")) {
    const std::array<Value, 1> args{Value(std::int32_t{10})};
    const auto value = execute(file, *fn, args);
    // value.ok() == true; std::get<std::int32_t>(value.value) == 45.
}
```

The engine's Android probe may invoke `technical_self_test(&detail)`, which parses and executes that fixture, rejects a truncation and verifies a two-joint skeleton and ray/AABB. This proves selected runtime codepaths, not original game compatibility or physical Android-device execution.

## Public format research and licensing

The implementation is original C++ based on wire-format facts and interoperable data structures. No source from the references below is vendored or linked, and no binary samples or game resources from them were used. Versions are pinned so future compatibility research can reproduce the format assumptions:

- [Cutleast/sse-pex-interface 1.0.0, commit `46cc7dadb7ca8b5bd4cb15140fb7067aea7cda95`](https://github.com/Cutleast/sse-pex-interface/tree/46cc7dadb7ca8b5bd4cb15140fb7067aea7cda95), MIT. `src/sse_pex_interface/sections/{header,object,object_data,instruction,property,variable_data,function}.py` were consulted for Skyrim endianness, header fields/version, sized objects (including the four-byte size but excluding the object-name index), property flags, value types and call-operand layout.
- [Orvid/Champollion, commit `bc961a0bdfb4831f8240e6dacee0818b4bf81e00`](https://github.com/Orvid/Champollion/tree/bc961a0bdfb4831f8240e6dacee0818b4bf81e00), LGPL-3.0 according to upstream project documentation. `Pex/FileReader.cpp` and `Pex/Instruction.hpp/.cpp` were consulted to cross-check Skyrim-specific fields and the opcode/argument table. No decompiler or its code is incorporated.
- [mdfairch/FallrimTools, commit `61bb57d895f023617cb55045a4907849fd1ff566`](https://github.com/mdfairch/FallrimTools/tree/61bb57d895f023617cb55045a4907849fd1ff566), [Header.java](https://github.com/mdfairch/FallrimTools/blob/61bb57d895f023617cb55045a4907849fd1ff566/src/main/java/resaver/ess/Header.java) and [CompressionType.java](https://github.com/mdfairch/FallrimTools/blob/61bb57d895f023617cb55045a4907849fd1ff566/src/main/java/resaver/ess/CompressionType.java), Apache-2.0 notices on reviewed files. These were consulted for PC TESV header sizes, little-endian fields, screenshot byte widths and SE compression metadata. No ReSaver parser code is copied.

These references are technical references, not promises of compatibility with any official or proprietary runtime. The only necessary license for future game resource use/verification is the user's authorized access to their own original installation; no original resources belong in the repository or release.

## Verification

The independent host test suite constructs binary fixtures separate from `make_technical_pex_fixture()` and checks valid and malformed header/object/string/instruction structures, every truncated prefix of the production fixture, property and debug structures, variadic operand counts, resource bounds, scalar VM arithmetic and branches, failure statuses, allocation constraints, save-header layouts, quaternion/transform composition, hierarchy validation and ray/AABB intersections. 5,000 deterministic mutated PEX input cases were attempted. The initial standalone strict-warning host run completed **358 assertions** (the mutation loop is counted as a single assertion) with success. A second AddressSanitizer + UndefinedBehaviorSanitizer host run also completed all 358 assertions; LeakSanitizer was disabled because the managed test environment prevents its process inspection. Results are not evidence of physical ARM64 runtime execution.

Reproduce the isolated test without external libraries:

```sh
g++ -std=c++20 -O1 -Wall -Wextra -Wpedantic -Werror -Iinclude \
    src/runtime/runtime.cpp tests/test_runtime.cpp -o /tmp/test_sky_runtime
/tmp/test_sky_runtime
```

## Integration priorities once files are available

1. Enumerate user-owned loose `.pex` and BSA script entries through the asset resolver. Parse-only diagnostics record format/versions, counts, unsupported data and byte offsets. Use locally verified corpus statistics to prioritize VM work.
2. Load script attachments from plugin `VMAD`, bind object identity and FormIDs to the data/world model, implement class inheritance and state-aware call/property dispatch with bounded frames. Native game APIs must be individually implemented and tested, not stubbed for success.
3. Implement event queue, persistent script instances, latent functions, timers, stack/heap validation and ESS reading against authorized fixture saves. Verify exact VM semantics against known calculations and game-generated saves before claiming compatibility.
4. Bridge parsed NIF skeleton/bind information to the numeric transform functions, then implement validated PC Skyrim animation and collision resource import; select a license-compatible native Android physics backend. HKX behavior/rig parsing and physical world behavior remain separate work.

## M2 technical terrain motion diagnostic

`step_terrain_motion()` is a model-independent, deterministic ground-following kinematic step in engine Y-up/metres. It takes feet position, horizontal velocity (x/z, m/s), elapsed seconds and a delegate `TerrainHeight = std::function<std::optional<float>(Vec3)>`. It neither creates a level nor accesses game files. A caller can pass the actual LAND height sampler from the loaded world index. At every attempted position, it samples the center plus eight points on a circular footprint, using the highest sampled height as support; this keeps the approximate foot volume on top of sampled terrain instead of intersecting it. It estimates the surface gradient from central and ring differences, rejects excessive slopes independently of ledge height, checks up/down step limits, checks the entire horizontal footprint and configured body height against finite world bounds, and refuses unavailable/nonfinite samples. Movement is subdivided to a maximum distance per step; speed, frame duration and subdivision count are bounded. The optional deterministic one-axis fallback allows motion tangent to blocked terrain instead of teleporting through it.

Default technical settings: radius 0.30 m; body height 1.80 m; step-up 0.30 m; step-down 0.45 m; maximum slope 50°; max horizontal substep 0.15 m (also limited to half radius); speed 12 m/s; dt 0.25 s; 32 subdivisions (configurable to at most 128). Default finite bounds span ±1,000,000 m in X/Z and ±100,000 m in Y; a caller should tighten these to the current technical data set/world. Bounds check body height only; it is not ceiling/environment collision. A call performs at most 9 queries per footprint, at most three attempted footprints per subdivision (full motion plus axes fallback), and one initial footprint. With default maximum subdivisions and sliding this is at most 873 queries.

Result fields indicate `.grounded`, `.moved` (horizontal movement), `.blocked` (any requested substep was refused), `.clamped` (speed/time/displacement capped), `.status`, `.substeps`, and the last supported `.feet`. `TerrainMotionStatus` distinguishes valid grounding, bounds, missing terrain, slope or step limits, and invalid input. When initial ground is unavailable no artificial plane is supplied. The starting feet Y is re-sampled; a spawn must be within valid loaded terrain by at least the footprint radius. Initial steep slopes are reported as blocked, so diagnostic spawn points should be walkable.

Example bridge (assuming authorized import is already loaded):

```cpp
// Camera yaw and movement vector belong to the caller; this is only ground following.
const sky::runtime::TerrainHeight height = [&](sky::Vec3 p) {
    return world_index.sample_height(worldspace_form_id, p);
};
const auto motion = sky::runtime::step_terrain_motion(feet, horizontal_velocity, seconds, height);
if (motion.grounded) {
    feet = motion.feet;
    camera.position = {feet.x, feet.y + 1.65f, feet.z};
}
```

This is a finite sampled-heightfield approximation, **not Havok compatibility, a true swept capsule or complete character physics**. Features narrower than the sampling pattern may not be detected. There is no gravity, jumping, dynamic collision, rigid bodies, obstacles, ceiling tests, gameplay, NPC behavior or proprietary movement/animation code. Real terrain should be sampled through decoded LAND data, not a secretly generated decorative world. In M2 the module added **25 deterministic test assertions** (383 total) for flat/diagonal movement, consistency across flat-terrain frame partitions, slope/ledge/missing-ground handling, sample/step caps, finite body bounds, sliding and malformed input. The integrated synthetic numerical probe also verifies a sloped heightfield. All previously implemented PEX, ESS, skeleton and ray/AABB tests remain present.

M2 verification also passed ASan + UBSan on the 383-assertion suite (LeakSanitizer disabled due to sandbox process-inspection restrictions). An independent host integration smoke test linked the production runtime, data and world modules, opened the generated 3×3 TES5 technical LAND fixture and provided `world::Index::sample_height` as the callback. From `{29.26, -6.58898, -29.26}` m, 100 updates of 0.1 s at 2.5 m/s reached `{54.26, 4.09544, -29.26}` m with zero blocked or ungrounded updates. This is native host integration of original test-fixture data formats, not a physical Android or original Skyrim corpus test.

## M3 third-person import/locomotion diagnostic

M3 adds a third-person inspection controller for the technical terrain and imported synthetic mannequin. It is not a player actor, new RPG, Skyrim animation implementation, or world simulation. `ThirdPersonState` stores grounded feet, planar velocity, measured speed, facing heading, smoothed orbit camera and gait parameters. `initialize_third_person()` requires a valid walkable loaded footprint; `update_third_person()` accepts analog camera-relative joystick axes and orbit look deltas. `+move_y` advances along the camera heading, `+move_x` moves right, look deltas are radians. Direction normalization prevents a diagonal speed bonus. The controller accelerates and decelerates toward requested walk/run speed (defaults 2.2 and 5.4 m/s), delegates every ground motion to `step_terrain_motion()`, and blends facing toward actual travelled direction. It consumes actual horizontal displacement, not input intent, for gait phase and measured speed; blocked movement cannot invent running progress. If initial terrain support becomes unavailable the current location is retained and velocity is cleared.

The orbit camera uses a 1.35 m shoulder/pivot height, 4.2 m requested boom and 65° FOV by default. Orbit yaw uses shortest-angle smoothing and pitch is clamped to [-1.05, 0.35] radians. Focus tracks the avatar with exponential smoothing. A bounded heightfield sample sweep shortens the boom if available terrain would intersect it; shortening is immediate, length recovery is smoothed. The camera collision test consumes at most the configured 64 sweep samples (24 by default), plus focus/candidate checks. This is a conservative heightfield line-sample approximation only, not a geometric raycast against placed NIF geometry; no collision against trees, buildings or other reference meshes.

`third_person_proxy_pose()` generates ten world-space joint-local rigid transforms from the numeric gait state. The asset-side `assets::make_technical_avatar_parts()` constructs and loads ten original synthetic NIF part resources, independent of this controller. The fixed ordering and pivots are torso (hip), head (neck), left upper/lower arm, right upper/lower arm, left thigh/shin, right thigh/shin. Model parts are Y-up metres, forward = -Z, pivot at the corresponding shoulder/hip/elbow/knee/neck. Torso base is 0.90 m above support, head offset 0.62 m; shoulder local offsets ±0.26 m, +0.48 m; upper arm length 0.30 m; leg hip offsets ±0.12 m; thigh length 0.43 m. The imported meshes remain separate data. Procedural alternating limb swing and knee/arm bend are driven by distance and measured walk/run blend, with modest torso lean and bob. This is a rigid articulated technical mannequin, not skinning, retargeting, original Skyrim animation, inverse kinematics or a fully foot-locked walk cycle.

`build_third_person_proxy_mesh()` assembles the transformed part vertices, transformed unit normals and rebased indices into caller-owned reusable dynamic vectors. It accepts exactly ten nonempty untextured `SceneFrame` part meshes, checks limits (100000 vertices, 300000 indices), finite attributes, index bounds and declared texture use, and never mutates terrain or imported parts. Asset generation/loading occurs once; only the dynamic vertices/indices are updated during inspection. This separates static CELL/LAND/NIF rendering from per-frame avatar motion:

```cpp
// Model parts are imported once, as part of the test-mode setup.
auto parts = sky::assets::make_technical_avatar_parts();
sky::runtime::ThirdPersonState state;
if (sky::runtime::initialize_third_person(state, spawn, yaw, terrain_height)) {
    sky::render::DynamicMesh avatar;
    sky::runtime::ThirdPersonInput input;
    input.move_y = 1.0f;
    input.run = true;
    if (sky::runtime::update_third_person(state, input, dt, terrain_height) &&
        sky::runtime::build_third_person_proxy_mesh(state, parts, avatar.vertices, avatar.indices)) {
        terrain_frame.camera = state.camera;
        renderer.draw_cached(terrain_frame, unchanged_terrain_revision, avatar);
    }
}
```

M3 added **44 runtime checks** (427 total). The host suite checks movement, walk/run target speeds, diagonal normalization, acceleration/deceleration, heading-relative motion, yaw seam and pitch bounds, smoothed camera tracking/boom shortening and recovery, missing terrain, invalid inputs, alternating gait, idle/blocked distance behavior, joint pivots and quaternion normalization, normal/position transforms, mesh index rebasing, array reuse and malformed mesh rejection. All M1 and M2 runtime assertions and malformed PEX mutations remain intact.

An independent host integration run linked the actual runtime/data/world/assets modules, parsed the generated M3 ESM with nine LAND cells, sampled the decoded heightfield, loaded the ten synthetic BS100 NIF mannequin parts and updated/reassembled their dynamic geometry over 120 steps at 1/60 s. Results: 9.63006 m travelled in two seconds, measured speed 5.4 m/s, no blocked updates, final feet `{24.7311, 6.57626, 20.8059}` m, camera `{22.6291, 9.18579, 24.6536}` m, and 1144 dynamic vertices / 2248 triangles. These host update intervals are simulation time steps, **not Android FPS measurements**. Original Skyrim actor geometry, animation, physics, Papyrus events and behavior graph compatibility remain unverified/unimplemented.

The M3 strict-warning C++20 standalone run and AddressSanitizer + UndefinedBehaviorSanitizer run each passed **427/427** assertions (LeakSanitizer disabled because the managed test environment prevents its process inspection). Production runtime source is frozen for integration.
