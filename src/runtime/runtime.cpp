#include "sky/runtime.hpp"

#include <algorithm>
#include <array>
#include <bit>
#include <charconv>
#include <cmath>
#include <cstring>
#include <limits>
#include <type_traits>
#include <unordered_map>
#include <utility>

namespace sky::runtime {

ParseError::ParseError(ParseIssue issue_, std::size_t offset_, std::string message)
    : std::runtime_error(std::move(message)), issue(issue_), offset(offset_) {}

namespace {
class Reader {
public:
    Reader(std::span<const std::uint8_t> bytes, bool big, std::size_t base=0)
        : bytes_(bytes), big_(big), base_(base) {}
    std::size_t pos() const noexcept { return base_ + cursor_; }
    std::size_t remaining() const noexcept { return bytes_.size() - cursor_; }
    [[noreturn]] void fail(ParseIssue issue, const char* message) const {
        throw ParseError(issue, pos(), message);
    }
    std::span<const std::uint8_t> take(std::size_t n) {
        if (n > remaining()) fail(ParseIssue::Truncated, "truncated binary field");
        auto bytes=bytes_.subspan(cursor_,n);
        cursor_ += n;
        return bytes;
    }
    std::uint8_t u8() { return take(1)[0]; }
    template<class T> T integer() {
        static_assert(std::is_unsigned_v<T>);
        auto data=take(sizeof(T)); T value=0;
        if (big_) {
            for (std::uint8_t b : data) value=static_cast<T>((value << 8) | b);
        } else {
            for (std::size_t i=data.size(); i-- > 0;)
                value=static_cast<T>((value << 8) | data[i]);
        }
        return value;
    }
    std::uint16_t u16() { return integer<std::uint16_t>(); }
    std::uint32_t u32() { return integer<std::uint32_t>(); }
    std::uint64_t u64() { return integer<std::uint64_t>(); }
    std::int32_t i32() { return std::bit_cast<std::int32_t>(u32()); }
    float f32() { return std::bit_cast<float>(u32()); }
    Reader sub(std::size_t n) {
        auto base=pos(); return Reader(take(n),big_,base);
    }
    void require_end() {
        if (remaining()) fail(ParseIssue::Malformed,"unexpected bytes at end of record");
    }
private:
    std::span<const std::uint8_t> bytes_;
    bool big_;
    std::size_t base_, cursor_=0;
};

void consume_budget(Reader& r, std::size_t& total, std::size_t count,
                    std::size_t ceiling, const char* error) {
    if (total > ceiling || count > ceiling-total) r.fail(ParseIssue::Limit,error);
    total += count;
}

struct OpcodeInfo { const char* name; std::uint8_t count; bool variadic; };
// Skyrim PEX 3.1/3.2 opcodes, as wire-format facts. No decompiler code is included.
constexpr std::array<OpcodeInfo,36> ops{{
    {"nop",0,false},
    {"iadd",3,false},{"fadd",3,false},{"isub",3,false},{"fsub",3,false},
    {"imul",3,false},{"fmul",3,false},{"idiv",3,false},{"fdiv",3,false},
    {"imod",3,false},{"not",2,false},{"ineg",2,false},{"fneg",2,false},
    {"assign",2,false},{"cast",2,false},
    {"cmp_eq",3,false},{"cmp_lt",3,false},{"cmp_lte",3,false},
    {"cmp_gt",3,false},{"cmp_gte",3,false},
    {"jmp",1,false},{"jmpt",2,false},{"jmpf",2,false},
    {"callmethod",3,true},{"callparent",2,true},{"callstatic",3,true},
    {"return",1,false},{"strcat",3,false},
    {"propget",3,false},{"propset",3,false},
    {"array_create",2,false},{"array_length",2,false},
    {"array_getelement",3,false},{"array_setelement",3,false},
    {"array_findelement",4,false},{"array_rfindelement",4,false}
}};

class PexReader {
public:
    explicit PexReader(const Limits& limits) : limits_(limits) {}
    PexFile parse(std::span<const std::uint8_t> bytes) {
        Reader r(bytes,true);
        if (bytes.size()>limits_.max_pex_bytes) r.fail(ParseIssue::Limit,"PEX exceeds configured file size");
        if (r.u32()!=0xFA57C0DEu) r.fail(ParseIssue::Unsupported,"not big-endian Skyrim PEX magic");
        f_.header.major=r.u8(); f_.header.minor=r.u8(); f_.header.game=r.u16();
        if (f_.header.major!=3 || (f_.header.minor!=1 && f_.header.minor!=2) ||
            f_.header.game!=1)
            r.fail(ParseIssue::Unsupported,"only Skyrim PEX 3.1/3.2, game id 1");
        f_.header.compile_time=r.u64();
        f_.header.source_name=raw_string(r);
        raw_string(r); // compiler username, intentionally not retained
        raw_string(r); // compiler machine, intentionally not retained
        auto strings=member_count(r,2);
        f_.strings.reserve(strings);
        for (std::size_t i=0;i<strings;++i) f_.strings.push_back(raw_string(r));
        const auto debug=r.u8();
        if (debug>1) r.fail(ParseIssue::Malformed,"invalid debug presence flag");
        if (debug) {
            f_.debug_time=r.u64();
            auto count=member_count(r,9);
            f_.debug_functions.reserve(count);
            for (std::size_t i=0;i<count;++i) {
                DebugFunction d; d.object=ref(r); d.state=ref(r); d.name=ref(r);
                d.kind=r.u8();
                if (d.kind>2) r.fail(ParseIssue::Malformed,"unknown debug function kind");
                auto lines=r.u16();
                consume_budget(r,debug_lines_,lines,limits_.max_debug_lines,"debug line limit");
                if (lines>r.remaining()/2) r.fail(ParseIssue::Truncated,"truncated debug line table");
                d.lines.reserve(lines);
                for (std::size_t j=0;j<lines;++j) d.lines.push_back(r.u16());
                f_.debug_functions.push_back(std::move(d));
            }
        }
        const auto flags=member_count(r,3);
        f_.user_flags.reserve(flags);
        for (std::size_t i=0;i<flags;++i) {
            UserFlag u{ref(r),r.u8()};
            if (u.bit>=32) r.fail(ParseIssue::Malformed,"user flag index exceeds 31");
            f_.user_flags.push_back(u);
        }
        const auto objects=member_count(r,6);
        if (objects>limits_.max_objects) r.fail(ParseIssue::Limit,"object count limit");
        f_.objects.reserve(objects);
        for (std::size_t i=0;i<objects;++i) {
            const auto name=ref(r);
            const auto size=r.u32();
            // The object length includes the four-byte size field, not the name index.
            if (size<4) r.fail(ParseIssue::Malformed,"invalid PEX object size");
            auto body=r.sub(size-4);
            f_.objects.push_back(object(body,name));
            body.require_end();
        }
        r.require_end();
        return std::move(f_);
    }
private:
    std::size_t member_count(Reader& r, std::size_t minimum_bytes) {
        const auto count=r.u16();
        consume_budget(r,members_,count,limits_.max_members,"member count limit");
        if (minimum_bytes && count>r.remaining()/minimum_bytes)
            r.fail(ParseIssue::Truncated,"truncated PEX table");
        return count;
    }
    std::string raw_string(Reader& r) {
        auto n=r.u16();
        consume_budget(r,string_bytes_,n,limits_.max_string_bytes,"string bytes limit");
        const auto b=r.take(n);
        if (b.empty()) return {};
        return std::string(reinterpret_cast<const char*>(b.data()),b.size());
    }
    StringIndex ref(Reader& r) {
        const auto id=r.u16();
        if (id>=f_.strings.size()) r.fail(ParseIssue::Malformed,"string index outside table");
        return id;
    }
    Operand operand(Reader& r) {
        consume_budget(r,operands_,1,limits_.max_operands,"operand count limit");
        switch(r.u8()) {
            case 0: return std::monostate{};
            case 1: return Identifier{ref(r)};
            case 2: return StringLiteral{ref(r)};
            case 3: return r.i32();
            case 4: return r.f32();
            case 5: {
                const auto b=r.u8();
                if (b>1) r.fail(ParseIssue::Malformed,"invalid bool encoding");
                return b!=0;
            }
            default: r.fail(ParseIssue::Unsupported,"unknown PEX operand kind");
        }
    }
    std::vector<TypedName> typed_names(Reader& r) {
        const auto n=member_count(r,4);
        std::vector<TypedName> out; out.reserve(n);
        for (std::size_t i=0;i<n;++i) out.push_back({ref(r),ref(r)});
        return out;
    }
    Function function(Reader& r) {
        Function f;
        f.return_type=ref(r); f.doc=ref(r); f.user_flags=r.u32(); f.flags=r.u8();
        if (f.flags & ~3u) r.fail(ParseIssue::Unsupported,"unknown Skyrim function flags");
        f.parameters=typed_names(r); f.locals=typed_names(r);
        const auto n=r.u16();
        consume_budget(r,instructions_,n,limits_.max_instructions,"instruction count limit");
        if (n>r.remaining()) r.fail(ParseIssue::Truncated,"instruction table truncated");
        f.instructions.reserve(n);
        for (std::size_t i=0;i<n;++i) {
            auto code=r.u8();
            if (code>=ops.size()) r.fail(ParseIssue::Unsupported,"opcode outside Skyrim 0..35");
            Instruction inst; inst.op=static_cast<Op>(code);
            const auto& info=ops[code];
            inst.operands.reserve(info.count);
            for (std::size_t k=0;k<info.count;++k) inst.operands.push_back(operand(r));
            if (info.variadic) {
                const auto argc=operand(r);
                const auto narg=std::get_if<std::int32_t>(&argc);
                if (!narg || *narg<0) r.fail(ParseIssue::Malformed,"invalid call argument count");
                if (static_cast<std::size_t>(*narg)>limits_.max_call_arguments)
                    r.fail(ParseIssue::Limit,"call argument limit");
                if (static_cast<std::size_t>(*narg)>r.remaining())
                    r.fail(ParseIssue::Truncated,"call operands truncated");
                inst.variadic.reserve(static_cast<std::size_t>(*narg));
                for (std::int32_t k=0;k<*narg;++k) inst.variadic.push_back(operand(r));
            }
            f.instructions.push_back(std::move(inst));
        }
        return f;
    }
    Object object(Reader& r, StringIndex name) {
        Object o; o.name=name;
        o.parent=ref(r); o.doc=ref(r); o.user_flags=r.u32(); o.auto_state=ref(r);
        const auto variables=member_count(r,9);
        o.variables.reserve(variables);
        for (std::size_t i=0;i<variables;++i) {
            Variable v; v.declaration={ref(r),ref(r)}; v.user_flags=r.u32();
            v.default_value=operand(r); o.variables.push_back(std::move(v));
        }
        const auto props=member_count(r,11);
        o.properties.reserve(props);
        for (std::size_t i=0;i<props;++i) {
            Property p; p.name=ref(r); p.type=ref(r); p.doc=ref(r);
            p.user_flags=r.u32(); p.flags=r.u8();
            if (p.flags & ~7u) r.fail(ParseIssue::Unsupported,"unknown Skyrim property flags");
            if (p.flags&4u) p.auto_variable=ref(r);
            else {
                if (p.flags&1u) p.getter=function(r);
                if (p.flags&2u) p.setter=function(r);
            }
            o.properties.push_back(std::move(p));
        }
        const auto states=member_count(r,4);
        o.states.reserve(states);
        for (std::size_t i=0;i<states;++i) {
            State s; s.name=ref(r);
            auto count=member_count(r,17);
            s.functions.reserve(count);
            for (std::size_t j=0;j<count;++j) {
                const auto fn=ref(r);
                s.functions.push_back(NamedFunction{fn,function(r)});
            }
            o.states.push_back(std::move(s));
        }
        return o;
    }
    const Limits& limits_;
    PexFile f_;
    std::size_t string_bytes_=0,members_=0,instructions_=0,operands_=0,debug_lines_=0;
};

unsigned char fold_ascii(unsigned char c) noexcept {
    return c>='A' && c<='Z' ? static_cast<unsigned char>(c+('a'-'A')) : c;
}
bool caseless(std::string_view a,std::string_view b) noexcept {
    if (a.size()!=b.size()) return false;
    for (std::size_t i=0;i<a.size();++i)
        if (fold_ascii(static_cast<unsigned char>(a[i]))!=
            fold_ascii(static_cast<unsigned char>(b[i]))) return false;
    return true;
}
std::string key_ascii(std::string_view text) {
    std::string out(text);
    for(char& c:out) c=static_cast<char>(fold_ascii(static_cast<unsigned char>(c)));
    return out;
}
} // namespace

PexFile parse_pex(std::span<const std::uint8_t> bytes,const Limits& limits) {
    return PexReader(limits).parse(bytes);
}
std::string_view PexFile::string(StringIndex index) const {
    if (index>=strings.size()) throw std::out_of_range("PEX string index");
    return strings[index];
}
const char* opcode_name(Op op) noexcept {
    const auto code=static_cast<std::uint8_t>(op);
    return code<ops.size() ? ops[code].name : "unknown";
}
bool can_execute_opcode(Op op) noexcept {
    const auto code=static_cast<std::uint8_t>(op);
    // No calls/properties (not linked to the game object system).
    return code<ops.size() && (code<=22 || code==26 || code==27 || (code>=30 && code<=33));
}

const Function* find_function(const PexFile& script,std::string_view object,
                              std::string_view state,std::string_view function) noexcept {
    auto has=[&](StringIndex i,std::string_view wanted) {
        return i<script.strings.size() && caseless(script.strings[i],wanted);
    };
    for (const auto& o:script.objects) if (has(o.name,object))
        for (const auto& s:o.states) if(has(s.name,state))
            for(const auto& f:s.functions) if(has(f.name,function)) return &f.body;
    return nullptr;
}

namespace {
struct VmFault {
    VmStatus status; std::string detail;
};
[[noreturn]] void vm_fail(VmStatus status,const char* detail) {
    throw VmFault{status,detail};
}
[[noreturn]] void invalid(const char* detail) { vm_fail(VmStatus::InvalidProgram,detail); }
[[noreturn]] void unsupported(const char* detail) { vm_fail(VmStatus::Unsupported,detail); }
[[noreturn]] void exceeded(const char* detail) { vm_fail(VmStatus::BudgetExceeded,detail); }

enum class SlotKind { None, Int, Float, Bool, String, IntArray, FloatArray, BoolArray, StringArray, Object };
SlotKind slot_kind(std::string_view name) noexcept {
    if(caseless(name,"none")) return SlotKind::None;
    if(caseless(name,"int")) return SlotKind::Int;
    if(caseless(name,"float")) return SlotKind::Float;
    if(caseless(name,"bool")) return SlotKind::Bool;
    if(caseless(name,"string")) return SlotKind::String;
    if(caseless(name,"int[]")) return SlotKind::IntArray;
    if(caseless(name,"float[]")) return SlotKind::FloatArray;
    if(caseless(name,"bool[]")) return SlotKind::BoolArray;
    if(caseless(name,"string[]")) return SlotKind::StringArray;
    return SlotKind::Object;
}
std::optional<ElementType> array_kind(SlotKind k) noexcept {
    switch(k) {
        case SlotKind::IntArray: return ElementType::Int;
        case SlotKind::FloatArray: return ElementType::Float;
        case SlotKind::BoolArray: return ElementType::Bool;
        case SlotKind::StringArray: return ElementType::String;
        default: return std::nullopt;
    }
}
SlotKind element_kind(ElementType k) {
    switch(k) {
        case ElementType::Int: return SlotKind::Int;
        case ElementType::Float: return SlotKind::Float;
        case ElementType::Bool: return SlotKind::Bool;
        case ElementType::String: return SlotKind::String;
    }
    invalid("unknown array type");
}
Value default_value(SlotKind k) {
    switch(k) {
        case SlotKind::Int: return std::int32_t{0};
        case SlotKind::Float: return float{0};
        case SlotKind::Bool: return false;
        case SlotKind::String: return std::string{};
        default: return std::monostate{};
    }
}
bool truth(const Value& v) {
    if(const auto x=std::get_if<bool>(&v)) return *x;
    if(const auto x=std::get_if<std::int32_t>(&v)) return *x!=0;
    if(const auto x=std::get_if<float>(&v)) {
        if(!std::isfinite(*x)) invalid("nonfinite float");
        return *x!=0;
    }
    if(const auto x=std::get_if<std::string>(&v)) return !x->empty();
    if(const auto x=std::get_if<std::shared_ptr<Array>>(&v)) return *x!=nullptr;
    return false;
}
std::int32_t int_value(const Value& v) {
    if(const auto x=std::get_if<std::int32_t>(&v)) return *x;
    invalid("expected integer");
}
float float_value(const Value& v) {
    if(const auto x=std::get_if<float>(&v)) {
        if(!std::isfinite(*x)) invalid("nonfinite float");
        return *x;
    }
    if(const auto x=std::get_if<std::int32_t>(&v)) return static_cast<float>(*x);
    invalid("expected numeric value");
}
std::int32_t int_checked(std::int64_t n) {
    if(n<std::numeric_limits<std::int32_t>::min() || n>std::numeric_limits<std::int32_t>::max())
        invalid("integer overflow not supported");
    return static_cast<std::int32_t>(n);
}
float float_checked(float x) {
    if(!std::isfinite(x)) invalid("nonfinite floating result");
    return x;
}
bool equal(const Value& a,const Value& b) {
    if(a.index()==b.index()) return a==b;
    if((std::holds_alternative<std::int32_t>(a)||std::holds_alternative<float>(a)) &&
       (std::holds_alternative<std::int32_t>(b)||std::holds_alternative<float>(b)))
        return float_value(a)==float_value(b);
    if(auto p=std::get_if<std::shared_ptr<Array>>(&a); p && std::holds_alternative<std::monostate>(b))
        return !*p;
    if(auto p=std::get_if<std::shared_ptr<Array>>(&b); p && std::holds_alternative<std::monostate>(a))
        return !*p;
    return false;
}

class Vm {
public:
    Vm(const PexFile& file,const Function& fn,const VmLimits& limits)
        : file_(file),fn_(fn),lim_(limits) {}
    ExecutionResult run(std::span<const Value> args) {
        try {
            if(fn_.flags&~3u) unsupported("unknown function flags");
            if(fn_.flags&2u) unsupported("native functions are not bound");
            if(args.size()!=fn_.parameters.size()) invalid("argument count mismatch");
            if(fn_.parameters.size()>lim_.max_frame_slots ||
               fn_.locals.size()>lim_.max_frame_slots-fn_.parameters.size()) exceeded("frame slots limit");
            return_kind_=slot_kind(str(fn_.return_type));
            if(return_kind_==SlotKind::Object) unsupported("object return type is not linked");
            for(std::size_t i=0;i<fn_.parameters.size();++i)
                add_slot(fn_.parameters[i],args[i]);
            for(const auto& local:fn_.locals) add_slot(local,std::nullopt);
            while(pc_<fn_.instructions.size()) {
                if(steps_>=lim_.instruction_budget) exceeded("instruction budget");
                ++steps_;
                const auto& in=fn_.instructions[pc_];
                const auto code=static_cast<std::uint8_t>(in.op);
                if(code>=ops.size()) unsupported("unknown opcode");
                if(in.operands.size()!=ops[code].count ||
                   (!ops[code].variadic && !in.variadic.empty())) invalid("operand arity mismatch");
                if(!can_execute_opcode(in.op))
                    return failure(VmStatus::Unsupported,std::string("unbound opcode: ")+opcode_name(in.op));
                std::size_t next=pc_+1;
                auto get=[&](std::size_t i){return resolve(in.operands[i]);};
                auto set=[&](std::size_t i,Value v){auto& slot=destination(in.operands[i]); store(slot,std::move(v));};
                auto iv=[&](std::size_t i){return int_value(get(i));};
                auto fv=[&](std::size_t i){return float_value(get(i));};
                switch(in.op) {
                    case Op::Nop: break;
                    case Op::IAdd: set(0,int_checked(std::int64_t(iv(1))+iv(2))); break;
                    case Op::ISub: set(0,int_checked(std::int64_t(iv(1))-iv(2))); break;
                    case Op::IMul: set(0,int_checked(std::int64_t(iv(1))*iv(2))); break;
                    case Op::INeg: set(0,int_checked(-std::int64_t(iv(1)))); break;
                    case Op::IDiv: case Op::IMod: {
                        auto a=std::int64_t(iv(1)), b=std::int64_t(iv(2));
                        if(!b) invalid("integer division by zero");
                        set(0,int_checked(in.op==Op::IDiv ? a/b : a%b)); break;
                    }
                    case Op::FAdd: set(0,float_checked(fv(1)+fv(2))); break;
                    case Op::FSub: set(0,float_checked(fv(1)-fv(2))); break;
                    case Op::FMul: set(0,float_checked(fv(1)*fv(2))); break;
                    case Op::FNeg: set(0,float_checked(-fv(1))); break;
                    case Op::FDiv: {
                        const auto a=fv(1),b=fv(2);
                        if(b==0.0f) invalid("floating division by zero");
                        set(0,float_checked(a/b)); break;
                    }
                    case Op::Not: set(0,!truth(get(1))); break;
                    case Op::Assign: set(0,get(1)); break;
                    case Op::Cast: {
                        auto& target=destination(in.operands[0]);
                        store(target,cast_value(target.kind,get(1))); break;
                    }
                    case Op::CmpEq: set(0,equal(get(1),get(2))); break;
                    case Op::CmpLt: case Op::CmpLe: case Op::CmpGt: case Op::CmpGe: {
                        auto a=get(1),b=get(2);
                        bool result=false;
                        if(auto ai=std::get_if<std::int32_t>(&a); ai && std::holds_alternative<std::int32_t>(b)) {
                            auto bi=std::get<std::int32_t>(b);
                            if(in.op==Op::CmpLt) result=*ai<bi;
                            if(in.op==Op::CmpLe) result=*ai<=bi;
                            if(in.op==Op::CmpGt) result=*ai>bi;
                            if(in.op==Op::CmpGe) result=*ai>=bi;
                        } else {
                            auto af=float_value(a), bf=float_value(b);
                            if(in.op==Op::CmpLt) result=af<bf;
                            if(in.op==Op::CmpLe) result=af<=bf;
                            if(in.op==Op::CmpGt) result=af>bf;
                            if(in.op==Op::CmpGe) result=af>=bf;
                        }
                        set(0,result); break;
                    }
                    case Op::Jump: next=jump_target(in.operands[0]); break;
                    case Op::JumpTrue: case Op::JumpFalse: {
                        // Validate target even when branch is not taken.
                        const auto target=jump_target(in.operands[1]);
                        if(truth(get(0))==(in.op==Op::JumpTrue)) next=target;
                        break;
                    }
                    case Op::Return: {
                        auto v=get(0);
                        check_type(return_kind_,v);
                        return {VmStatus::Success,std::move(v),steps_,pc_,"returned"};
                    }
                    case Op::StrCat: {
                        auto a=get(1),b=get(2);
                        auto s=std::get_if<std::string>(&a),t=std::get_if<std::string>(&b);
                        if(!s||!t) invalid("strcat operands must be strings");
                        if(s->size()>lim_.max_string_length || t->size()>lim_.max_string_length-s->size())
                            exceeded("concatenated string limit");
                        std::string joined=*s; joined+=*t;
                        account_string(joined.size());
                        set(0,std::move(joined)); break;
                    }
                    case Op::ArrayCreate: {
                        auto& dst=destination(in.operands[0]);
                        auto elem=array_kind(dst.kind);
                        if(!elem) invalid("array_create destination must be a scalar array");
                        auto count=iv(1);
                        if(count<0) invalid("negative array size");
                        auto n=static_cast<std::size_t>(count);
                        if(n>lim_.max_array_length || array_values_>lim_.max_array_values ||
                           n>lim_.max_array_values-array_values_) exceeded("array allocation limit");
                        array_values_+=n;
                        auto array=std::make_shared<Array>(); array->element_type=*elem;
                        array->elements.assign(n,default_value(element_kind(*elem)));
                        store(dst,std::move(array)); break;
                    }
                    case Op::ArrayLength: {
                        auto a=get(1);
                        if(std::holds_alternative<std::monostate>(a)) {set(0,std::int32_t{0});break;}
                        auto array=array_value(a); set(0,int_checked(static_cast<std::int64_t>(array->elements.size()))); break;
                    }
                    case Op::ArrayGet: {
                        auto array=array_value(get(1));
                        auto ix=index(*array,iv(2)); auto v=array->elements[ix];
                        account_value(v); set(0,std::move(v)); break;
                    }
                    case Op::ArraySet: {
                        auto array=array_value(get(0)); auto ix=index(*array,iv(1)); auto v=get(2);
                        check_type(element_kind(array->element_type),v);
                        array->elements[ix]=std::move(v); break;
                    }
                    default: unsupported("opcode has no execution handler");
                }
                pc_=next;
            }
            return failure(VmStatus::InvalidProgram,"instruction stream fell through without return");
        } catch(const VmFault& f) {
            return failure(f.status,f.detail);
        }
    }
private:
    struct Slot { SlotKind kind; Value value; };
    std::string_view str(StringIndex i) const {
        if(i>=file_.strings.size()) invalid("invalid string index");
        return file_.strings[i];
    }
    ExecutionResult failure(VmStatus status,std::string detail) {
        return {status,{},steps_,pc_,std::move(detail)};
    }
    void account_string(std::size_t n) {
        if(n>lim_.max_string_length || string_bytes_>lim_.max_string_bytes ||
           n>lim_.max_string_bytes-string_bytes_) exceeded("VM string budget");
        string_bytes_+=n;
    }
    void account_value(const Value& v) {
        if(const auto s=std::get_if<std::string>(&v)) account_string(s->size());
        if(const auto f=std::get_if<float>(&v); f && !std::isfinite(*f)) invalid("nonfinite float");
    }
    void check_type(SlotKind kind,const Value& v) const {
        bool ok=false;
        switch(kind) {
            case SlotKind::None: ok=std::holds_alternative<std::monostate>(v);break;
            case SlotKind::Int: ok=std::holds_alternative<std::int32_t>(v);break;
            case SlotKind::Float: ok=std::holds_alternative<float>(v);break;
            case SlotKind::Bool: ok=std::holds_alternative<bool>(v);break;
            case SlotKind::String: ok=std::holds_alternative<std::string>(v);break;
            case SlotKind::Object: unsupported("object references are not linked");
            default:
                if(std::holds_alternative<std::monostate>(v)) ok=true;
                else if(const auto x=std::get_if<std::shared_ptr<Array>>(&v))
                    ok=(*x==nullptr || (*x)->element_type==*array_kind(kind));
                break;
        }
        if(!ok) invalid("type mismatch; implicit coercion outside tested subset");
    }
    void store(Slot& slot,Value v) {
        check_type(slot.kind,v);
        slot.value=std::move(v);
    }
    void add_slot(const TypedName& typed,std::optional<Value> value) {
        auto name=key_ascii(str(typed.name)); auto kind=slot_kind(str(typed.type));
        if(kind==SlotKind::Object) unsupported("object locals/parameters are not linked");
        if(slots_.contains(name)) invalid("duplicate frame slot");
        auto v=value ? std::move(*value) : default_value(kind);
        check_type(kind,v); account_value(v);
        // Caller-supplied array references would expose mutations to caller. Reject at this milestone.
        if(value && std::holds_alternative<std::shared_ptr<Array>>(v))
            unsupported("external array parameters not supported");
        slots_.emplace(std::move(name),Slot{kind,std::move(v)});
    }
    Slot& destination(const Operand& o) {
        const auto id=std::get_if<Identifier>(&o);
        if(!id) invalid("destination is not an identifier");
        const auto it=slots_.find(key_ascii(str(id->index)));
        if(it==slots_.end()) unsupported("identifier is not a local/parameter (instance fields unbound)");
        return it->second;
    }
    Value resolve(const Operand& op) {
        Value v;
        if(auto id=std::get_if<Identifier>(&op)) {
            const auto it=slots_.find(key_ascii(str(id->index)));
            if(it==slots_.end()) unsupported("identifier is not a local/parameter (instance fields unbound)");
            v=it->second.value;
        } else if(auto literal=std::get_if<StringLiteral>(&op)) {
            v=std::string(str(literal->index));
        } else if(auto i=std::get_if<std::int32_t>(&op)) v=*i;
        else if(auto f=std::get_if<float>(&op)) v=*f;
        else if(auto b=std::get_if<bool>(&op)) v=*b;
        account_value(v); return v;
    }
    std::size_t jump_target(const Operand& op) {
        const auto delta=std::get_if<std::int32_t>(&op);
        if(!delta) invalid("branch displacement is not an integer literal");
        auto target=static_cast<std::int64_t>(pc_)+*delta;
        if(target<0 || static_cast<std::uint64_t>(target)>=fn_.instructions.size())
            invalid("branch target outside function");
        return static_cast<std::size_t>(target);
    }
    std::shared_ptr<Array> array_value(const Value& v) {
        const auto p=std::get_if<std::shared_ptr<Array>>(&v);
        if(!p||!*p) invalid("array is None or incompatible");
        if((*p)->elements.size()>lim_.max_array_length) exceeded("array size limit");
        return *p;
    }
    std::size_t index(const Array& a,std::int32_t i) {
        if(i<0||static_cast<std::size_t>(i)>=a.elements.size()) invalid("array index outside range");
        return static_cast<std::size_t>(i);
    }
    Value cast_value(SlotKind kind,Value source) {
        if(kind==SlotKind::Bool) return truth(source);
        if(kind==SlotKind::Int) {
            if(auto i=std::get_if<std::int32_t>(&source)) return *i;
            if(auto b=std::get_if<bool>(&source)) return std::int32_t(*b?1:0);
            if(auto f=std::get_if<float>(&source)) {
                if(!std::isfinite(*f) ||
                   double(*f)<double(std::numeric_limits<std::int32_t>::min()) ||
                   double(*f)>double(std::numeric_limits<std::int32_t>::max()))
                    invalid("float-to-int outside range");
                return static_cast<std::int32_t>(*f);
            }
            if(auto s=std::get_if<std::string>(&source)) {
                std::int32_t x=0; auto r=std::from_chars(s->data(),s->data()+s->size(),x);
                if(r.ec!=std::errc{} || r.ptr!=s->data()+s->size()) invalid("invalid integer string");
                return x;
            }
            unsupported("int cast of incompatible type");
        }
        if(kind==SlotKind::Float) {
            if(auto b=std::get_if<bool>(&source)) return *b ? 1.0f : 0.0f;
            return float_value(source);
        }
        if(kind==SlotKind::String) {
            if(std::holds_alternative<std::string>(source)) return source;
            if(auto i=std::get_if<std::int32_t>(&source)) {
                auto s=std::to_string(*i); account_string(s.size()); return s;
            }
            if(auto b=std::get_if<bool>(&source)) {
                std::string s=*b?"True":"False"; account_string(s.size()); return s;
            }
            unsupported("this string cast is not implemented");
        }
        check_type(kind,source);
        return source;
    }

    const PexFile& file_;
    const Function& fn_;
    const VmLimits& lim_;
    SlotKind return_kind_=SlotKind::None;
    std::unordered_map<std::string,Slot> slots_;
    std::size_t pc_=0,steps_=0,string_bytes_=0,array_values_=0;
};
} // namespace

ExecutionResult execute(const PexFile& script,const Function& function,
                        std::span<const Value> args,const VmLimits& limits) {
    return Vm(script,function,limits).run(args);
}

EssHeader inspect_ess(std::span<const std::uint8_t> bytes,const Limits& limits) {
    Reader r(bytes,false);
    constexpr std::string_view magic="TESV_SAVEGAME";
    const auto prefix=r.take(magic.size());
    if(!std::equal(prefix.begin(),prefix.end(),magic.begin()))
        r.fail(ParseIssue::Unsupported,"not a TESV_SAVEGAME header");
    EssHeader h; h.header_bytes=r.u32();
    if(h.header_bytes>limits.max_ess_header_bytes) r.fail(ParseIssue::Limit,"ESS header limit");
    auto body=r.sub(h.header_bytes);
    h.version=body.u32();
    // Exact, conservative PC header layouts; do not infer AE/Switch/VR by version alone.
    if(h.version==9) h.edition=EssEdition::Legendary;
    else if(h.version==12) h.edition=EssEdition::SpecialFamily;
    else body.fail(ParseIssue::Unsupported,"only ESS header version 9 and 12");
    h.save_number=body.u32();
    auto discard_string=[&](){auto n=body.u16(); body.take(n);};
    discard_string(); // player name
    h.level=body.u32();
    discard_string(); // location
    discard_string(); // game date
    discard_string(); // race editor ID
    body.u16(); // sex
    body.f32(); // experience
    body.f32(); // next level
    body.u64(); // file time
    h.screenshot_width=body.u32(); h.screenshot_height=body.u32();
    if(h.edition==EssEdition::SpecialFamily) {
        const auto c=body.u16();
        if(c>2) body.fail(ParseIssue::Unsupported,"unknown ESS compression");
        h.compression=static_cast<EssCompression>(c);
    }
    body.require_end();
    const auto bpp=h.edition==EssEdition::Legendary?3u:4u;
    const auto pixels=std::uint64_t(h.screenshot_width)*std::uint64_t(h.screenshot_height);
    if(pixels>limits.max_ess_screenshot_bytes/bpp) r.fail(ParseIssue::Limit,"ESS screenshot limit");
    h.screenshot_offset=r.pos(); h.screenshot_bytes=static_cast<std::size_t>(pixels*bpp);
    r.take(h.screenshot_bytes);
    h.body_offset=r.pos();
    return h; // body explicitly not interpreted
}

namespace {
bool finite(Vec3 v) noexcept {return std::isfinite(v.x)&&std::isfinite(v.y)&&std::isfinite(v.z);}
Vec3 add(Vec3 a,Vec3 b) noexcept {return {a.x+b.x,a.y+b.y,a.z+b.z};}
Vec3 mul(Vec3 a,float b) noexcept {return {a.x*b,a.y*b,a.z*b};}
Vec3 cross(Vec3 a,Vec3 b) noexcept {return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
double dot(Quat a,Quat b) noexcept {
    return double(a.x)*b.x+double(a.y)*b.y+double(a.z)*b.z+double(a.w)*b.w;
}
Quat normalize(Quat q) {
    double d=std::sqrt(dot(q,q));
    if(!std::isfinite(d)||d==0) throw std::invalid_argument("invalid rotation quaternion");
    return {float(q.x/d),float(q.y/d),float(q.z/d),float(q.w/d)};
}
Quat multiply(Quat a,Quat b) noexcept {
    return {
        a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
        a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
        a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w,
        a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z
    };
}
Vec3 rotate(Quat q,Vec3 v) noexcept {
    // q already normalized. Equivalent to q*v*conjugate(q).
    Vec3 u{q.x,q.y,q.z}; auto t=mul(cross(u,v),2.0f);
    return add(v,add(mul(t,q.w),cross(u,t)));
}
Transform checked_transform(Transform t) {
    if(!finite(t.translation)||!std::isfinite(t.scale)||t.scale<=0)
        throw std::invalid_argument("nonfinite/nonpositive transform");
    t.rotation=normalize(t.rotation);
    return t;
}
Quat slerp(Quat a,Quat b,float t) {
    auto d=dot(a,b);
    if(d<0) { b={-b.x,-b.y,-b.z,-b.w}; d=-d; }
    d=std::clamp(d,0.0,1.0);
    if(d>0.9995) return normalize({
        std::lerp(a.x,b.x,t),std::lerp(a.y,b.y,t),
        std::lerp(a.z,b.z,t),std::lerp(a.w,b.w,t)});
    const auto angle=std::acos(d), denominator=std::sin(angle);
    const auto u=std::sin((1.0-t)*angle)/denominator, v=std::sin(t*angle)/denominator;
    return normalize({
        float(a.x*u+b.x*v),float(a.y*u+b.y*v),
        float(a.z*u+b.z*v),float(a.w*u+b.w*v)});
}
bool valid_box(const Aabb& b) noexcept {
    return finite(b.min) && finite(b.max) &&
        b.min.x<=b.max.x && b.min.y<=b.max.y && b.min.z<=b.max.z;
}
} // namespace

Transform interpolate_transform(const Transform& a,const Transform& b,float t) {
    const auto aa=checked_transform(a),bb=checked_transform(b);
    if(!std::isfinite(t)) throw std::invalid_argument("nonfinite blend parameter");
    t=std::clamp(t,0.0f,1.0f);
    return checked_transform({
        {std::lerp(aa.translation.x,bb.translation.x,t),
         std::lerp(aa.translation.y,bb.translation.y,t),
         std::lerp(aa.translation.z,bb.translation.z,t)},
        slerp(aa.rotation,bb.rotation,t), std::lerp(aa.scale,bb.scale,t)
    });
}
Transform sample_transform(std::span<const Keyframe> keys,float seconds) {
    if(keys.empty()||!std::isfinite(seconds)) throw std::invalid_argument("invalid animation sample");
    if(keys.size()>1048576) throw std::invalid_argument("animation key limit");
    float last=-std::numeric_limits<float>::infinity();
    for(const auto& key:keys) {
        if(!std::isfinite(key.seconds)||key.seconds<=last)
            throw std::invalid_argument("keys must be finite and strictly ordered");
        checked_transform(key.local);
        last=key.seconds;
    }
    if(seconds<=keys.front().seconds) return checked_transform(keys.front().local);
    if(seconds>=keys.back().seconds) return checked_transform(keys.back().local);
    auto upper=std::upper_bound(keys.begin(),keys.end(),seconds,
        [](float t,const Keyframe& k){return t<k.seconds;});
    const auto& a=*(upper-1); const auto& b=*upper;
    auto t=float((double(seconds)-a.seconds)/(double(b.seconds)-a.seconds));
    return interpolate_transform(a.local,b.local,t);
}
Transform compose_transform(const Transform& parent,const Transform& local) {
    const auto p=checked_transform(parent),l=checked_transform(local);
    return checked_transform({add(p.translation,rotate(p.rotation,mul(l.translation,p.scale))),
                              multiply(p.rotation,l.rotation),p.scale*l.scale});
}
std::vector<Transform> evaluate_skeleton(std::span<const std::int32_t> parents,
                                         std::span<const Transform> local_pose) {
    if(parents.size()!=local_pose.size()||parents.size()>65536)
        throw std::invalid_argument("invalid skeleton size");
    const auto n=parents.size();
    std::vector<Transform> world(n);
    std::vector<std::uint8_t> visited(n,0); // 0 unseen, 1 active path, 2 finalized
    std::vector<std::size_t> path;
    for(std::size_t i=0;i<n;++i) {
        const auto p=parents[i];
        if(p<-1 || (p>=0&&static_cast<std::size_t>(p)>=n))
            throw std::invalid_argument("parent outside skeleton");
    }
    for(std::size_t i=0;i<n;++i) {
        if(visited[i]==2) continue;
        path.clear();
        std::int32_t j=static_cast<std::int32_t>(i);
        while(j>=0 && visited[static_cast<std::size_t>(j)]!=2) {
            auto k=static_cast<std::size_t>(j);
            if(visited[k]==1) throw std::invalid_argument("skeleton parent cycle");
            visited[k]=1;
            path.push_back(k);
            j=parents[k];
        }
        // Unwind root-first, even if input bone array isn't in parent-before-child order.
        while(!path.empty()) {
            auto k=path.back(); path.pop_back();
            const auto parent=parents[k];
            world[k]=parent<0 ? checked_transform(local_pose[k]) :
                compose_transform(world[static_cast<std::size_t>(parent)],local_pose[k]);
            visited[k]=2;
        }
    }
    return world;
}
bool overlaps(const Aabb& a,const Aabb& b) noexcept {
    return valid_box(a)&&valid_box(b)&&
        a.min.x<=b.max.x&&a.max.x>=b.min.x&&
        a.min.y<=b.max.y&&a.max.y>=b.min.y&&
        a.min.z<=b.max.z&&a.max.z>=b.min.z;
}
std::optional<RayHit> raycast_aabb(Vec3 origin,Vec3 direction,const Aabb& bounds,
                                  float max_distance) noexcept {
    if(!finite(origin)||!finite(direction)||!valid_box(bounds)||
       !std::isfinite(max_distance)||max_distance<0) return std::nullopt;
    const auto length=std::sqrt(double(direction.x)*direction.x+
                                double(direction.y)*direction.y+
                                double(direction.z)*direction.z);
    if(length==0||!std::isfinite(length)) return std::nullopt;
    const std::array<double,3> o{origin.x,origin.y,origin.z};
    const std::array<double,3> d{direction.x/length,direction.y/length,direction.z/length};
    const std::array<double,3> lo{bounds.min.x,bounds.min.y,bounds.min.z};
    const std::array<double,3> hi{bounds.max.x,bounds.max.y,bounds.max.z};
    std::array<float,3> normal{};
    double enter=0,exit=max_distance;
    for(std::size_t i=0;i<3;++i) {
        if(d[i]==0) {
            if(o[i]<lo[i]||o[i]>hi[i]) return std::nullopt;
            continue;
        }
        auto t1=(lo[i]-o[i])/d[i], t2=(hi[i]-o[i])/d[i];
        auto sign=-1.0f;
        if(t1>t2) {std::swap(t1,t2);sign=1.0f;}
        if(t1>enter) {enter=t1;normal={};normal[i]=sign;}
        exit=std::min(exit,t2);
        if(enter>exit) return std::nullopt;
    }
    return RayHit{float(enter),{normal[0],normal[1],normal[2]}};
}

namespace {
struct GroundSample {
    TerrainMotionStatus status=TerrainMotionStatus::MissingTerrain;
    float support=0;
    double steepness=0;
};

bool valid_motion_limits(const TerrainMotionLimits& l) noexcept {
    const auto positive=[](float v){return std::isfinite(v) && v>0;};
    const auto nonnegative=[](float v){return std::isfinite(v) && v>=0;};
    return valid_box(l.bounds) && positive(l.radius) && positive(l.body_height) &&
        double(l.body_height)>=2.0*l.radius &&
        nonnegative(l.max_step_up) && nonnegative(l.max_step_down) &&
        nonnegative(l.max_slope_degrees) && l.max_slope_degrees<90 &&
        positive(l.max_substep) && positive(l.max_speed) && positive(l.max_dt) &&
        l.max_substeps>0 && l.max_substeps<=128;
}

// Center and eight equally spaced ring samples. No interpolation or invented ground
// in this layer: the callback handles actual LAND sampling / cell boundaries.
GroundSample sample_ground(Vec3 center,const TerrainHeight& height,
                           const TerrainMotionLimits& l) {
    if(!finite(center) || double(center.x)-l.radius<l.bounds.min.x ||
       double(center.x)+l.radius>l.bounds.max.x ||
       double(center.z)-l.radius<l.bounds.min.z ||
       double(center.z)+l.radius>l.bounds.max.z)
        return {TerrainMotionStatus::Bounds};
    constexpr float diagonal=0.7071067811865475244f;
    const std::array<Vec3,9> offsets{{{0,0,0}, {1,0,0}, {-1,0,0}, {0,0,1}, {0,0,-1},
        {diagonal,0,diagonal}, {-diagonal,0,-diagonal},
        {diagonal,0,-diagonal}, {-diagonal,0,diagonal}}};
    std::array<float,9> sample{};
    std::array<Vec3,9> points{};
    for(std::size_t i=0;i<points.size();++i) {
        points[i]={center.x+offsets[i].x*l.radius,center.y,center.z+offsets[i].z*l.radius};
        if(!finite(points[i]) || points[i].x<l.bounds.min.x || points[i].x>l.bounds.max.x ||
           points[i].z<l.bounds.min.z || points[i].z>l.bounds.max.z)
            return {TerrainMotionStatus::Bounds};
        if(i>0 && points[i].x==center.x && points[i].z==center.z)
            return {TerrainMotionStatus::InvalidInput}; // precision insufficient at this world extent
        const auto value=height(points[i]);
        if(!value || !std::isfinite(*value)) return {TerrainMotionStatus::MissingTerrain};
        if(*value<l.bounds.min.y || double(*value)+l.body_height>l.bounds.max.y)
            return {TerrainMotionStatus::Bounds};
        sample[i]=*value;
    }
    auto support=*std::max_element(sample.begin(),sample.end());
    // Central gradient captures slopes at arbitrary heading. The ring also checks
    // localized height discontinuities that can be hidden by central derivatives.
    const double dx=double(points[1].x)-points[2].x;
    const double dz=double(points[3].z)-points[4].z;
    if(dx<=0 || dz<=0) return {TerrainMotionStatus::InvalidInput};
    double steepness=std::hypot((double(sample[1])-sample[2])/dx,
                               (double(sample[3])-sample[4])/dz);
    for(std::size_t i=1;i<points.size();++i) {
        const auto d=std::hypot(double(points[i].x)-center.x,double(points[i].z)-center.z);
        if(d<=0) return {TerrainMotionStatus::InvalidInput};
        steepness=std::max(steepness,std::abs(double(sample[i])-sample[0])/d);
    }
    return {TerrainMotionStatus::Grounded,support,steepness};
}
} // namespace

TerrainMotionResult step_terrain_motion(Vec3 feet,Vec3 horizontal_velocity,float dt,
                                       const TerrainHeight& height,const TerrainMotionLimits& l) {
    TerrainMotionResult result;
    if(finite(feet)) result.feet=feet;
    if(!finite(feet) || !finite(horizontal_velocity) || !std::isfinite(dt) || dt<0 ||
       !height || !valid_motion_limits(l)) {
        result.blocked=true;
        return result;
    }
    const auto initial=sample_ground(feet,height,l);
    if(initial.status!=TerrainMotionStatus::Grounded) {
        result.status=initial.status;
        result.blocked=true;
        return result;
    }
    result.status=TerrainMotionStatus::Grounded;
    result.grounded=true;
    result.feet.y=initial.support;
    constexpr double rad_per_degree=0.01745329251994329576923690768489;
    const double max_gradient=std::tan(double(l.max_slope_degrees)*rad_per_degree);
    constexpr double slope_tolerance=1e-5;
    if(initial.steepness>max_gradient+slope_tolerance) {
        result.status=TerrainMotionStatus::SlopeLimit;
        result.blocked=true;
        return result;
    }
    const double speed=std::hypot(double(horizontal_velocity.x),double(horizontal_velocity.z));
    const double use_dt=std::min(double(dt),double(l.max_dt));
    const double use_speed=std::min(speed,double(l.max_speed));
    result.clamped=use_dt<double(dt) || use_speed<speed;
    double distance=use_speed*use_dt;
    if(distance==0) return result;
    const double step_length=std::min(double(l.max_substep),double(l.radius)*0.5);
    const double distance_budget=step_length*l.max_substeps;
    if(distance>distance_budget) {
        distance=distance_budget;
        result.clamped=true;
    }
    const auto count=static_cast<std::uint32_t>(std::clamp(std::ceil(distance/step_length),
                                                          1.0,double(l.max_substeps)));
    const double step=distance/count;
    const double sx=step*(horizontal_velocity.x/speed), sz=step*(horizontal_velocity.z/speed);
    auto advance=[&](double x,double z) -> TerrainMotionStatus {
        const double nx=double(result.feet.x)+x,nz=double(result.feet.z)+z;
        if(nx<l.bounds.min.x || nx>l.bounds.max.x || nz<l.bounds.min.z || nz>l.bounds.max.z)
            return TerrainMotionStatus::Bounds;
        Vec3 next{float(nx),result.feet.y,float(nz)};
        if(next.x==result.feet.x && next.z==result.feet.z)
            return TerrainMotionStatus::Grounded; // sub-float-precision displacement
        auto ground=sample_ground(next,height,l);
        if(ground.status!=TerrainMotionStatus::Grounded) return ground.status;
        const double delta=double(ground.support)-result.feet.y;
        // Step caps apply independently from local slope (e.g. abrupt small ledges).
        constexpr double height_tolerance=1e-5;
        if(delta>l.max_step_up+height_tolerance || -delta>l.max_step_down+height_tolerance)
            return TerrainMotionStatus::StepLimit;
        if(ground.steepness>max_gradient+slope_tolerance)
            return TerrainMotionStatus::SlopeLimit;
        next.y=ground.support;
        result.feet=next;
        result.moved=true;
        return TerrainMotionStatus::Grounded;
    };
    for(std::uint32_t i=0;i<count;++i) {
        ++result.substeps;
        const auto status=advance(sx,sz);
        if(status==TerrainMotionStatus::Grounded) continue;
        if(!result.blocked) result.status=status;
        result.blocked=true;
        if(!l.slide_along_boundaries || sx==0 || sz==0) break;
        // Deterministic one-axis fallback allows motion tangent to a missing-cell
        // boundary or steep slope. It never advances an unchecked full displacement.
        const auto before=result.feet;
        const auto a=std::abs(sx)>=std::abs(sz) ? advance(sx,0) : advance(0,sz);
        if(a==TerrainMotionStatus::Grounded &&
           (result.feet.x!=before.x || result.feet.z!=before.z)) continue;
        const auto b=std::abs(sx)>=std::abs(sz) ? advance(0,sz) : advance(sx,0);
        if(b==TerrainMotionStatus::Grounded &&
           (result.feet.x!=before.x || result.feet.z!=before.z)) continue;
        break;
    }
    return result;
}

namespace {
constexpr double pi=3.1415926535897932384626433832795;
constexpr double tau=2*pi;
float wrapped_angle(double angle) noexcept {return static_cast<float>(std::remainder(angle,tau));}
float blend_angle(float a,float b,float t) noexcept {
    return wrapped_angle(double(a)+double(wrapped_angle(double(b)-a))*t);
}
float response(float rate,float dt) noexcept {return float(-std::expm1(-double(rate)*dt));}
Vec3 vector_lerp(Vec3 a,Vec3 b,float t) noexcept {
    return {std::lerp(a.x,b.x,t),std::lerp(a.y,b.y,t),std::lerp(a.z,b.z,t)};
}
Quat axis_x(float radians) noexcept {return {std::sin(radians*.5f),0,0,std::cos(radians*.5f)};}
Quat axis_z(float radians) noexcept {return {0,0,std::sin(radians*.5f),std::cos(radians*.5f)};}
Quat heading_rotation(float yaw) noexcept {return {0,-std::sin(yaw*.5f),0,std::cos(yaw*.5f)};}

bool valid_third_limits(const ThirdPersonLimits& l) noexcept {
    auto in=[](float x,float lo,float hi){return std::isfinite(x)&&x>=lo&&x<=hi;};
    return valid_motion_limits(l.terrain) && in(l.walk_speed,.01f,64) &&
        in(l.run_speed,l.walk_speed,64) && l.run_speed<=l.terrain.max_speed &&
        in(l.acceleration,.01f,1000) && in(l.deceleration,.01f,1000) &&
        in(l.facing_rate,.01f,1000) && in(l.orbit_rate,.01f,1000) &&
        in(l.follow_rate,.01f,1000) && in(l.boom_return_rate,.01f,1000) &&
        in(l.pivot_height,.1f,5) && l.pivot_height<=l.terrain.body_height &&
        in(l.orbit_distance,.1f,100) && in(l.camera_clearance,0,l.pivot_height*.9f) &&
        in(l.min_pitch,-1.45f,0) && in(l.max_pitch,l.min_pitch,1.45f) &&
        in(l.max_look_delta,.001f,6.3f) && in(l.walk_stride,.1f,10) &&
        in(l.run_stride,l.walk_stride,10) && in(l.fov_degrees,20,120) &&
        l.boom_samples>0 && l.boom_samples<=64;
}

bool valid_third_state(const ThirdPersonState& s) noexcept {
    return s.initialized && finite(s.feet) && finite(s.velocity) && finite(s.camera_focus) &&
        finite(s.camera.position) && std::isfinite(s.camera.yaw) && std::isfinite(s.camera.pitch) &&
        std::isfinite(s.camera.fov_degrees) && std::isfinite(s.facing_yaw) &&
        std::isfinite(s.orbit_yaw) && std::isfinite(s.orbit_pitch) &&
        std::isfinite(s.target_yaw) && std::isfinite(s.target_pitch) &&
        std::isfinite(s.camera_distance) && s.camera_distance>=0 &&
        std::isfinite(s.gait_phase) && s.gait_phase>=0 && s.gait_phase<float(tau)+1e-4f &&
        std::isfinite(s.gait_weight) && s.gait_weight>=0 && s.gait_weight<=1 &&
        std::isfinite(s.run_weight) && s.run_weight>=0 && s.run_weight<=1 &&
        std::isfinite(s.speed) && s.speed>=0;
}

bool camera_sample_safe(Vec3 p,const TerrainHeight& height,const ThirdPersonLimits& l) {
    if(!finite(p) || p.x<l.terrain.bounds.min.x || p.x>l.terrain.bounds.max.x ||
       p.y<l.terrain.bounds.min.y || p.y>l.terrain.bounds.max.y ||
       p.z<l.terrain.bounds.min.z || p.z>l.terrain.bounds.max.z) return false;
    const auto h=height(p);
    return h && std::isfinite(*h) && double(p.y)>=double(*h)+l.camera_clearance;
}

// The boom is conservatively shortened against the sampled heightfield, not a
// collision trace against imported objects. Shoulder target smoothing is separate.
bool update_orbit_camera(ThirdPersonState& s,const TerrainHeight& height,
                         const ThirdPersonLimits& l,float dt,bool initial) {
    const Vec3 wanted_focus{s.feet.x,s.feet.y+l.pivot_height,s.feet.z};
    s.camera_focus=initial?wanted_focus:vector_lerp(s.camera_focus,wanted_focus,response(l.follow_rate,dt));
    if(!camera_sample_safe(s.camera_focus,height,l)) s.camera_focus=wanted_focus;
    if(!camera_sample_safe(s.camera_focus,height,l)) return false;
    const float cos_pitch=std::cos(s.orbit_pitch);
    const Vec3 forward{std::sin(s.orbit_yaw)*cos_pitch,std::sin(s.orbit_pitch),-std::cos(s.orbit_yaw)*cos_pitch};
    float available=0;
    for(std::uint32_t i=1;i<=l.boom_samples;++i) {
        const float d=l.orbit_distance*float(i)/float(l.boom_samples);
        if(!camera_sample_safe(add(s.camera_focus,mul(forward,-d)),height,l)) break;
        available=d;
    }
    s.camera_obstructed=available+1e-5f<l.orbit_distance;
    if(initial || available<s.camera_distance) s.camera_distance=available;
    else s.camera_distance=std::min(available,std::lerp(s.camera_distance,available,response(l.boom_return_rate,dt)));
    s.camera.position=add(s.camera_focus,mul(forward,-s.camera_distance));
    if(!camera_sample_safe(s.camera.position,height,l)) {
        // Defensive against a nonstationary callback: do not report an unsafe camera pose.
        s.camera.position=s.camera_focus;
        s.camera_distance=0;
        s.camera_obstructed=true;
    }
    s.camera.yaw=s.orbit_yaw;
    s.camera.pitch=s.orbit_pitch;
    s.camera.fov_degrees=l.fov_degrees;
    return finite(s.camera.position);
}
} // namespace

bool initialize_third_person(ThirdPersonState& state,Vec3 spawn_feet,float yaw,
                             const TerrainHeight& height,const ThirdPersonLimits& l) {
    if(!std::isfinite(yaw)||!height||!valid_third_limits(l)) return false;
    const auto ground=step_terrain_motion(spawn_feet,{},0,height,l.terrain);
    if(!ground.grounded||ground.blocked) return false;
    ThirdPersonState s;
    s.feet=ground.feet;
    s.facing_yaw=s.orbit_yaw=s.target_yaw=wrapped_angle(yaw);
    s.orbit_pitch=s.target_pitch=std::clamp(-.30f,l.min_pitch,l.max_pitch);
    s.grounded=true;
    s.initialized=true;
    if(!update_orbit_camera(s,height,l,0,true)) return false;
    state=s;
    return true;
}

bool update_third_person(ThirdPersonState& state,const ThirdPersonInput& in,float dt,
                         const TerrainHeight& height,const ThirdPersonLimits& l) {
    if(!valid_third_state(state)||!height||!valid_third_limits(l)||!std::isfinite(dt)||dt<0 ||
       !std::isfinite(in.move_x)||!std::isfinite(in.move_y)||
       !std::isfinite(in.look_yaw)||!std::isfinite(in.look_pitch)) return false;
    ThirdPersonState s=state;
    dt=std::min({dt,l.terrain.max_dt,.25f});
    s.target_yaw=wrapped_angle(double(s.target_yaw)+std::clamp(in.look_yaw,-l.max_look_delta,l.max_look_delta));
    s.target_pitch=std::clamp(s.target_pitch+std::clamp(in.look_pitch,-l.max_look_delta,l.max_look_delta),l.min_pitch,l.max_pitch);
    const float orbit_response=response(l.orbit_rate,dt);
    s.orbit_yaw=blend_angle(s.orbit_yaw,s.target_yaw,orbit_response);
    s.orbit_pitch=std::clamp(std::lerp(s.orbit_pitch,s.target_pitch,orbit_response),l.min_pitch,l.max_pitch);
    const double input_length=std::hypot(double(in.move_x),double(in.move_y));
    const float inv=static_cast<float>(1.0/std::max(1.0,input_length));
    const float mx=in.move_x*inv, mz=in.move_y*inv;
    const float target_speed=in.run?l.run_speed:l.walk_speed;
    const float sn=std::sin(s.orbit_yaw),cs=std::cos(s.orbit_yaw);
    const Vec3 wanted{(cs*mx+sn*mz)*target_speed,0,(sn*mx-cs*mz)*target_speed};
    const float rate=input_length>0?l.acceleration:l.deceleration;
    const auto dx=double(wanted.x)-s.velocity.x,dz=double(wanted.z)-s.velocity.z;
    const auto difference=std::hypot(dx,dz);
    if(difference>0) {
        const double ratio=std::min(1.0,double(rate)*dt/difference);
        s.velocity={float(double(s.velocity.x)+dx*ratio),0,float(double(s.velocity.z)+dz*ratio)};
    } else s.velocity=wanted;
    const auto before=s.feet;
    const auto movement=step_terrain_motion(s.feet,s.velocity,dt,height,l.terrain);
    if(!movement.grounded) {
        state.grounded=false;state.blocked=true;state.speed=0;state.velocity={};
        return false;
    }
    s.feet=movement.feet;
    s.grounded=true;
    s.blocked=movement.blocked;
    const double actual_dx=double(s.feet.x)-before.x,actual_dz=double(s.feet.z)-before.z;
    const double travelled=std::hypot(actual_dx,actual_dz);
    s.speed=dt>0?float(std::min(double(l.run_speed),travelled/dt)):state.speed;
    if(dt>0 && movement.blocked) {
        // Do not accumulate velocity against a blocked edge; retain sliding motion.
        if(travelled>0) s.velocity={float(actual_dx/travelled*s.speed),0,float(actual_dz/travelled*s.speed)};
        else s.velocity={};
    }
    if(travelled>1e-7) {
        const float desired_facing=float(std::atan2(actual_dx,-actual_dz));
        s.facing_yaw=blend_angle(s.facing_yaw,desired_facing,response(l.facing_rate,dt));
    }
    const float target_run=l.run_speed>l.walk_speed?std::clamp((s.speed-l.walk_speed)/(l.run_speed-l.walk_speed),0.0f,1.0f):0.0f;
    s.run_weight=std::lerp(s.run_weight,target_run,response(12,dt));
    s.gait_weight=std::lerp(s.gait_weight,std::clamp(s.speed/l.walk_speed,0.0f,1.0f),response(14,dt));
    const float stride=std::lerp(l.walk_stride,l.run_stride,s.run_weight);
    s.gait_phase=float(std::fmod(double(s.gait_phase)+travelled/stride*tau,tau));
    if(!update_orbit_camera(s,height,l,dt,false)) return false;
    state=s;
    return true;
}

std::array<Transform,proxy_part_count> third_person_proxy_pose(const ThirdPersonState& s) {
    if(!valid_third_state(s)) throw std::invalid_argument("invalid technical avatar motion state");
    std::array<Transform,proxy_part_count> p{};
    auto part=[&](ProxyPart which)->Transform&{return p[static_cast<std::size_t>(which)];};
    constexpr float thigh=.43f,upper_arm=.30f;
    const float phase=s.gait_phase;
    const float weight=s.gait_weight,run=s.run_weight;
    const float left_swing=std::sin(phase),right_swing=-left_swing;
    // Slight root lift prevents an approximate sole passing below the sampled foot plane.
    const float bounce=weight*(.016f+.027f*run)*(1-std::cos(2*phase));
    const Transform root{{s.feet.x,s.feet.y+.90f+bounce,s.feet.z},heading_rotation(s.facing_yaw),1};
    const float lean=(.045f+.14f*run)*weight;
    part(ProxyPart::Torso)=compose_transform(root,{{},axis_x(-lean),1});
    part(ProxyPart::Head)=compose_transform(part(ProxyPart::Torso),{{0,.62f,0},axis_x(lean*.65f),1});
    auto arm=[&](ProxyPart upper,ProxyPart lower,float side,float leg_swing) {
        const float swing=-leg_swing*weight*(.34f+.38f*run);
        const float elbow=weight*(.22f+.63f*run+std::max(0.0f,-leg_swing)*.20f);
        const Quat shoulder=multiply(axis_x(swing),axis_z(side*.08f));
        part(upper)=compose_transform(part(ProxyPart::Torso),{{side*.26f,.48f,0},shoulder,1});
        part(lower)=compose_transform(part(upper),{{0,-upper_arm,0},axis_x(elbow),1});
    };
    arm(ProxyPart::LeftUpperArm,ProxyPart::LeftLowerArm,-1,left_swing);
    arm(ProxyPart::RightUpperArm,ProxyPart::RightLowerArm,1,right_swing);
    auto leg=[&](ProxyPart upper,ProxyPart lower,float side,float swing) {
        const float hip=swing*weight*(.44f+.49f*run);
        const float knee=-weight*(.10f+std::max(0.0f,-swing)*(.55f+.42f*run));
        part(upper)=compose_transform(root,{{side*.12f,0,0},axis_x(hip),1});
        part(lower)=compose_transform(part(upper),{{0,-thigh,0},axis_x(knee),1});
    };
    leg(ProxyPart::LeftThigh,ProxyPart::LeftShin,-1,left_swing);
    leg(ProxyPart::RightThigh,ProxyPart::RightShin,1,right_swing);
    return p;
}

bool build_third_person_proxy_mesh(const ThirdPersonState& s,std::span<const SceneFrame> parts,
                                  std::vector<Vertex>& vertices,std::vector<std::uint32_t>& indices) {
    vertices.clear();indices.clear();
    constexpr std::size_t max_vertices=100'000,max_indices=300'000;
    if(!valid_third_state(s)||parts.size()!=proxy_part_count)return false;
    std::size_t vertex_count=0,index_count=0;
    for(const auto& part:parts) {
        if(part.vertices.empty()||part.indices.empty()||part.indices.size()%3||!part.textures.empty()||
            part.vertices.size()>max_vertices-vertex_count||part.indices.size()>max_indices-index_count)
            return false;
        for(const auto& batch:part.batches) if(batch.texture_index!=-1)return false;
        for(const auto i:part.indices) if(i>=part.vertices.size())return false;
        for(const auto& v:part.vertices) {
            if(!finite(v.position)||!finite(v.color)||!finite(v.normal)||
               !std::isfinite(v.uv[0])||!std::isfinite(v.uv[1]) ||
               std::hypot(double(v.normal.x),double(v.normal.y),double(v.normal.z))==0)return false;
        }
        vertex_count+=part.vertices.size();index_count+=part.indices.size();
    }
    const auto pose=third_person_proxy_pose(s);
    vertices.reserve(vertex_count);indices.reserve(index_count);
    for(std::size_t i=0;i<parts.size();++i) {
        const auto base=static_cast<std::uint32_t>(vertices.size());
        const auto& t=pose[i];
        for(auto v:parts[i].vertices) {
            v.position=add(t.translation,rotate(t.rotation,mul(v.position,t.scale)));
            v.normal=rotate(t.rotation,v.normal);
            const double n=std::hypot(double(v.normal.x),double(v.normal.y),double(v.normal.z));
            if(!finite(v.position)||!finite(v.normal)||!std::isfinite(n)||n==0) {
                vertices.clear();indices.clear();return false;
            }
            v.normal={float(v.normal.x/n),float(v.normal.y/n),float(v.normal.z/n)};
            vertices.push_back(v);
        }
        for(const auto index:parts[i].indices)indices.push_back(base+index);
    }
    return true;
}

namespace {
struct FixtureWriter {
    std::vector<std::uint8_t> b;
    void byte(std::uint8_t x){b.push_back(x);}
    void u16(std::uint16_t x){byte(std::uint8_t(x>>8));byte(std::uint8_t(x));}
    void u32(std::uint32_t x){u16(std::uint16_t(x>>16));u16(std::uint16_t(x));}
    void u64(std::uint64_t x){u32(std::uint32_t(x>>32));u32(std::uint32_t(x));}
    void string(std::string_view s){u16(static_cast<std::uint16_t>(s.size()));b.insert(b.end(),s.begin(),s.end());}
    void identifier(std::uint16_t id){byte(1);u16(id);}
    void integer(std::int32_t x){byte(3);u32(std::bit_cast<std::uint32_t>(x));}
    void code(Op op){byte(static_cast<std::uint8_t>(op));}
};
}
std::vector<std::uint8_t> make_technical_pex_fixture() {
    // A standalone bounded integer sum loop. Not game content.
    constexpr std::array<std::string_view,9> names{
        "", "Technical", "Int", "Bool", "SumLoop", "Count", "Index", "Total", "Condition"};
    FixtureWriter f;
    f.u32(0xFA57C0DEu);f.byte(3);f.byte(2);f.u16(1);f.u64(0);
    f.string("Technical.psc");f.string("");f.string("");
    f.u16(static_cast<std::uint16_t>(names.size()));
    for(auto s:names) f.string(s);
    f.byte(1);f.u64(0);f.u16(1);
    f.u16(1);f.u16(0);f.u16(4);f.byte(0);f.u16(8);
    for(std::uint16_t line=1;line<=8;++line) f.u16(line);
    f.u16(0); // no user flags
    f.u16(1); // one object
    f.u16(1); // object name
    FixtureWriter o;
    o.u16(0);o.u16(0);o.u32(0);o.u16(0);
    o.u16(0);o.u16(0); // no object variables/properties
    o.u16(1);o.u16(0);o.u16(1);o.u16(4); // unnamed state, one function
    o.u16(2);o.u16(0);o.u32(0);o.byte(1); // int global function
    o.u16(1);o.u16(5);o.u16(2); // int Count
    o.u16(3);o.u16(6);o.u16(2);o.u16(7);o.u16(2);o.u16(8);o.u16(3);
    o.u16(8);
    o.code(Op::Assign);o.identifier(6);o.integer(0);
    o.code(Op::Assign);o.identifier(7);o.integer(0);
    o.code(Op::CmpLt);o.identifier(8);o.identifier(6);o.identifier(5);
    o.code(Op::JumpFalse);o.identifier(8);o.integer(4);
    o.code(Op::IAdd);o.identifier(7);o.identifier(7);o.identifier(6);
    o.code(Op::IAdd);o.identifier(6);o.identifier(6);o.integer(1);
    o.code(Op::Jump);o.integer(-4);
    o.code(Op::Return);o.identifier(7);
    f.u32(static_cast<std::uint32_t>(o.b.size()+4));f.b.insert(f.b.end(),o.b.begin(),o.b.end());
    return f.b;
}
bool technical_self_test(std::string* detail) {
    try {
        auto fixture=make_technical_pex_fixture();
        auto script=parse_pex(fixture);
        auto fn=find_function(script,"technical","","sumloop");
        if(!fn) throw std::runtime_error("generated function missing");
        const std::array<Value,1> args{Value(std::int32_t{10})};
        auto result=execute(script,*fn,args);
        if(!result.ok()||std::get_if<std::int32_t>(&result.value)==nullptr ||
           std::get<std::int32_t>(result.value)!=45)
            throw std::runtime_error("generated PEX integer loop failed: "+result.detail);
        bool truncated=false;
        try {auto view=std::span<const std::uint8_t>(fixture).first(fixture.size()-1);
            (void)parse_pex(view);}
        catch(const ParseError&) {truncated=true;}
        if(!truncated) throw std::runtime_error("truncated PEX was accepted");
        std::array<std::int32_t,2> parents{-1,0};
        std::array<Transform,2> poses{Transform{{1,0,0},{},1},Transform{{2,0,0},{},1}};
        if(evaluate_skeleton(parents,poses).at(1).translation.x!=3)
            throw std::runtime_error("skeleton transform failed");
        auto hit=raycast_aabb({0,0,0},{2,0,0},{{3,-1,-1},{4,1,1}},8);
        if(!hit||hit->distance!=3) throw std::runtime_error("ray/AABB fixture failed");
        auto walk=step_terrain_motion({0,0,0},{2,0,0},0.25f,
            [](Vec3 p)->std::optional<float>{return .5f*p.x;});
        if(!walk.grounded||walk.blocked||!walk.moved||std::abs(walk.feet.x-.5f)>1e-4f ||
            std::abs(walk.feet.y-.4f)>1e-4f)
            throw std::runtime_error("terrain ground-follow fixture failed");
        if(detail)*detail="Skyrim big-endian PEX 3.2 parsed; 8-op loop returned 45, malformed file rejected; skeleton, ray/AABB and ground-follow checks passed (synthetic only)";
        return true;
    } catch(const std::exception& e) {
        if(detail) *detail=e.what();
        return false;
    }
}
} // namespace sky::runtime
