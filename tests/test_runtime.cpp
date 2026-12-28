#include "sky/runtime.hpp"

#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <cstdint>
#include <iostream>
#include <limits>
#include <random>
#include <stdexcept>
#include <string_view>

using namespace sky::runtime;
using sky::Vec3;
namespace {

int checks=0;
void check(bool yes,const char* name) {
    ++checks;
    if(!yes) throw std::runtime_error(name);
}
template<class F> void parse_rejected(F&& f,ParseIssue issue,const char* name) {
    try {f();} catch (const ParseError& e) {check(e.issue==issue,name);return;}
    check(false,name);
}
template<class F> void parse_rejected(F&& f,const char* name) {
    try {f();} catch (const ParseError&) {check(true,name);return;}
    check(false,name);
}
template<class F> void invalid_argument(F&& f,const char* name) {
    try{f();}catch(const std::invalid_argument&){check(true,name);return;}
    check(false,name);
}
bool approx(float a,float b) {return std::abs(a-b)<0.0001f;}

// An independent byte writer local to tests. It has no reference to production fixture builder.
struct Bytes {
    bool big=true;
    std::vector<std::uint8_t> v;
    void u8(std::uint8_t n){v.push_back(n);}
    void number(std::uint64_t n,std::size_t width) {
        for(std::size_t j=0;j<width;++j) {
            auto shift=(big?width-1-j:j)*8;
            u8(static_cast<std::uint8_t>(n>>shift));
        }
    }
    void u16(std::uint16_t n){number(n,2);}
    void u32(std::uint32_t n){number(n,4);}
    void u64(std::uint64_t n){number(n,8);}
    void text(std::string_view s){u16(static_cast<std::uint16_t>(s.size()));v.insert(v.end(),s.begin(),s.end());}
    void id(std::uint16_t n){u8(1);u16(n);}
    void literal(std::uint16_t n){u8(2);u16(n);}
    void i(std::int32_t n){u8(3);u32(std::bit_cast<std::uint32_t>(n));}
    void f(float n){u8(4);u32(std::bit_cast<std::uint32_t>(n));}
    void boolean(bool n){u8(5);u8(n?1:0);}
    void none(){u8(0);}
    void append(const Bytes& b){v.insert(v.end(),b.v.begin(),b.v.end());}
};

std::vector<std::uint8_t> full_layout_fixture(std::uint8_t opcode=25,
                                              std::int32_t argc=2,
                                              bool invalid_ref=false,
                                              bool bad_size=false) {
    // All byte layout sections except debug info. User flags, automatic property,
    // manual get/set, a state, and a call with typed variadic operands.
    const std::array<std::string_view,13> s{
        "", "FormatProbe", "Int", "Bool", "FlagName", "Counter", "Auto",
        "Manual", "Test", "String", "literal", "TypeName", "Fn"};
    Bytes f;
    f.u32(0xFA57C0DE);f.u8(3);f.u8(1);f.u16(1);f.u64(42);
    f.text("FormatProbe.psc");f.text("not retained");f.text("not retained");
    f.u16(s.size());for(auto str:s)f.text(str);
    f.u8(0); // debug absent
    f.u16(1);f.u16(4);f.u8(7);
    f.u16(1);f.u16(1);
    Bytes o;
    o.u16(0);o.u16(0);o.u32(0);o.u16(0);
    o.u16(1);o.u16(5);o.u16(2);o.u32(128);o.i(-7); // variable
    o.u16(2); // properties
    o.u16(6);o.u16(2);o.u16(0);o.u32(0);o.u8(7);o.u16(5); // auto var
    o.u16(7);o.u16(2);o.u16(0);o.u32(0);o.u8(3); // manual getter/setter
    // getter: int, no locals/params, returns 11
    o.u16(2);o.u16(0);o.u32(0);o.u8(0);o.u16(0);o.u16(0);o.u16(1);
    o.u8(26);o.i(11);
    // setter: None (empty type index is valid wire ref but not executed); one param
    o.u16(0);o.u16(0);o.u32(0);o.u8(0);o.u16(1);o.u16(5);o.u16(2);o.u16(0);o.u16(1);
    o.u8(26);o.none();
    o.u16(1);o.u16(0);o.u16(1);o.u16(8);
    // Function with CALLSTATIC, then RETURN; body parser should preserve call operands and types.
    o.u16(2);o.u16(0);o.u32(0);o.u8(1);o.u16(0);o.u16(1);o.u16(5);o.u16(2);o.u16(2);
    o.u8(opcode);o.id(invalid_ref?65535:11);o.id(12);o.id(5);o.i(argc);
    o.literal(10);o.f(0.5f);
    o.u8(26);o.i(123);
    f.u32(static_cast<std::uint32_t>(o.v.size()+4-(bad_size?1:0)));f.append(o);
    return f.v;
}

void parser_tests() {
    auto b=make_technical_pex_fixture();
    auto script=parse_pex(b);
    check(script.header.major==3&&script.header.minor==2&&script.header.game==1,"PEX 3.2 header");
    check(script.header.source_name=="Technical.psc","source name");
    check(script.strings.size()==9&&script.objects.size()==1,"PEX counts");
    check(script.debug_time.has_value()&&script.debug_functions.size()==1&&
          script.debug_functions[0].lines.size()==8,"debug line table");
    auto f=find_function(script,"technical","","SUMLOOP");
    check(f&&f->parameters.size()==1&&f->locals.size()==3&&f->instructions.size()==8,"case insensitive function lookup");
    check(std::get<std::int32_t>(f->instructions[6].operands[0])==-4,"signed relative jump");
    check(find_function(script,"not present","","SumLoop")==nullptr,"missing function");
    const std::array<Value,1> a{Value(std::int32_t(10))};
    const auto answer=execute(script,*f,a);
    check(answer.ok()&&std::get<std::int32_t>(answer.value)==45,"parsed integer loop executed");
    check(answer.instructions_executed==55,"instruction count actual");

    for(std::size_t len=0;len<b.size();++len)
        parse_rejected([&]{(void)parse_pex(std::span<const std::uint8_t>(b).first(len));},"all truncated prefixes rejected");

    auto bad=b;bad[0]=0;
    parse_rejected([&]{(void)parse_pex(bad);},ParseIssue::Unsupported,"bad magic rejected");
    bad=b;std::reverse(bad.begin(),bad.begin()+4);
    parse_rejected([&]{(void)parse_pex(bad);},ParseIssue::Unsupported,"FO4-endian magic rejected");
    bad=b;bad[4]=4;
    parse_rejected([&]{(void)parse_pex(bad);},ParseIssue::Unsupported,"unsupported version rejected");
    bad=b;bad[5]=7;
    parse_rejected([&]{(void)parse_pex(bad);},ParseIssue::Unsupported,"unsupported minor rejected");
    bad=b;bad[7]=2;
    parse_rejected([&]{(void)parse_pex(bad);},ParseIssue::Unsupported,"foreign game id rejected");
    bad=b;bad.push_back(1);
    parse_rejected([&]{(void)parse_pex(bad);},ParseIssue::Malformed,"extra bytes rejected");
    auto tight=[&](auto field){Limits l;l.*field=0;
        parse_rejected([&]{(void)parse_pex(b,l);},ParseIssue::Limit,"configured parser bound honored");};
    tight(&Limits::max_pex_bytes);tight(&Limits::max_string_bytes);tight(&Limits::max_objects);
    tight(&Limits::max_members);tight(&Limits::max_instructions);tight(&Limits::max_operands);tight(&Limits::max_debug_lines);

    auto p=parse_pex(full_layout_fixture());
    check(p.header.minor==1&&p.header.compile_time==42&&!p.debug_time,"PEX 3.1 optional debug absent");
    check(p.user_flags.size()==1&&p.user_flags[0].bit==7,"user flags");
    const auto& o=p.objects.at(0);
    check(o.variables.size()==1&&std::get<std::int32_t>(o.variables[0].default_value)==-7,"typed variable default");
    check(o.properties[0].auto_variable==StringIndex(5)&&!o.properties[0].getter,"automatic property");
    check(o.properties[1].getter&&o.properties[1].setter,"manual handlers");
    const auto fn=find_function(p,"FormatProbe","","Test");
    check(fn&&fn->instructions[0].variadic.size()==2,"call variadic decoded");
    check(std::get<StringLiteral>(fn->instructions[0].variadic[0]).index==10&&
          std::get<float>(fn->instructions[0].variadic[1])==.5f,"typed call arguments");
    check(execute(p,*fn).status==VmStatus::Unsupported,"unbound native/object call not fabricated");
    parse_rejected([&]{(void)parse_pex(full_layout_fixture(36));},ParseIssue::Unsupported,"FO4 opcode rejected");
    parse_rejected([&]{(void)parse_pex(full_layout_fixture(25,-1));},ParseIssue::Malformed,"negative vararg count rejected");
    parse_rejected([&]{(void)parse_pex(full_layout_fixture(25,257));},ParseIssue::Limit,"oversized vararg count rejected");
    parse_rejected([&]{(void)parse_pex(full_layout_fixture(25,2,true));},ParseIssue::Malformed,"invalid string ref rejected");
    parse_rejected([&]{(void)parse_pex(full_layout_fixture(25,2,false,true));},"object size boundary enforced");
    Limits one_arg;one_arg.max_call_arguments=1;
    parse_rejected([&]{(void)parse_pex(full_layout_fixture(),one_arg);},ParseIssue::Limit,"configured call arg budget");

    // Deterministic parser mutation robustness, not a proof of all malformed input behavior.
    std::mt19937 rng(0x531);
    for(int i=0;i<5000;++i) {
        auto changed=b;
        for(int j=0;j<1+int(rng()%5);++j) changed[rng()%changed.size()]=std::uint8_t(rng());
        try {auto model=parse_pex(changed);(void)model;} catch(const ParseError&) {}
    }
    check(true,"5000 deterministic malformed/mutated PEX cases completed");
}

Instruction ins(Op op,std::initializer_list<Operand> operands) {
    return {op,std::vector<Operand>(operands),{}};
}
void vm_tests() {
    PexFile p; p.strings={"None","Int","Float","Bool","String","Int[]","x","y","b","s","a","copy","hello"," world"};
    constexpr auto id=[](std::uint16_t n){return Identifier{n};};
    Function f;f.return_type=1;f.flags=1;f.locals={{6,1},{7,1},{8,3},{9,4},{10,5},{11,5}};
    f.instructions={
        ins(Op::Assign,{id(6),std::int32_t(9)}),
        ins(Op::IMul,{id(7),id(6),std::int32_t(7)}),
        ins(Op::IDiv,{id(7),id(7),std::int32_t(3)}),
        ins(Op::IMod,{id(7),id(7),std::int32_t(4)}),
        ins(Op::INeg,{id(7),id(7)}),
        ins(Op::ISub,{id(6),id(6),id(7)}),
        ins(Op::CmpGe,{id(8),id(6),std::int32_t(10)}),
        ins(Op::JumpTrue,{id(8),std::int32_t(2)}),
        ins(Op::Return,{std::int32_t(-99)}),
        ins(Op::Return,{id(6)})
    };
    auto r=execute(p,f);
    check(r.ok()&&std::get<std::int32_t>(r.value)==10,"all integer arithmetic");
    auto error_program=[&](std::vector<Instruction> instructions,VmStatus status,const char* label) {
        f.instructions=std::move(instructions); check(execute(p,f).status==status,label);
    };
    error_program({ins(Op::IAdd,{id(6),std::numeric_limits<std::int32_t>::max(),std::int32_t(1)})},
                  VmStatus::InvalidProgram,"signed overflow caught");
    error_program({ins(Op::IDiv,{id(6),std::int32_t(1),std::int32_t(0)})},
                  VmStatus::InvalidProgram,"integer zero divide caught");
    error_program({ins(Op::Jump,{std::int32_t(-1)})},VmStatus::InvalidProgram,"negative jump out-of-bounds caught");
    error_program({ins(Op::JumpFalse,{true,std::int32_t(999)})},VmStatus::InvalidProgram,"untaken malformed jump caught");
    error_program({ins(Op::IAdd,{id(6),std::int32_t(1)})},VmStatus::InvalidProgram,"bad arity caught");
    error_program({ins(Op::Assign,{std::int32_t(0),std::int32_t(1)})},VmStatus::InvalidProgram,"destination must be identifier");
    error_program({ins(Op::Assign,{id(6),id(12)})},VmStatus::Unsupported,"unbound identifier");
    error_program({ins(Op::Nop,{})},VmStatus::InvalidProgram,"fallthrough not success");
    f.instructions={ins(Op::Jump,{std::int32_t(0)})};VmLimits l;l.instruction_budget=20;
    auto runaway=execute(p,f,{},l);
    check(runaway.status==VmStatus::BudgetExceeded&&runaway.instructions_executed==20,"infinite loop budget");
    f.flags=2;check(execute(p,f).status==VmStatus::Unsupported,"native entry denied");f.flags=1;

    f.locals={{6,2},{7,2},{8,3}};
    f.return_type=2;
    f.instructions={
        ins(Op::FAdd,{id(6),1.25f,2.25f}), ins(Op::FMul,{id(6),id(6),2.0f}),
        ins(Op::FSub,{id(7),id(6),3.0f}), ins(Op::FDiv,{id(6),id(7),2.0f}),
        ins(Op::FNeg,{id(6),id(6)}), ins(Op::Return,{id(6)})};
    r=execute(p,f);check(r.ok()&&std::get<float>(r.value)==-2.0f,"float arithmetic");
    f.instructions={ins(Op::FDiv,{id(6),1.0f,0.0f})};
    check(execute(p,f).status==VmStatus::InvalidProgram,"float zero divide caught");
    f.instructions={ins(Op::Return,{std::numeric_limits<float>::quiet_NaN()})};
    check(execute(p,f).status==VmStatus::InvalidProgram,"nonfinite float caught");

    f.locals={{6,1},{8,3},{9,4}};
    f.return_type=4;
    f.instructions={
        ins(Op::Cast,{id(6),3.9f}),ins(Op::Cast,{id(8),id(6)}),
        ins(Op::Not,{id(8),id(8)}),ins(Op::CmpEq,{id(8),id(6),std::int32_t(3)}),
        ins(Op::JumpFalse,{id(8),std::int32_t(3)}),
        ins(Op::StrCat,{id(9),StringLiteral{12},StringLiteral{13}}),
        ins(Op::Return,{id(9)}),
        ins(Op::Return,{StringLiteral{12}})};
    r=execute(p,f);check(r.ok()&&std::get<std::string>(r.value)=="hello world","primitive cast + concat");
    l=VmLimits{};l.max_string_length=7;
    check(execute(p,f,{},l).status==VmStatus::BudgetExceeded,"string concat limit");

    f.locals={{6,1},{7,1},{10,5},{11,5}};f.return_type=1;
    f.instructions={
        ins(Op::ArrayCreate,{id(10),std::int32_t(3)}),
        ins(Op::Assign,{id(11),id(10)}),
        ins(Op::ArraySet,{id(11),std::int32_t(1),std::int32_t(39)}),
        ins(Op::ArrayGet,{id(6),id(10),std::int32_t(1)}),
        ins(Op::ArrayLength,{id(7),id(10)}),
        ins(Op::IAdd,{id(6),id(6),id(7)}),
        ins(Op::Return,{id(6)})};
    r=execute(p,f);check(r.ok()&&std::get<std::int32_t>(r.value)==42,"bounded aliased scalar array");
    l=VmLimits{};l.max_array_length=2;
    check(execute(p,f,{},l).status==VmStatus::BudgetExceeded,"array allocation limit");
    auto wrong=f;wrong.instructions[2].operands[1]=std::int32_t(3);
    check(execute(p,wrong).status==VmStatus::InvalidProgram,"array out-of-bounds");
    wrong=f;wrong.instructions[2].operands[2]=true;
    check(execute(p,wrong).status==VmStatus::InvalidProgram,"array element type");
    f.parameters={{10,5}};f.locals={{6,1}};
    auto external=std::make_shared<Array>();external->elements={std::int32_t(5)};
    std::array<Value,1> args{Value(external)};
    check(execute(p,f,args).status==VmStatus::Unsupported,"external mutable array parameter denied");
}

std::vector<std::uint8_t> ess_fixture(std::uint32_t version,std::uint16_t comp,
                                      std::uint32_t w=2,std::uint32_t h=1,
                                      bool screenshot=true) {
    Bytes header;header.big=false;
    header.u32(version);header.u32(17);header.text("Technical");
    header.u32(22);header.text("");header.text("");header.text("");
    header.u16(0);header.u32(std::bit_cast<std::uint32_t>(0.0f));header.u32(std::bit_cast<std::uint32_t>(1.0f));header.u64(0);
    header.u32(w);header.u32(h);if(version==12)header.u16(comp);
    Bytes complete;complete.big=false;
    const std::string_view magic="TESV_SAVEGAME";
    complete.v.insert(complete.v.end(),magic.begin(),magic.end());
    complete.u32(static_cast<std::uint32_t>(header.v.size()));complete.append(header);
    if(screenshot) {
        auto n=std::uint64_t(w)*h*(version==9?3:4);
        if(n>4096)throw std::runtime_error("test fixture too large");
        complete.v.resize(complete.v.size()+n,0);
    }
    complete.u8(0); // minimal marker for arbitrary uninterpreted body
    return complete.v;
}
void ess_tests() {
    auto le=ess_fixture(9,0);
    auto h=inspect_ess(le);
    check(h.version==9&&h.save_number==17&&h.level==22&&h.edition==EssEdition::Legendary,"LE header");
    check(h.screenshot_bytes==6&&h.body_offset+1==le.size(),"LE RGB screenshot extent");
    auto se=ess_fixture(12,2);
    h=inspect_ess(se);
    check(h.version==12&&h.edition==EssEdition::SpecialFamily&&h.compression==EssCompression::Lz4,"SE family header");
    check(h.screenshot_bytes==8&&h.screenshot_offset+8==h.body_offset&&h.body_offset+1==se.size(),"SE screenshot extent");
    auto truncated=se;truncated.resize(truncated.size()-2);
    parse_rejected([&]{(void)inspect_ess(truncated);},ParseIssue::Truncated,"ESS screenshot truncated");
    auto bad=se;bad[13]=0;
    parse_rejected([&]{(void)inspect_ess(bad);},"header length invalid");
    parse_rejected([&]{(void)inspect_ess(ess_fixture(11,0));},ParseIssue::Unsupported,"unrecognized save version");
    parse_rejected([&]{(void)inspect_ess(ess_fixture(12,3));},ParseIssue::Unsupported,"unrecognized save compression");
    parse_rejected([&]{(void)inspect_ess(ess_fixture(12,0,UINT32_MAX,UINT32_MAX,false));},
                   ParseIssue::Limit,"screenshot multiplication protected");
    Limits l;l.max_ess_screenshot_bytes=4;
    parse_rejected([&]{(void)inspect_ess(se,l);},ParseIssue::Limit,"configured screenshot budget");
    l=Limits{};l.max_ess_header_bytes=1;
    parse_rejected([&]{(void)inspect_ess(se,l);},ParseIssue::Limit,"configured header budget");
}

void math_tests() {
    const auto half=std::sqrt(.5f);
    Transform a{{0,0,0},{},1},b{{4,0,0},{0,half,0,half},2};
    const auto middle=interpolate_transform(a,b,.5f);
    check(approx(middle.translation.x,2)&&approx(middle.scale,1.5f),"transform interpolation");
    check(approx(middle.rotation.y,std::sin(3.14159265358979323846f/8)),"quaternion shortest arc");
    const std::array<Keyframe,2> keys{{{0,a},{2,b}}};
    check(approx(sample_transform(keys,1).translation.x,2),"key sample");
    check(approx(sample_transform(keys,-1).translation.x,0),"key clamp before");
    check(approx(sample_transform(keys,3).translation.x,4),"key clamp after");
    Transform root{{1,0,0},{0,half,0,half},2};
    Transform local{{1,0,0},{},1};
    const auto composed=compose_transform(root,local);
    check(approx(composed.translation.x,1)&&approx(composed.translation.z,-2),"parent composition, Y-up");
    const std::array<std::int32_t,2> parents{1,-1};
    const std::array<Transform,2> poses{local,root};
    check(approx(evaluate_skeleton(parents,poses).at(0).translation.z,-2),"order-independent skeleton");
    const std::array<std::int32_t,2> cycle{1,0};
    invalid_argument([&]{(void)evaluate_skeleton(cycle,poses);},"cycle rejected");
    const std::array<std::int32_t,2> bad{2,-1};
    invalid_argument([&]{(void)evaluate_skeleton(bad,poses);},"invalid parent rejected");
    const std::array<Keyframe,2> unordered{{{1,a},{1,b}}};
    invalid_argument([&]{(void)sample_transform(unordered,1);},"non-ordered keys rejected");
    Aabb box{{3,-1,-1},{4,1,1}};
    check(overlaps(box,{{4,0,0},{6,2,2}}),"touching AABB overlap");
    check(!overlaps(box,{{6,0,0},{7,2,2}}),"nonoverlap");
    auto hit=raycast_aabb({0,0,0},{2,0,0},box,5);
    check(hit&&hit->distance==3&&hit->normal.x==-1,"ray metres and entry normal");
    hit=raycast_aabb({5,0,0},{-3,0,0},box,5);
    check(hit&&hit->distance==1&&hit->normal.x==1,"negative direction slab");
    hit=raycast_aabb({3.5f,0,0},{0,1,0},box,3);
    check(hit&&hit->distance==0,"ray starts inside");
    check(!raycast_aabb({0,2,0},{1,0,0},box,5),"parallel outside slab");
    check(!raycast_aabb({0,0,0},{1,0,0},box,2),"distance clamp");
    check(!raycast_aabb({0,0,0},{0,0,0},box,5),"zero direction rejected");
}
void terrain_motion_tests() {
    const TerrainHeight flat=[](Vec3){return std::optional<float>(2.0f);};
    const auto base=step_terrain_motion({0,99,0},{0,0,0},0,flat);
    check(base.grounded&&!base.moved&&!base.blocked&&base.feet.y==2,"ground snap from spawn");
    auto r=step_terrain_motion({0,2,0},{3,99,4},.2f,flat);
    check(r.grounded&&r.moved&&!r.blocked&&r.feet.y==2&&approx(r.feet.x,.6f)&&approx(r.feet.z,.8f),
          "metric horizontal motion ignores vertical input");
    auto a=step_terrain_motion({0,2,0},{3,0,4},.1f,flat);
    auto b=step_terrain_motion(a.feet,{3,0,4},.1f,flat);
    check(approx(r.feet.x,b.feet.x)&&approx(r.feet.z,b.feet.z),"flat frame partition consistency");
    auto repeat=step_terrain_motion({0,2,0},{3,99,4},.2f,flat);
    check(r.feet.x==repeat.feet.x&&r.feet.y==repeat.feet.y&&r.feet.z==repeat.feet.z&&r.substeps==repeat.substeps,
          "deterministic kinematics");
    r=step_terrain_motion({0,2,0},{1000,0,0},10,flat);
    check(r.clamped&&r.grounded&&approx(r.feet.x,3)&&r.substeps<=32,"dt and speed limits");
    TerrainMotionLimits lim;lim.max_substeps=2;lim.max_substep=.1f;
    int queries=0;
    r=step_terrain_motion({0,2,0},{12,0,0},.25f,[&](Vec3){++queries;return std::optional<float>(2.0f);},lim);
    check(r.clamped&&r.substeps==2&&approx(r.feet.x,.2f)&&queries==27,"bounded sampling and substep distance");
    const TerrainHeight ramp=[](Vec3 p){return std::optional<float>(.5f*p.x);};
    r=step_terrain_motion({0,0,0},{2,0,0},.25f,ramp);
    check(r.grounded&&r.moved&&!r.blocked&&approx(r.feet.x,.5f)&&approx(r.feet.y,.4f),"uphill footprint support");
    auto down=step_terrain_motion(r.feet,{-2,0,0},.25f,ramp);
    check(down.grounded&&!down.blocked&&approx(down.feet.x,0)&&approx(down.feet.y,.15f),"downhill ground following");
    const TerrainHeight diagonal=[](Vec3 p){return std::optional<float>(.75f*p.x+.75f*p.z);};
    lim=TerrainMotionLimits{};lim.max_slope_degrees=45;
    r=step_terrain_motion({0,0,0},{1,0,0},.25f,diagonal,lim);
    check(r.grounded&&r.blocked&&!r.moved&&r.status==TerrainMotionStatus::SlopeLimit,"diagonal gradient checked, not just axial slopes");
    const TerrainHeight steep=[](Vec3 p){return std::optional<float>(std::max(0.0f,3.0f*(p.x-.8f)));};
    lim=TerrainMotionLimits{};lim.max_step_up=2;
    r=step_terrain_motion({0,0,0},{8,0,0},.25f,steep,lim);
    check(r.grounded&&r.blocked&&r.moved&&r.status==TerrainMotionStatus::SlopeLimit&&r.feet.x<1,
          "steep region stops at last supported footprint");
    const TerrainHeight ledge=[](Vec3 p){return std::optional<float>(p.x>=.6f?.2f:0.0f);};
    r=step_terrain_motion({0,0,0},{4,0,0},.25f,ledge);
    check(r.grounded&&!r.blocked&&approx(r.feet.x,1)&&approx(r.feet.y,.2f),"small ledge is permitted");
    const TerrainHeight tall_ledge=[](Vec3 p){return std::optional<float>(p.x>=.6f?.35f:0.0f);};
    r=step_terrain_motion({0,0,0},{4,0,0},.25f,tall_ledge);
    check(r.grounded&&r.blocked&&r.status==TerrainMotionStatus::StepLimit&&r.feet.x<.6f&&r.feet.y==0,
          "step-up cap rejects sudden tall ledge");
    lim=TerrainMotionLimits{};lim.max_slope_degrees=89;
    const TerrainHeight drop=[](Vec3 p){return std::optional<float>(p.x>=.6f?.5f:0.0f);};
    r=step_terrain_motion({1.5f,.5f,0},{-6,0,0},.25f,drop,lim);
    check(r.grounded&&r.blocked&&r.status==TerrainMotionStatus::StepLimit&&r.feet.y==.5f,
          "step-down cap prevents snapping over drop");
    const TerrainHeight gap=[](Vec3 p)->std::optional<float>{if(p.x>.8f&&p.x<.95f)return std::nullopt;return 0.0f;};
    r=step_terrain_motion({0,0,0},{10,0,0},.25f,gap);
    check(r.grounded&&r.blocked&&r.status==TerrainMotionStatus::MissingTerrain&&r.feet.x<.8f,
          "substep checks missing terrain before distant endpoint");
    const TerrainHeight absent=[](Vec3)->std::optional<float>{return std::nullopt;};
    r=step_terrain_motion({1,1,1},{5,0,0},.1f,absent);
    check(!r.grounded&&r.blocked&&!r.moved&&r.status==TerrainMotionStatus::MissingTerrain&&r.feet.x==1,
          "missing initial ground does not invent a plane");
    const TerrainHeight nan=[](Vec3){return std::optional<float>(std::numeric_limits<float>::quiet_NaN());};
    r=step_terrain_motion({1,1,1},{5,0,0},.1f,nan);
    check(!r.grounded&&r.status==TerrainMotionStatus::MissingTerrain,"nonfinite sampled height rejected");
    lim=TerrainMotionLimits{};lim.bounds={{-1,0,-1},{.7f,5,5}};
    r=step_terrain_motion({.39f,2,0},{2,0,2},.25f,flat,lim);
    check(r.grounded&&r.blocked&&r.moved&&r.status==TerrainMotionStatus::Bounds&&approx(r.feet.x,.39f)&&r.feet.z>.4f,
          "deterministic tangent slide at finite boundary");
    lim.slide_along_boundaries=false;
    r=step_terrain_motion({.39f,2,0},{2,0,2},.25f,flat,lim);
    check(r.grounded&&r.blocked&&!r.moved&&r.feet.z==0,"optional strict blocked movement");
    lim.bounds.max.y=3;
    r=step_terrain_motion({0,0,0},{0,0,0},0,flat,lim);
    check(!r.grounded&&r.status==TerrainMotionStatus::Bounds,"body height constrained by finite bounds");
    r=step_terrain_motion({0,0,0},{0,0,0},-1,flat);
    check(!r.grounded&&r.status==TerrainMotionStatus::InvalidInput,"negative dt rejected");
    r=step_terrain_motion({0,0,0},{std::numeric_limits<float>::infinity(),0,0},.1f,flat);
    check(!r.grounded&&r.status==TerrainMotionStatus::InvalidInput,"nonfinite motion rejected");
    r=step_terrain_motion({0,0,0},{0,0,0},.1f,{});
    check(!r.grounded&&r.status==TerrainMotionStatus::InvalidInput,"missing callback rejected");
    lim=TerrainMotionLimits{};lim.max_substeps=129;
    r=step_terrain_motion({0,0,0},{0,0,0},0,flat,lim);
    check(!r.grounded&&r.status==TerrainMotionStatus::InvalidInput,"hard substep budget validation");
    lim=TerrainMotionLimits{};lim.radius=1000;
    r=step_terrain_motion({0,0,0},{0,0,0},0,flat,lim);
    check(!r.grounded&&r.status==TerrainMotionStatus::InvalidInput,"invalid capsule dimensions rejected");
    lim=TerrainMotionLimits{};lim.max_slope_degrees=90;
    r=step_terrain_motion({0,0,0},{0,0,0},0,flat,lim);
    check(!r.grounded&&r.status==TerrainMotionStatus::InvalidInput,"invalid slope cap rejected");
}
void third_person_tests() {
    const TerrainHeight flat=[](Vec3){return std::optional<float>(2.0f);};
    const TerrainHeight absent=[](Vec3)->std::optional<float>{return std::nullopt;};
    ThirdPersonLimits limits;
    ThirdPersonState s;
    check(!initialize_third_person(s,{0,0,0},0,absent)&&!s.initialized,"third-person no invented ground");
    check(initialize_third_person(s,{0,99,0},0,flat)&&s.initialized&&s.grounded&&s.feet.y==2,
          "third-person initialized from ground sampler");
    check(!s.camera_obstructed&&approx(s.camera_distance,limits.orbit_distance)&&s.camera.position.z>3.9f&&
          s.camera.position.y>s.feet.y+limits.pivot_height&&approx(s.camera.yaw,0),"orbit camera behind ground avatar");
    const auto rest=s;
    ThirdPersonInput forward;forward.move_y=1;
    bool ok=true;
    for(int i=0;i<60;++i)ok=update_third_person(s,forward,1.0f/60,flat)&&ok;
    check(ok&&s.grounded&&!s.blocked&&s.feet.z<-1.8f&&s.feet.z> -2.3f&&approx(s.feet.x,0)&&
          approx(s.speed,limits.walk_speed),"camera-relative walk with acceleration");
    check(s.camera_focus.z>s.feet.z&&s.camera_focus.z<s.feet.z+.3f&&s.gait_weight>.99f&&s.gait_phase>0,
          "smooth camera follow and distance-driven gait");
    auto walk=s;
    s=rest;forward.run=true;ok=true;
    for(int i=0;i<60;++i)ok=update_third_person(s,forward,1.0f/60,flat)&&ok;
    check(ok&&s.feet.z<-4.0f&&s.feet.z> -5.5f&&s.feet.z<walk.feet.z*2&&approx(s.speed,limits.run_speed)&&s.run_weight>.95f,
          "run speed and gait blend genuinely differ from walk");
    auto running=s;
    ThirdPersonState diagonal=rest;
    ThirdPersonInput diagonal_input;diagonal_input.move_x=1;diagonal_input.move_y=1;ok=true;
    for(int i=0;i<60;++i)ok=update_third_person(diagonal,diagonal_input,1.0f/60,flat)&&ok;
    check(ok&&diagonal.feet.x>1&&diagonal.feet.z< -1&&approx(diagonal.feet.x,-diagonal.feet.z)&&
          approx(std::hypot(diagonal.feet.x,diagonal.feet.z),-walk.feet.z),"diagonal normalized, no faster walk");
    constexpr float half_pi=1.5707963267948966192f;
    check(initialize_third_person(s,{0,0,0},half_pi,flat),"quarter-turn initialization");
    forward.run=false;ok=true;
    for(int i=0;i<60;++i)ok=update_third_person(s,forward,1.0f/60,flat)&&ok;
    check(ok&&s.feet.x>1.8f&&approx(s.feet.z,0)&&std::abs(s.facing_yaw-half_pi)<.01f,
          "camera yaw controls world direction");
    ThirdPersonState turn;
    check(initialize_third_person(turn,{0,0,0},3.12f,flat),"yaw seam setup");
    ThirdPersonInput look;look.look_yaw=.2f;look.look_pitch=100.0f;
    check(update_third_person(turn,look,.03f,flat)&&turn.target_yaw<0&&
          std::abs(std::remainder(turn.orbit_yaw-3.12f,6.28318530718f))<.2f&&
          turn.target_pitch==limits.max_pitch&&turn.orbit_pitch<=limits.max_pitch,
          "short-arc orbit smoothing and pitch clamp");
    auto before=turn;
    check(!update_third_person(turn,look,-.1f,flat)&&turn.orbit_yaw==before.orbit_yaw&&turn.feet.x==before.feet.x,
          "negative frame time rejected without mutation");
    look.look_yaw=std::numeric_limits<float>::quiet_NaN();
    check(!update_third_person(turn,look,.1f,flat),"nonfinite input rejected");
    s=rest;forward.run=true;
    check(update_third_person(s,forward,10,flat)&&-s.feet.z<=limits.run_speed*.25f+1e-4f,
          "third-person large dt bounded");
    s=running;ok=true;
    for(int i=0;i<120;++i)ok=update_third_person(s,{},1.0f/60,flat)&&ok;
    const auto stopped=s;
    check(ok&&s.speed==0&&s.gait_weight<.001f&&s.run_weight<.001f,"decelerates and blends gait toward idle");
    check(update_third_person(s,{},.1f,flat)&&s.gait_phase==stopped.gait_phase&&
          s.feet.x==stopped.feet.x&&s.feet.z==stopped.feet.z,"idle no fake running phase");
    const TerrainHeight short_ground=[](Vec3 p)->std::optional<float>{return p.z<-.8f?std::nullopt:std::optional<float>(0);};
    check(initialize_third_person(s,{0,0,0},0,short_ground),"terrain edge test setup");
    ok=true;forward.run=true;
    for(int i=0;i<60;++i)ok=update_third_person(s,forward,1.0f/60,short_ground)&&ok;
    check(ok&&s.grounded&&s.blocked&&s.feet.z>=-.51f&&s.feet.z<-.1f&&s.speed==0,"movement blocked by missing footprint; remains grounded");
    before=s;
    check(update_third_person(s,forward,.1f,short_ground)&&s.gait_phase==before.gait_phase,
          "blocked movement doesn't fake distance/gait");
    check(!update_third_person(s,forward,.1f,absent)&&!s.grounded&&s.blocked&&s.feet.z==before.feet.z,
          "loss of loaded ground freezes motion");
    bool hill=true;
    const TerrainHeight camera_hill=[&](Vec3 p){return std::optional<float>(hill&&p.z>=1?3.0f:0.0f);};
    check(initialize_third_person(s,{0,0,0},0,camera_hill)&&s.camera_obstructed&&s.camera_distance<1.3f&&
          s.camera.position.z<1,"heightfield boom shortened before hill");
    const auto shortened=s.camera_distance;hill=false;
    check(update_third_person(s,{},.05f,camera_hill)&&!s.camera_obstructed&&s.camera_distance>shortened&&
          s.camera_distance<limits.orbit_distance,"boom recovers smoothly");
    hill=true;
    check(update_third_person(s,{},.05f,camera_hill)&&s.camera_obstructed&&s.camera_distance<=shortened+.0001f,
          "camera obstruction takes effect immediately");
    auto pose=third_person_proxy_pose(rest);
    check(pose.size()==proxy_part_count&&approx(pose[0].translation.y,2.9f)&&approx(pose[1].translation.y,3.52f)&&
          approx(pose[2].translation.x,-.26f)&&approx(pose[4].translation.x,.26f),"ten local pivot rest poses");
    check(approx(pose[6].translation.y,2.90f)&&approx(pose[7].translation.y,2.47f)&&
          approx(pose[7].translation.x,-.12f)&&approx(pose[9].translation.x,.12f),"rest leg joint lengths");
    running.gait_phase=half_pi;running.gait_weight=running.run_weight=1;running.facing_yaw=0;
    pose=third_person_proxy_pose(running);
    check(pose[6].rotation.x*pose[8].rotation.x<0&&pose[2].rotation.x*pose[4].rotation.x<0&&
          pose[2].rotation.x*pose[6].rotation.x<0,"opposite limb swing during run");
    for(const auto& bone:pose) {
        const auto q=bone.rotation;
        check(approx(q.x*q.x+q.y*q.y+q.z*q.z+q.w*q.w,1)&&std::isfinite(bone.translation.y),"finite unit limb rotations");
    }
    std::array<sky::SceneFrame,proxy_part_count> meshes;
    for(auto& part:meshes) {
        part.vertices={{{0,0,0},{.4f,.5f,.6f},{0,0,-1}},{{0,0,-.1f},{.4f,.5f,.6f},{0,0,-1}},
                       {{.1f,0,0},{.4f,.5f,.6f},{0,0,-1}}};
        part.indices={0,1,2};
    }
    check(initialize_third_person(s,{1,0,3},half_pi,flat),"mesh pose setup");
    std::vector<sky::Vertex> v;std::vector<std::uint32_t> ix;
    check(build_third_person_proxy_mesh(s,meshes,v,ix)&&v.size()==30&&ix.size()==30&&ix[27]==27&&ix.back()==29,
          "all ten part vertices and indices assembled with rebasing");
    check(approx(v[0].position.x,1)&&approx(v[0].position.y,2.9f)&&approx(v[1].position.x,1.1f)&&
          approx(v[1].position.z,3)&&approx(v[0].normal.x,1)&&approx(v[0].normal.z,0),
          "position and normal rotated in camera-compatible heading");
    const auto vertex_capacity=v.capacity(),index_capacity=ix.capacity();
    check(build_third_person_proxy_mesh(running,meshes,v,ix)&&v.capacity()==vertex_capacity&&ix.capacity()==index_capacity,
          "dynamic arrays reused without static scene edits");
    meshes[2].indices[1]=100;
    check(!build_third_person_proxy_mesh(s,meshes,v,ix)&&v.empty()&&ix.empty(),"bad imported index rejected");
    meshes[2].indices[1]=1;meshes[3].textures.resize(1);
    check(!build_third_person_proxy_mesh(s,meshes,v,ix),"textured proxy unsupported explicitly");
    meshes[3].textures.clear();
    check(!build_third_person_proxy_mesh(s,std::span<const sky::SceneFrame>(meshes).first(9),v,ix),"wrong joint count rejected");
    meshes[4].vertices[0].position.y=std::numeric_limits<float>::infinity();
    check(!build_third_person_proxy_mesh(s,meshes,v,ix),"nonfinite imported mesh rejected");
}
}

int main() {
    try {
        parser_tests();vm_tests();ess_tests();math_tests();terrain_motion_tests();third_person_tests();
        std::string detail;check(technical_self_test(&detail),"technical probe");
        std::cout<<"runtime: "<<checks<<" checks passed; "<<detail<<'\n';
        return 0;
    } catch(const ParseError& e) {
        std::cerr<<"runtime test failure after "<<checks<<" checks (offset "<<e.offset<<"): "<<e.what()<<'\n'; return 1;
    } catch(const std::exception& e) {
        std::cerr<<"runtime test failure after "<<checks<<" checks: "<<e.what()<<'\n';return 1;
    }
}
