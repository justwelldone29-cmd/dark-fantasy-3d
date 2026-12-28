#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <span>
#include <stdexcept>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

#include "sky/types.hpp"

namespace sky::data { class Plugin; struct RecordPayload; }

namespace sky::runtime {

// All structures contain only data. parse_pex never executes bytecode or performs I/O.
struct Limits {
    std::size_t max_pex_bytes = 32 * 1024 * 1024;
    std::size_t max_string_bytes = 8 * 1024 * 1024;
    std::size_t max_objects = 4096;
    std::size_t max_members = 262144;
    std::size_t max_instructions = 524288;
    std::size_t max_operands = 1048576;
    std::size_t max_call_arguments = 256;
    std::size_t max_debug_lines = 1048576;
    std::size_t max_ess_header_bytes = 64 * 1024;
    std::size_t max_ess_screenshot_bytes = 64 * 1024 * 1024;
};

enum class ParseIssue { Malformed, Truncated, Limit, Unsupported };
class ParseError final : public std::runtime_error {
public:
    ParseError(ParseIssue issue, std::size_t offset, std::string message);
    ParseIssue issue;
    std::size_t offset;
};

using StringIndex = std::uint16_t;
struct Identifier { StringIndex index; };
struct StringLiteral { StringIndex index; };
using Operand = std::variant<std::monostate, Identifier, StringLiteral,
                             std::int32_t, float, bool>;

enum class Op : std::uint8_t {
    Nop=0, IAdd=1, FAdd=2, ISub=3, FSub=4, IMul=5, FMul=6,
    IDiv=7, FDiv=8, IMod=9, Not=10, INeg=11, FNeg=12, Assign=13,
    Cast=14, CmpEq=15, CmpLt=16, CmpLe=17, CmpGt=18, CmpGe=19,
    Jump=20, JumpTrue=21, JumpFalse=22, CallMethod=23, CallParent=24,
    CallStatic=25, Return=26, StrCat=27, PropGet=28, PropSet=29,
    ArrayCreate=30, ArrayLength=31, ArrayGet=32, ArraySet=33,
    ArrayFind=34, ArrayRFind=35
};

struct Instruction {
    Op op = Op::Nop;
    std::vector<Operand> operands; // fixed typed operands
    std::vector<Operand> variadic; // call arguments; encoded count validated and omitted here
};
struct TypedName { StringIndex name=0, type=0; };
struct Variable {
    TypedName declaration;
    std::uint32_t user_flags=0;
    Operand default_value;
};
struct Function {
    StringIndex return_type=0, doc=0;
    std::uint32_t user_flags=0;
    std::uint8_t flags=0; // 1 = global, 2 = native
    std::vector<TypedName> parameters, locals;
    std::vector<Instruction> instructions;
};
struct NamedFunction { StringIndex name=0; Function body; };
struct State { StringIndex name=0; std::vector<NamedFunction> functions; };
struct Property {
    StringIndex name=0, type=0, doc=0;
    std::uint32_t user_flags=0;
    std::uint8_t flags=0;
    std::optional<StringIndex> auto_variable;
    std::optional<Function> getter, setter;
};
struct Object {
    StringIndex name=0, parent=0, doc=0, auto_state=0;
    std::uint32_t user_flags=0;
    std::vector<Variable> variables;
    std::vector<Property> properties;
    std::vector<State> states;
};
struct PexHeader {
    std::uint8_t major=0, minor=0;
    std::uint16_t game=0;
    std::uint64_t compile_time=0;
    // Compiler username/machine are parsed and discarded (not needed by the runtime).
    std::string source_name;
};
struct DebugFunction {
    StringIndex object=0, state=0, name=0;
    std::uint8_t kind=0;
    std::vector<std::uint16_t> lines;
};
struct UserFlag { StringIndex name=0; std::uint8_t bit=0; };
struct PexFile {
    PexHeader header;
    std::vector<std::string> strings;
    std::optional<std::uint64_t> debug_time;
    std::vector<DebugFunction> debug_functions;
    std::vector<UserFlag> user_flags;
    std::vector<Object> objects;
    std::string_view string(StringIndex index) const;
};
PexFile parse_pex(std::span<const std::uint8_t> bytes, const Limits& limits = {});
const char* opcode_name(Op op) noexcept;
bool can_execute_opcode(Op op) noexcept;

// Restricted technical interpreter. Only locals/parameters; no native, object, world,
// event, save, host, or filesystem side effects. Arrays are bounded scalar arrays.
struct Array;
using Value = std::variant<std::monostate, std::int32_t, float, bool, std::string,
                           std::shared_ptr<Array>>;
enum class ElementType { Int, Float, Bool, String };
struct Array { ElementType element_type=ElementType::Int; std::vector<Value> elements; };
enum class VmStatus { Success, InvalidProgram, Unsupported, BudgetExceeded };
struct VmLimits {
    std::size_t instruction_budget = 100000;
    std::size_t max_frame_slots = 1024;
    std::size_t max_array_length = 128;
    std::size_t max_array_values = 8192; // cumulative allocation during a run
    std::size_t max_string_length = 65535;
    std::size_t max_string_bytes = 2 * 1024 * 1024; // cumulative allocations/copies
};
struct ExecutionResult {
    VmStatus status=VmStatus::InvalidProgram;
    Value value;
    std::size_t instructions_executed=0;
    std::size_t pc=0;
    std::string detail;
    bool ok() const noexcept { return status == VmStatus::Success; }
};
ExecutionResult execute(const PexFile& script, const Function& function,
                        std::span<const Value> args = {}, const VmLimits& limits = {});
// Finds a named function in a particular object/state. Names are ASCII case insensitive.
const Function* find_function(const PexFile& script, std::string_view object,
                              std::string_view state, std::string_view function) noexcept;

enum class EssEdition { Legendary, SpecialFamily };
enum class EssCompression { None, Zlib, Lz4 };
struct EssHeader {
    std::uint32_t header_bytes=0, version=0, save_number=0, level=0;
    EssEdition edition=EssEdition::Legendary;
    EssCompression compression=EssCompression::None;
    std::uint32_t screenshot_width=0, screenshot_height=0;
    std::size_t screenshot_offset=0, screenshot_bytes=0, body_offset=0;
    // Header only: no payload decompression, changeform, plugin, or Papyrus heap loading.
};
EssHeader inspect_ess(std::span<const std::uint8_t> bytes, const Limits& limits = {});

// Classic TES IV script record inspection. Oblivion's SCPT bytecode is not Papyrus.
// No script source/compiled instructions are returned or executed by this API.
struct OblivionScriptLimits {
    std::size_t max_payload_bytes=16*1024*1024;
    std::size_t max_fields=262144, max_locals=65536, max_references=65536;
    std::size_t max_name_bytes=1024, max_source_bytes=8*1024*1024, max_compiled_bytes=8*1024*1024;
};
struct OblivionScriptHeader {
    std::uint32_t unused=0, reference_count=0, compiled_size=0;
    // Sources disagree on whether this field is the variable count or last index.
    std::uint32_t variable_field=0, script_type=0; // 0 object, 1 quest, 0x100 effect
};
struct OblivionScriptLocal {
    std::uint32_t index=0, raw_flags=0;
    std::string name;
};
enum class OblivionReferenceKind { FormId, LocalVariable };
struct OblivionScriptReference {
    OblivionReferenceKind kind=OblivionReferenceKind::FormId;
    std::uint32_t value=0; // raw SCRO FormID or SCRV local variable index, not resolved
};
struct OblivionScriptInfo {
    std::uint32_t raw_form_id=0;
    std::string editor_id;
    std::optional<OblivionScriptHeader> header;
    std::vector<OblivionScriptLocal> locals;
    std::vector<OblivionScriptReference> references;
    bool deleted=false, has_source=false, has_compiled=false, has_legacy_header=false;
    std::size_t source_bytes=0, compiled_bytes=0, legacy_header_bytes=0, unknown_fields=0;
    // Stale compiler counts are surfaced rather than guessed or used for allocation.
    bool compiled_and_reference_counts_match=false;
    bool variable_field_equals_local_count=false, variable_field_equals_max_index=false;
};
OblivionScriptInfo inspect_oblivion_script_payload(const data::RecordPayload&, std::uint32_t raw_form_id,
                                                   const OblivionScriptLimits& = {});
OblivionScriptInfo inspect_oblivion_script(const data::Plugin&, std::size_t record_index,
                                           const OblivionScriptLimits& = {});

// TES4SAVEGAME PC classic header recognition only (separate from TESV ESS).
// The header byte count includes the RGB screenshot; player/location strings and
// timestamp bytes are skipped, not retained. The master list/body is not parsed.
struct OblivionEssHeader {
    std::uint8_t major=0, minor=0;
    std::uint32_t header_version=0, header_bytes=0, save_number=0;
    std::uint16_t level=0;
    std::uint32_t declared_screenshot_size=0, screenshot_width=0, screenshot_height=0;
    std::size_t screenshot_offset=0, screenshot_bytes=0, masters_offset=0;
};
OblivionEssHeader inspect_oblivion_ess(std::span<const std::uint8_t>, const Limits& = {});

// Numeric, model-independent compatibility primitives; not a Havok/HKX loader.
struct Quat { float x=0, y=0, z=0, w=1; };
struct Transform { Vec3 translation{}; Quat rotation{}; float scale=1; };
struct Keyframe { float seconds=0; Transform local; };
Transform interpolate_transform(const Transform& a, const Transform& b, float t);
Transform sample_transform(std::span<const Keyframe> keys, float seconds);
Transform compose_transform(const Transform& parent, const Transform& local);
std::vector<Transform> evaluate_skeleton(std::span<const std::int32_t> parents,
                                         std::span<const Transform> local_pose);
struct Aabb { Vec3 min, max; };
struct RayHit { float distance=0; Vec3 normal{}; };
bool overlaps(const Aabb& a, const Aabb& b) noexcept;
// direction may be non-unit; hit.distance in metres, not parametric units.
std::optional<RayHit> raycast_aabb(Vec3 origin, Vec3 direction, const Aabb& bounds,
                                  float max_distance) noexcept;

// Technical ground-follow kinematics over a heightfield in engine Y-up metres.
// This samples a capsule-like footprint; not swept mesh collision, a dynamics solver or Havok.
using TerrainHeight = std::function<std::optional<float>(Vec3)>;
struct TerrainMotionLimits {
    Aabb bounds{{-1000000.0f,-100000.0f,-1000000.0f},
                { 1000000.0f, 100000.0f, 1000000.0f}};
    float radius=0.30f; // horizontal support footprint
    float body_height=1.80f; // bounds check only, no ceiling collision
    float max_step_up=0.30f, max_step_down=0.45f;
    float max_slope_degrees=50.0f;
    float max_substep=0.15f;
    float max_speed=12.0f, max_dt=0.25f;
    std::uint32_t max_substeps=32; // maximum 128 accepted
    bool slide_along_boundaries=true;
};
enum class TerrainMotionStatus { Grounded, Bounds, MissingTerrain, SlopeLimit, StepLimit, InvalidInput };
struct TerrainMotionResult {
    Vec3 feet{};
    TerrainMotionStatus status=TerrainMotionStatus::InvalidInput;
    bool grounded=false, moved=false, blocked=false, clamped=false;
    std::uint32_t substeps=0;
};
// Horizontal input x/z in m/s, elapsed seconds; input y is ignored for motion.
// The current feet Y is re-sampled at the initial footprint (spawn/re-ground).
// Optional height query returns the terrain Y in metres, nullopt for unavailable ground.
// Callback exceptions propagate. Missing/nonfinite samples stop rather than inventing ground.
TerrainMotionResult step_terrain_motion(Vec3 feet, Vec3 horizontal_velocity, float dt,
                                       const TerrainHeight& height,
                                       const TerrainMotionLimits& limits = {});

// Technical third-person locomotion shell (no player/NPC/game simulation).
// +move_y is forward along camera yaw; +move_x is right. Look deltas are radians.
struct ThirdPersonInput {
    float move_x=0, move_y=0, look_yaw=0, look_pitch=0;
    bool run=false;
};
struct ThirdPersonLimits {
    TerrainMotionLimits terrain{};
    float walk_speed=2.2f, run_speed=5.4f, acceleration=12.0f, deceleration=18.0f;
    float facing_rate=16.0f, orbit_rate=22.0f, follow_rate=13.0f, boom_return_rate=10.0f;
    float pivot_height=1.35f, orbit_distance=4.2f, camera_clearance=.25f;
    float min_pitch=-1.05f, max_pitch=.35f, max_look_delta=1.5f;
    float walk_stride=1.35f, run_stride=2.35f, fov_degrees=65.0f;
    std::uint32_t boom_samples=24; // maximum 64
};
struct ThirdPersonState {
    Vec3 feet{}, velocity{}, camera_focus{};
    float facing_yaw=0, orbit_yaw=0, orbit_pitch=-.30f;
    float target_yaw=0, target_pitch=-.30f, camera_distance=0;
    float gait_phase=0, gait_weight=0, run_weight=0, speed=0;
    Camera camera{};
    bool initialized=false, grounded=false, blocked=false, camera_obstructed=false;
};
// Initializes only at an available, walkable footprint; no invented fallback ground.
bool initialize_third_person(ThirdPersonState&, Vec3 spawn_feet, float yaw,
                             const TerrainHeight&, const ThirdPersonLimits& = {});
// Smooth orbit, bounded walk/run movement and distance-driven gait. Invalid input
// returns false; blocked horizontal movement is a valid update and reports state.blocked.
bool update_third_person(ThirdPersonState&, const ThirdPersonInput&, float dt,
                         const TerrainHeight&, const ThirdPersonLimits& = {});

// Original technical mannequin part joint order; Y up, local forward -Z, joint origin.
// Local pivots are torso at hip, head at neck; upper limbs at shoulders/hips,
// lower limbs at elbows/knees. Asset meshes remain separate, not sourced from Skyrim.
enum class ProxyPart : std::size_t {
    Torso, Head, LeftUpperArm, LeftLowerArm, RightUpperArm, RightLowerArm,
    LeftThigh, LeftShin, RightThigh, RightShin, Count
};
inline constexpr std::size_t proxy_part_count=static_cast<std::size_t>(ProxyPart::Count);
std::array<Transform,proxy_part_count> third_person_proxy_pose(const ThirdPersonState&);
// Assembles a posed untextured dynamic mesh from exactly 10 separately imported
// joint-local part meshes. Reuses output capacities; no static scene mutation.
// Returns false (and leaves output empty) on malformed parts or invalid state.
bool build_third_person_proxy_mesh(const ThirdPersonState&, std::span<const SceneFrame> parts,
                                  std::vector<Vertex>& vertices,
                                  std::vector<std::uint32_t>& indices);

// Original in-memory format fixture, not sampled from or reconstructed from game assets.
std::vector<std::uint8_t> make_technical_pex_fixture();
bool technical_self_test(std::string* detail = nullptr);
} // namespace sky::runtime
