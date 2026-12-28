#include "sky/assets.hpp"

#include <algorithm>
#include <bit>
#include <cmath>
#include <iostream>
#include <limits>
#include <random>
#include <stdexcept>
#include <string>
#include <vector>

using namespace sky::assets;
namespace {
int tests=0;
void check(bool value,const char* why){if(!value)throw std::runtime_error(why);}
template<class F> void test(const char* label,F&& f) {
    try{f();++tests;std::cout<<"PASS "<<label<<"\n";}
    catch(const std::exception& e){throw std::runtime_error(std::string(label)+": "+e.what());}
}
template<class F> void rejects(F&& f) {
    try{f();}catch(const std::runtime_error&){return;}
    throw std::runtime_error("malformed fixture was accepted");
}
using B=std::vector<std::uint8_t>;
void set32(B& b,std::size_t p,std::uint32_t x){
    check(p<=b.size() && b.size()-p>=4,"fixture patch bounds");
    for(unsigned i=0;i<4;++i)b[p+i]=std::uint8_t(x>>(8*i));
}
void set16(B& b,std::size_t p,std::uint16_t x){
    check(p<=b.size() && b.size()-p>=2,"fixture patch bounds");
    b[p]=std::uint8_t(x);b[p+1]=std::uint8_t(x>>8);
}
void setf(B& b,std::size_t p,float x){set32(b,p,std::bit_cast<std::uint32_t>(x));}
void append32(B& b,std::uint32_t x) {
    for(unsigned i=0;i<4;++i)b.push_back(std::uint8_t(x>>(8*i)));
}
void append16(B& b,std::uint16_t x){b.push_back(std::uint8_t(x));b.push_back(std::uint8_t(x>>8));}
void append_string(B& b,std::string_view s){append32(b,std::uint32_t(s.size()));b.insert(b.end(),s.begin(),s.end());}
std::vector<std::pair<std::string,B>> obl_blocks(const B& bytes) {
    auto h=parse_nif_header(bytes);std::vector<std::pair<std::string,B>> out;
    for(auto& block:h.blocks)out.emplace_back(h.block_types[block.type_index],B(bytes.begin()+static_cast<std::ptrdiff_t>(block.offset),bytes.begin()+static_cast<std::ptrdiff_t>(block.offset+block.size)));
    return out;
}
B obl_container(const std::vector<std::pair<std::string,B>>& blocks) {
    constexpr std::string_view line="Gamebryo File Format, Version 20.0.0.5\n";
    B b(line.begin(),line.end());append32(b,0x14000005);b.push_back(1);append32(b,11);
    append32(b,std::uint32_t(blocks.size()));append32(b,11);for(int i=0;i<3;++i){b.push_back(1);b.push_back(0);}
    append16(b,std::uint16_t(blocks.size()));for(auto& block:blocks)append_string(b,block.first);
    for(std::size_t i=0;i<blocks.size();++i)append16(b,std::uint16_t(i));
    append32(b,0);
    for(auto& block:blocks)b.insert(b.end(),block.second.begin(),block.second.end());
    append32(b,1);append32(b,0);return b;
}
std::uint32_t fcc(const char* s) {
    return std::uint32_t(std::uint8_t(s[0])) |
        (std::uint32_t(std::uint8_t(s[1]))<<8) |
        (std::uint32_t(std::uint8_t(s[2]))<<16) |
        (std::uint32_t(std::uint8_t(s[3]))<<24);
}
B legacy_dds(std::uint32_t w,std::uint32_t h,std::uint32_t mips,const char* code,B payload) {
    auto b=make_test_dds();b.resize(128);
    set32(b,12,h);set32(b,16,w);set32(b,28,mips);
    set32(b,84,fcc(code));
    b.insert(b.end(),payload.begin(),payload.end()); return b;
}
B dx10_dds(std::uint32_t w,std::uint32_t h,std::uint32_t mips,
           std::uint32_t fmt,std::uint32_t arrays,bool cube,B payload) {
    auto b=legacy_dds(w,h,mips,"DX10",{});
    append32(b,fmt);append32(b,3);append32(b,cube?4:0);append32(b,arrays);append32(b,1);
    b.insert(b.end(),payload.begin(),payload.end());return b;
}
bool near(float a,float b){return std::abs(a-b)<0.001f;}
void check_pixel(const B& rgba,std::size_t pixel,std::array<std::uint8_t,4> expected){
    check(pixel*4+4<=rgba.size(),"RGBA sample outside result");
    for(size_t c=0;c<4;++c)check(rgba[pixel*4+c]==expected[c],"unexpected RGBA color");
}
std::size_t header_line_end(const B& b) {
    return std::size_t(std::find(b.begin(),b.end(),'\n')-b.begin())+1;
}
std::pair<sky::Vec3,sky::Vec3> technical_bounds(const sky::SceneFrame& f) {
    check(!f.vertices.empty(),"technical fixture has no vertices");
    sky::Vec3 lo=f.vertices.front().position,hi=lo;
    for(const auto& v:f.vertices) {
        lo={std::min(lo.x,v.position.x),std::min(lo.y,v.position.y),std::min(lo.z,v.position.z)};
        hi={std::max(hi.x,v.position.x),std::max(hi.y,v.position.y),std::max(hi.z,v.position.z)};
        check(near(std::hypot(v.normal.x,v.normal.y,v.normal.z),1.f),"technical fixture unit normal");
        check(v.color.x>=0&&v.color.x<=1&&v.color.y>=0&&v.color.y<=1&&v.color.z>=0&&v.color.z<=1,"technical fixture RGB range");
    }
    check(!f.indices.empty()&&f.indices.size()%3==0,"technical fixture triangle list");
    for(auto i:f.indices)check(i<f.vertices.size(),"technical fixture index range");
    for(std::size_t i=0;i<f.indices.size();i+=3) {
        const auto a=f.vertices[f.indices[i]].position,b=f.vertices[f.indices[i+1]].position,c=f.vertices[f.indices[i+2]].position;
        const sky::Vec3 u{b.x-a.x,b.y-a.y,b.z-a.z},v{c.x-a.x,c.y-a.y,c.z-a.z};
        check(std::hypot(u.y*v.z-u.z*v.y,u.z*v.x-u.x*v.z,u.x*v.y-u.y*v.x)>0,"technical fixture contains degenerate triangle");
    }
    check(f.textures.empty()&&f.batches.size()==1&&f.batches[0].first_index==0&&f.batches[0].index_count==f.indices.size()&&f.batches[0].texture_index==-1,"technical fixture one untextured batch");
    return {lo,hi};
}
}
int main(){
 try{
    test("TES IV authentic sequential 20.0.0.5/11 triangle and strip formats",[]{
        for(bool strips:{false,true}){
            auto b=make_oblivion_test_nif(strips);auto d=parse_nif(b);const auto& h=d.header;
            check(h.version==0x14000005&&h.user_version==11&&h.bs_version==11&&h.endian==1&&!h.has_serialized_block_sizes&&h.strings.empty(),"Oblivion header version/table");
            check(h.blocks.size()==5&&h.roots==std::vector<std::int32_t>{0}&&h.blocks.front().offset==h.payload_offset&&h.blocks.back().offset+h.blocks.back().size==h.footer_offset,"computed sequential block offsets");
            for(std::size_t i=1;i<h.blocks.size();++i)check(h.blocks[i-1].offset+h.blocks[i-1].size==h.blocks[i].offset,"contiguous blocks");
            check(parse_nif_header(b).footer_offset==h.footer_offset&&d.meshes.size()==1&&d.diagnostics.empty(),"strict header/full parser agreement");
            const auto& m=d.meshes.front();check(m.data_block==2&&m.world_transform_valid&&m.has_normals&&m.has_uv&&m.has_colors&&!m.has_skin,"static legacy mesh attributes");
            check(m.vertices.size()==(strips?4u:3u)&&m.indices==(strips?std::vector<std::uint32_t>{0,1,2,2,1,3}:std::vector<std::uint32_t>{0,1,2}),"alternating strip winding or triangle list");
            check(m.legacy_base_uv_set==0&&!m.legacy_base_transform&&normalised_diffuse_texture_path(m)=="textures/technical_fixture.dds","NiTexturingProperty base -> external NiSourceTexture");
            auto tex=make_test_dds();auto td=parse_dds(tex);sky::SceneFrame f;f.textures.push_back({td.width,td.height,decode_dds_rgba8(tex,td),true});
            append_nif_mesh(m,f,1,0);check(f.batches[0].texture_index==0&&near(f.vertices[2].position.y,2)&&near(f.vertices[2].normal.z,1)&&f.vertices[2].uv[1]==1,"TES IV decoded geometry/normal/UV/DDS batch");
            set32(b,header_line_end(b)+5,10);check(parse_nif(b).header.user_version==10,"alternate TES IV user version 10");
        }
    });
    test("TES IV sequential parser fails closed for every truncated prefix and unknown block",[]{
        for(bool strips:{false,true}){auto b=make_oblivion_test_nif(strips);
            for(std::size_t i=0;i<b.size();++i)rejects([&]{(void)parse_nif(Bytes(b.data(),i));});
            const auto p=header_line_end(b);auto x=b;set32(x,p,0x14000004);rejects([&]{(void)parse_nif(x);});
            x=b;set32(x,p+5,12);rejects([&]{(void)parse_nif(x);});x=b;set32(x,p+13,83);rejects([&]{(void)parse_nif(x);});
            x=b;x.push_back(0);rejects([&]{(void)parse_nif(x);});
            auto blocks=obl_blocks(b);blocks[0].first="MysteryBlock";auto unknown=obl_container(blocks);
            try{(void)parse_nif(unknown);throw std::logic_error("unexpected acceptance");}catch(const std::runtime_error& e){check(std::string(e.what()).find("MysteryBlock")!=std::string::npos,"exact unknown unsized block diagnostic");}
        }
    });
    test("TES IV inherited base material and conservative UV/texture resolution",[]{
        auto b=make_oblivion_test_nif();auto blocks=obl_blocks(b);
        const auto shape_name=std::string_view("Oblivion Technical Shape").size(),root_name=std::string_view("Oblivion Technical Root").size();
        // Move shape-local NiTexturingProperty reference to the parent NiNode.
        const auto shape_count=shape_name+4+8+2+12+36+4;
        const auto root_count=root_name+4+8+2+12+36+4;
        set32(blocks[1].second,shape_count,0);blocks[1].second.erase(blocks[1].second.begin()+std::ptrdiff_t(shape_count+4),blocks[1].second.begin()+std::ptrdiff_t(shape_count+8));
        set32(blocks[0].second,root_count,1);blocks[0].second.insert(blocks[0].second.begin()+std::ptrdiff_t(root_count+4),{3,0,0,0});
        auto d=parse_nif(obl_container(blocks));check(normalised_diffuse_texture_path(d.meshes.front())=="textures/technical_fixture.dds","inherited base texture property");
        auto original=blocks;const auto uv_offset=4+std::string_view("Legacy Base Texture").size()+8+4+4+1+4+4+4;
        set32(blocks[3].second,uv_offset,1);d=parse_nif(obl_container(blocks));check(d.meshes.front().legacy_base_uv_set==1&&!normalised_diffuse_texture_path(d.meshes.front())&&!d.diagnostics.empty(),"secondary UV set not silently misbound");
        blocks=original;blocks[3].second[uv_offset+4]=1;
        // UV transform has 5 floats + transform method uint + 2 floats.
        blocks[3].second.insert(blocks[3].second.begin()+std::ptrdiff_t(uv_offset+5),32,0);
        d=parse_nif(obl_container(blocks));check(d.meshes.front().legacy_base_transform&&!normalised_diffuse_texture_path(d.meshes.front()),"unapplied texture transform not silently ignored");
        blocks=original;const auto source_kind=4+std::string_view("Legacy External DDS").size()+8;blocks[4].second[source_kind]=0;
        d=parse_nif(obl_container(blocks));check(d.meshes.front().texture_paths.empty()&&!normalised_diffuse_texture_path(d.meshes.front()),"embedded texture not used as external fallback");
    });
    test("TES IV normal/position hierarchy, malformed strip and graph indices, bounded limits",[]{
        auto b=make_oblivion_test_nif(true);auto h=parse_nif_header(b);const auto root=h.blocks[0];
        const auto translation=root.offset+4+std::string_view("Oblivion Technical Root").size()+8+2;
        setf(b,translation,7.f);setf(b,translation+4,8.f);setf(b,translation+8,9.f);
        auto d=parse_nif(b);sky::SceneFrame f;append_nif_mesh(d.meshes.front(),f);const auto p=f.vertices.front().position;
        check(near(p.x,6)&&near(p.y,9)&&near(p.z,-8)&&near(f.vertices.front().normal.z,1),"Oblivion root transform");
        auto x=b;const auto data=h.blocks[2];set16(x,data.offset+data.size-2,99);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,root.offset+root.size-8,0);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,h.footer_offset+4,0xffffffff);rejects([&]{(void)parse_nif(x);});
        Limits l;l.max_vertices=3;rejects([&]{(void)parse_nif(b,l);});l=Limits{};l.max_indices=5;rejects([&]{(void)parse_nif(b,l);});
        l=Limits{};l.max_blocks=4;rejects([&]{(void)parse_nif(b,l);});l=Limits{};l.max_graph_depth=1;rejects([&]{(void)parse_nif(b,l);});
    });
    test("TES IV documented ignored property/extras and static collision block sizes",[]{
        auto blocks=obl_blocks(make_oblivion_test_nif());B material;
        append_string(material,"technical material");append32(material,0);append32(material,0xffffffff);
        for(int i=0;i<14;++i)append32(material,std::bit_cast<std::uint32_t>(1.f));
        blocks.emplace_back("NiMaterialProperty",material);
        B binary;append_string(binary,"technical tangent payload");append32(binary,5);binary.insert(binary.end(),{1,2,3,4,5});blocks.emplace_back("NiBinaryExtraData",binary);
        B flags;append_string(flags,"BSX");append32(flags,0);blocks.emplace_back("BSXFlags",flags);
        B collision;append32(collision,0);append16(collision,1);append32(collision,9);blocks.emplace_back("bhkCollisionObject",collision);
        B rigid;append32(rigid,10);rigid.resize(228,0);append32(rigid,0);append32(rigid,0);blocks.emplace_back("bhkRigidBody",rigid);
        B box(32,0);blocks.emplace_back("bhkBoxShape",box);
        auto b=obl_container(blocks);auto d=parse_nif(b);
        check(d.meshes.size()==1&&d.meshes.front().world_transform_valid&&d.header.blocks.size()==11&&d.diagnostics.size()==3,"ignored collision blocks preserved real geometry");
        for(std::size_t i=0;i<blocks.size();++i)check(d.header.blocks[i].size==blocks[i].second.size(),"sequential layout exact byte count");
        blocks.back().second.pop_back();rejects([&]{(void)parse_nif(obl_container(blocks));});
    });
    test("TES IV 2000 deterministic bounded sequential mutation probes",[]{
        std::mt19937 rng(0x0b11);auto a=make_oblivion_test_nif(),b=make_oblivion_test_nif(true);
        Limits lim;lim.max_file_bytes=1<<20;lim.max_blocks=128;lim.max_strings=128;lim.max_string_bytes=4096;
        lim.max_total_string_bytes=65536;lim.max_graph_edges=256;lim.max_vertices=256;lim.max_indices=768;lim.max_texture_slots=64;
        for(unsigned i=0;i<2000;++i){B x=i%2?a:b;for(unsigned j=0,count=1+unsigned(rng()%4);j<count;++j)x[rng()%x.size()]^=std::uint8_t(1u<<(rng()%8));
            try{auto d=parse_nif(x,lim);for(auto& mesh:d.meshes)if(mesh.world_transform_valid&&!mesh.has_skin){sky::SceneFrame frame;append_nif_mesh(mesh,frame);}}
            catch(const std::runtime_error&){}
        }
    });
    test("Skyrim LE header/block offsets and decoded static NiTriShape",[]{
        const auto b=make_test_nif(false);const auto h=parse_nif_header(b);const auto d=parse_nif(b);
        check(h.version==0x14020007 && h.bs_version==83 && h.user_version==12 && h.endian==1,"LE version");
        check(h.blocks.size()==5 && h.roots==std::vector<std::int32_t>{0},"LE block/root table");
        check(h.block_types[h.blocks[2].type_index]=="NiTriShapeData","LE data block");
        check(h.blocks[0].offset==h.payload_offset && h.blocks.back().offset+h.blocks.back().size==h.footer_offset,"LE block bounds");
        check(d.diagnostics.empty() && d.meshes.size()==1,"LE shape count");
        const auto& m=d.meshes[0];
        check(m.source_block==1 && m.data_block==2 && m.vertices.size()==3 && m.indices==std::vector<std::uint32_t>{0,1,2},"LE decoded mesh");
        check(m.world_transform_valid && !m.has_skin && m.has_normals && m.has_uv && m.has_colors,"LE vertex properties");
        check(m.name=="Technical Triangle" && m.texture_paths.size()==2 && m.texture_paths[0]=="textures/technical_fixture.dds","LE texture reference");
        check(near(m.vertices[1].uv[0],1) && near(m.vertices[2].position.z,2),"LE UV/position");
    });
    test("Skyrim SSE inline BSTriShape descriptor and frame conversion",[]{
        auto b=make_test_nif();auto d=parse_nif(b);const auto& m=d.meshes.at(0);
        check(d.header.bs_version==100 && d.header.blocks.size()==4 && d.diagnostics.empty(),"SSE version/table");
        check(!m.data_block && m.indices.size()==3 && m.vertices.size()==3,"SSE inline geometry");
        check(m.has_normals && m.has_uv && m.has_colors && !m.has_skin && m.world_transform_valid,"SSE vertex props");
        check(near(m.vertices[1].uv[0],1) && near(m.vertices[2].uv[1],1),"SSE half UV");
        check(near(m.vertices[0].normal.y,-1) && near(m.vertices[0].color[0],1),"SSE normal/color");
        sky::SceneFrame frame;frame.vertices.push_back({{0,0,0},{1,1,1}});
        append_nif_mesh(m,frame);
        check(frame.vertices.size()==4 && frame.indices==std::vector<std::uint32_t>{1,2,3},"frame index rebasing");
        check(near(frame.vertices[3].position.y,2) && near(frame.vertices[3].position.z,0),"axis conversion");
    });
    test("NIF hierarchy composition translation/scale and explicit metre conversion",[]{
        auto b=make_test_nif();auto h=parse_nif_header(b);
        const auto root=h.blocks[0].offset,shape=h.blocks[1].offset;
        setf(b,root+16,10);setf(b,root+20,20);setf(b,root+24,30);setf(b,root+64,2);
        setf(b,shape+16,1);setf(b,shape+20,2);setf(b,shape+24,3);
        auto d=parse_nif(b);sky::SceneFrame frame;
        append_nif_mesh(d.meshes.at(0),frame,2);
        const auto p=frame.vertices.at(0).position;
        check(near(p.x,5) && near(p.y,18) && near(p.z,-12),"root/shape transform");
    });
    test("NIF unknown root exposes raw mesh but forbids unresolved append",[]{
        auto b=make_test_nif();auto it=std::search(b.begin(),b.end(),"NiNode","NiNode"+6);
        check(it!=b.end(),"node name fixture");
        *it='X';*(it+1)='X';
        auto d=parse_nif(b);check(d.meshes.size()==1&&!d.meshes[0].world_transform_valid&&!d.diagnostics.empty(),"unknown root diagnostics");
        sky::SceneFrame frame;rejects([&]{append_nif_mesh(d.meshes[0],frame);});
        check(frame.vertices.empty(),"append failed without mutation");
    });
    test("NIF all truncated prefixes rejected (LE and SSE)",[]{
        for(bool sse:{false,true}){
            const auto b=make_test_nif(sse);
            for(std::size_t i=0;i<b.size();++i)
                rejects([&]{(void)parse_nif(Bytes(b.data(),i));});
        }
    });
    test("NIF magic, binary version, endian, and stream mismatches",[]{
        auto b=make_test_nif();const auto p=header_line_end(b);
        auto x=b;x[0]='X';rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,p,0x14020005);rejects([&]{(void)parse_nif(x);});
        x=b;x[p+4]=0;rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,p+5,11);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,p+13,130);rejects([&]{(void)parse_nif(x);});
    });
    test("NIF invalid type index, oversized block/string tables, and trailing data",[]{
        auto b=make_test_nif();const auto h=parse_nif_header(b);
        // stream 100 fixture has three 2-byte empty export strings
        const auto p=header_line_end(b);
        std::size_t types=p+17+6+2;
        for(const auto& type:h.block_types)types+=4+type.size();
        auto x=b;set16(x,types,0xffff);rejects([&]{(void)parse_nif_header(x);});
        x=b;set32(x,p+9,0xffffffffu);rejects([&]{(void)parse_nif_header(x);});
        const auto sizes=types+h.blocks.size()*2;
        x=b;set32(x,sizes,0xffffffffu);rejects([&]{(void)parse_nif_header(x);});
        x=b;set32(x,sizes+h.blocks.size()*4,0xffffffffu);rejects([&]{(void)parse_nif_header(x);});
        x=b;x.push_back(0);rejects([&]{(void)parse_nif_header(x);});
    });
    test("NIF bad graph reference, cycles and bad root rejected",[]{
        auto b=make_test_nif();auto h=parse_nif_header(b);
        auto x=b;set32(x,h.blocks[0].offset+76,0);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,h.blocks[0].offset+76,999999);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,h.footer_offset+4,0xffffffff);rejects([&]{(void)parse_nif(x);});
    });
    test("NIF triangle index and finite-coordinate validation",[]{
        auto b=make_test_nif();auto h=parse_nif_header(b);auto& shape=h.blocks[1];
        auto x=b;set16(x,shape.offset+shape.size-10,3);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,shape.offset+116,0x7f800000);rejects([&]{(void)parse_nif(x);});
        x=b;set32(x,shape.offset+112,0xFFFFFFF);rejects([&]{(void)parse_nif(x);});
    });
    test("NIF unknown vertex attributes are explicitly diagnosed, not misread",[]{
        auto b=make_test_nif();auto h=parse_nif_header(b);const auto desc=h.blocks[1].offset+100;
        // Set the unsupported UV2 attribute at bit 46.
        b[desc+5]|=0x40;
        const auto d=parse_nif(b);
        check(d.meshes.empty()&&!d.diagnostics.empty(),"unsupported attribute skipped");
    });
    test("NIF skinned geometry not advertised as static rendering",[]{
        auto b=make_test_nif();auto h=parse_nif_header(b);
        // Non-null skin reference is enough to mark this as non-static.
        set32(b,h.blocks[1].offset+88,2);
        auto d=parse_nif(b);
        check(d.meshes.size()==1&&d.meshes[0].has_skin,"skin marked");
        sky::SceneFrame frame;
        rejects([&]{append_nif_mesh(d.meshes[0],frame);});
    });
    test("NIF configurable allocation and graph limits",[]{
        const auto b=make_test_nif();
        Limits lim;lim.max_blocks=3;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_vertices=2;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_indices=2;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_meshes=0;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_graph_edges=0;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_graph_depth=1;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_texture_slots=1;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_total_string_bytes=1;rejects([&]{(void)parse_nif(b,lim);});
        lim=Limits{};lim.max_file_bytes=b.size()-1;rejects([&]{(void)parse_nif(b,lim);});
    });
    test("NIF relative texture lookup path sanitization",[]{
        check(normalise_texture_path("Textures\\Architecture\\Test.DDS")=="textures/architecture/test.dds","safe path normalized");
        for(const char* bad:{"../test.dds","textures/../outside.dds","/textures/a.dds","C:\\textures\\a.dds",
              "textures//a.dds","textures/a.png","Textures\\..\\a.dds","textures/a./a.dds","textures/a:/x.dds"})
              check(!normalise_texture_path(bad),"unsafe texture path accepted");
    });
    test("M2 NIF UV, normalized world-space normals, and RGB from both streams",[]{
        for(bool sse:{false,true}) {
            auto d=parse_nif(make_test_nif(sse));const auto& m=d.meshes.at(0);
            sky::SceneFrame frame;append_nif_mesh(m,frame);
            check(frame.vertices.size()==3&&frame.indices.size()==3,"M2 geometry");
            check(frame.batches.size()==1&&frame.batches[0].index_count==3&&
                frame.batches[0].first_index==0&&frame.batches[0].texture_index==-1,"untextured batch");
            for(std::size_t i=0;i<3;++i) {
                const auto& src=m.vertices[i];const auto& v=frame.vertices[i];
                check(v.uv==src.uv,"source UV unchanged");
                check(near(v.color.x,src.color[0])&&near(v.color.y,src.color[1])&&near(v.color.z,src.color[2]),"source RGB unchanged");
                check(std::abs(v.normal.x)<.005f&&std::abs(v.normal.y)<.005f&&v.normal.z>.999f,"axis conversion normal");
                check(near(std::hypot(v.normal.x,v.normal.y,v.normal.z),1),"unit normal");
            }
        }
    });
    test("M2 normal matrix rotates hierarchy and ignores translation/unit magnitudes",[]{
        auto b=make_test_nif(false);const auto h=parse_nif_header(b);const auto root=h.blocks[0].offset;
        // Native +90 degree Z rotation serialized column-major.
        std::array<float,9> matrix{0,1,0,-1,0,0,0,0,1};
        for(std::size_t i=0;i<9;++i)setf(b,root+28+i*4,matrix[i]);
        setf(b,root+64,2);setf(b,root+16,53);setf(b,root+20,-68);setf(b,root+24,7);
        auto d=parse_nif(b);sky::SceneFrame f;append_nif_mesh(d.meshes.at(0),f,10);
        for(auto& v:f.vertices)check(near(v.normal.x,1)&&near(v.normal.y,0)&&near(v.normal.z,0),"hierarchy rotation normal");
        const auto p=f.vertices.front().position;
        check(near(p.x,5.3f)&&near(p.y,.7f)&&near(p.z,7.f),"position independently transformed");
        auto m=d.meshes.front();m.world_transform.rotation={2,0,0,0,3,0,0,0,4};
        m.vertices[0].normal={1,1,0};sky::SceneFrame deformed;
        append_nif_mesh(m,deformed);
        const auto n=deformed.vertices[0].normal; // inverse transpose: (1/2,1/3,0), then Y-up
        check(near(n.x,3.f/std::sqrt(13.f))&&near(n.z,-2.f/std::sqrt(13.f))&&near(n.y,0),"inverse-transpose not linear normal transform");
    });
    test("M2 mirrored transform changes winding and normal consistently",[]{
        auto d=parse_nif(make_test_nif(false));auto m=d.meshes.front();
        m.world_transform.scale=-1;sky::SceneFrame f;append_nif_mesh(m,f);
        check(f.indices==std::vector<std::uint32_t>{0,2,1},"negative scale winding");
        check(near(f.vertices[0].normal.z,-1),"negative scale normal");
        m.world_transform.scale=1;m.world_transform.rotation={-1,0,0,0,1,0,0,0,1};f={};append_nif_mesh(m,f);
        check(f.indices==std::vector<std::uint32_t>{0,2,1}&&near(f.vertices[0].normal.z,1),"reflected matrix winding and normal");
        m.world_transform.scale=0;sky::SceneFrame rejected;
        rejects([&]{append_nif_mesh(m,rejected);});
        check(rejected.vertices.empty()&&rejected.batches.empty(),"singular transform failed atomically");
    });
    test("M2 missing normal fallback uses geometry and does not invent UVs",[]{
        auto d=parse_nif(make_test_nif(false));auto m=d.meshes.front();
        m.has_normals=false;m.has_uv=false;sky::SceneFrame f;append_nif_mesh(m,f);
        for(auto& v:f.vertices)check(near(v.normal.z,1)&&v.normal.x==0&&v.normal.y==0&&v.uv==std::array<float,2>{0,0},"derived normal/missing UV");
        m.vertices[1].position=m.vertices[0].position;f={};append_nif_mesh(m,f);
        for(auto& v:f.vertices)check(v.normal.x==0&&v.normal.y==0&&v.normal.z==0,"degenerate triangle keeps zero normal");
    });
    test("M2 diffuse slot metadata is explicit and never guessed",[]{
        auto m=parse_nif(make_test_nif()).meshes.front();
        check(m.lighting_shader_type==0&&m.shader_uv_offset==std::array<float,2>{0,0}&&m.shader_uv_scale==std::array<float,2>{1,1},"shader prefix metadata");
        check(normalised_diffuse_texture_path(m)=="textures/technical_fixture.dds","diffuse slot 0");
        m.texture_paths[0]="Textures\\Test.DDS";
        check(normalised_diffuse_texture_path(m)=="textures/test.dds","case/slash normalization");
        m.texture_paths[0]="../fake.dds";m.texture_paths[1]="textures/normal.dds";
        check(!normalised_diffuse_texture_path(m),"unsafe slot does not fall back");
        m.texture_paths[0]="";check(!normalised_diffuse_texture_path(m),"missing slot does not fall back");
        m.lighting_shader_type.reset();m.texture_paths[0]="textures/test.dds";
        check(!normalised_diffuse_texture_path(m),"unidentified shader does not fabricate diffuse");
    });
    test("M2 batch linkage from NIF diffuse metadata and decoded DDS pixels",[]{
        auto m=parse_nif(make_test_nif()).meshes.front();const auto b=make_technical_texture_dds();
        auto d=parse_dds(b);auto rgba=decode_dds_rgba8(b,d);
        sky::SceneFrame f;
        f.vertices.resize(3);f.indices={0,1,2}; // pre-existing legacy geometry
        f.textures.push_back({d.width,d.height,std::move(rgba),d.srgb});
        append_nif_mesh(m,f,1,0);append_nif_mesh(m,f);
        check(f.indices==std::vector<std::uint32_t>{0,1,2,3,4,5,6,7,8},"all mesh indices rebased");
        check(f.batches.size()==3,"one batch per primitive and legacy prefix");
        for(std::size_t i=0;i<3;++i)check(f.batches[i].first_index==i*3&&f.batches[i].index_count==3&&f.batches[i].texture_index==(i==1?0:-1),"exact per-mesh texture batch ranges");
        auto missing=f;missing.textures.clear();rejects([&]{append_nif_mesh(m,missing,1,0);});
        auto bad=f;bad.batches.back().first_index=1;rejects([&]{append_nif_mesh(m,bad);});
        bad=f;bad.batches.pop_back();rejects([&]{append_nif_mesh(m,bad);});
        m.has_uv=false;rejects([&]{append_nif_mesh(m,f,1,0);});
        check(f.vertices.size()==9&&f.indices.size()==9&&f.batches.size()==3,"failed appends do not change logical contents");
    });
    test("M2 256x256 diagnostic DDS and explicit caller-owned RGBA8 round trip",[]{
        auto b=make_technical_texture_dds();auto d=parse_dds(b);auto p=decode_dds_rgba8(b,d);
        check(d.dx10_header&&d.srgb&&d.dxgi_format==29&&d.format==DdsFormat::rgba8&&d.width==256&&d.height==256&&d.data_offset==148&&d.data_end==b.size(),"RGBA UV fixture header");
        check(p.size()==256*256*4,"RGBA UV fixture size");
        check_pixel(p,0,{0,0,48,255});check_pixel(p,32,{32,0,208,255});
        check_pixel(p,255*256+255,{255,255,48,255});
        const B pixels{1,2,3,4,255,127,11,0,8,7,6,5,99,10,20,30};
        b=make_rgba8_dds(2,2,pixels,false);d=parse_dds(b);
        check(!d.srgb&&d.dxgi_format==28&&decode_dds_rgba8(b,d)==pixels,"linear authored RGBA8 byte round trip");
        rejects([&]{(void)make_rgba8_dds(1,1,pixels);});
        rejects([&]{(void)make_rgba8_dds(0,4,pixels);});
        Limits lim;lim.max_decoded_bytes=15;rejects([&]{(void)make_rgba8_dds(2,2,pixels,false,lim);});
    });
    test("M3 placed-object NIF fixtures deterministic and grounded, bounded actual meshes",[]{
        constexpr std::array kinds{TechnicalMesh::boulder,TechnicalMesh::conifer,TechnicalMesh::shrub};
        constexpr std::array<std::size_t,3> verts{82,430,168},triangles{160,840,320};
        constexpr std::array<float,3> heights{1.19f,6.45f,.77f};
        for(std::size_t i=0;i<kinds.size();++i) {
            const auto bytes=make_technical_mesh_nif(kinds[i]);
            check(bytes==make_technical_mesh_nif(kinds[i]),"non-deterministic NIF generation");
            auto d=parse_nif(bytes);
            check(d.header.bs_version==11&&d.header.version==0x14000005&&d.header.blocks.size()==3&&d.meshes.size()==1&&d.diagnostics.empty(),"technical TES IV NIF metadata");
            auto& m=d.meshes.front();
            check(m.world_transform_valid&&!m.has_skin&&m.has_normals&&m.has_colors&&!m.has_uv&&!normalised_diffuse_texture_path(m),"technical vertex layout/source metadata");
            sky::SceneFrame f;append_nif_mesh(m,f,technical_mesh_units_per_meter);
            auto [lo,hi]=technical_bounds(f);
            check(f.vertices.size()==verts[i]&&f.indices.size()==triangles[i]*3,"placed fixture exact counts");
            check(near(lo.y,0)&&near(hi.y,heights[i])&&lo.x<0&&hi.x>0&&lo.z<0&&hi.z>0,"ground-relative physical bounds");
        }
        rejects([]{(void)make_technical_mesh_nif(static_cast<TechnicalMesh>(999));});
    });
    test("M3 articulated technical avatar part geometry in exact pivot-local order",[]{
        const auto parts=make_technical_avatar_parts();
        constexpr std::array<float,10> ymin{0,0,-.325f,-.342f,-.325f,-.342f,-.453f,-.47f,-.453f,-.47f};
        constexpr std::array<float,10> ymax{.62f,.31f,.037f,.029f,.037f,.029f,.025f,.026f,.025f,.026f};
        std::size_t vertices=0,triangles=0;
        for(std::size_t i=0;i<parts.size();++i) {
            auto [lo,hi]=technical_bounds(parts[i]);
            check(near(lo.y,ymin[i])&&near(hi.y,ymax[i]),"avatar joint-local Y bounds");
            check(lo.x<0&&hi.x>0&&lo.z<0&&hi.z>0,"avatar joint-local horizontal bounds");
            if(i==7||i==9)check(lo.z<-.20f&&hi.z<.1f,"avatar toes along -Z forward axis");
            vertices+=parts[i].vertices.size();triangles+=parts[i].indices.size()/3;
        }
        check(vertices==1144&&triangles==2248,"avatar exact geometry budget");
        check(parts[2].indices==parts[4].indices&&parts[3].indices==parts[5].indices&&parts[6].indices==parts[8].indices&&parts[7].indices==parts[9].indices,"symmetric part topology");
    });
    test("DDS legacy BC1 and exact known red/green block colors",[]{
        const auto b=make_test_dds();const auto image=parse_dds(b);
        check(image.format==DdsFormat::bc1 && image.width==4 && image.height==4 && image.mip_count==1,"BC1 metadata");
        check(image.data_offset==128 && image.data_end==136 && image.subresources[0].row_pitch==8,"BC1 ranges");
        auto rgba=decode_dds_rgba8(b,image);check(rgba.size()==64,"RGBA bytes");
        check_pixel(rgba,0,{255,0,0,255});check_pixel(rgba,1,{0,255,0,255});
        check_pixel(rgba,2,{170,85,0,255});check_pixel(rgba,3,{85,170,0,255});
    });
    test("DDS BC1 three-color transparent index and clipped 1x1 block",[]{
        B block{0,0,0xff,0xff,0xff,0xff,0xff,0xff};
        auto b=legacy_dds(1,1,1,"DXT1",block);
        auto rgba=decode_dds_rgba8(b,parse_dds(b));
        check(rgba.size()==4,"1x1 crop");check_pixel(rgba,0,{0,0,0,0});
    });
    test("DDS BC2/DXT3 explicit 4-bit alpha, always four-color palette",[]{
        B block(16,0xff);block[0]=0xf0;
        block[8]=0;block[9]=0;block[10]=0xff;block[11]=0xff;
        auto b=legacy_dds(4,4,1,"DXT3",block);
        auto d=parse_dds(b);auto rgba=decode_dds_rgba8(b,d);
        check(d.format==DdsFormat::bc2,"BC2 format");
        check_pixel(rgba,0,{170,170,170,0});check_pixel(rgba,1,{170,170,170,255});
    });
    test("DDS BC3/DXT5 alpha interpolation palette and cropped edge blocks",[]{
        B block(16,0);block[0]=255;block[1]=0;
        block[2]=0x02; // first texel alpha index 2 -> 218
        block[8]=0;block[9]=0;block[10]=0xff;block[11]=0xff;block[12]=0xff;
        auto b=legacy_dds(2,3,1,"DXT5",block);
        auto d=parse_dds(b);auto rgba=decode_dds_rgba8(b,d);
        check(d.format==DdsFormat::bc3 && rgba.size()==24,"BC3 metadata/crop");
        check_pixel(rgba,0,{170,170,170,218});check_pixel(rgba,1,{170,170,170,255});
    });
    test("DDS ATI1/ATI2 BC4/5 unsigned numeric channel decode",[]{
        B block(8,0);block[0]=17;block[1]=4;
        auto b=legacy_dds(4,4,1,"ATI1",block);
        auto d=parse_dds(b);check(d.format==DdsFormat::bc4_unorm,"BC4 format");
        check_pixel(decode_dds_rgba8(b,d),0,{17,0,0,255});
        block.resize(16,0);block[8]=123;block[9]=8;
        b=legacy_dds(4,4,1,"ATI2",block);d=parse_dds(b);
        check(d.format==DdsFormat::bc5_unorm,"BC5 format");
        check_pixel(decode_dds_rgba8(b,d),0,{17,123,0,255});
    });
    test("DDS mip ranges and DX10 BC7 sRGB cube-array metadata",[]{
        B chain(24,0);auto b=legacy_dds(4,4,3,"DXT1",chain);auto d=parse_dds(b);
        check(d.subresources.size()==3 && d.subresources[1].offset==136 && d.subresources[2].width==1&&d.data_end==152,"BC mip offsets");
        b=dx10_dds(4,4,2,99,2,true,B(384,0));d=parse_dds(b);
        check(d.format==DdsFormat::bc7 && d.srgb && d.array_size==2 && d.faces==6&&d.subresources.size()==24,"BC7 cube array");
        check(d.subresources[23].layer==1 && d.subresources[23].face==5&&d.subresources[23].level==1&&d.subresources[23].offset==148+23*16,"face/mip ordering");
        rejects([&]{(void)decode_dds_rgba8(b,d);});
    });
    test("DDS DXGI BC6H/signed BC5 metadata and unsupported decode",[]{
        for(auto pair:{std::pair{95u,DdsFormat::bc6h_ufloat},std::pair{84u,DdsFormat::bc5_snorm}}){
            auto b=dx10_dds(4,4,1,pair.first,1,false,B(16,0));auto d=parse_dds(b);
            check(d.format==pair.second,"DXGI format");
            rejects([&]{(void)decode_dds_rgba8(b,d);});
        }
    });
    test("DDS DX10 RGBA8 sRGB byte preservation",[]{
        auto b=dx10_dds(1,1,1,29,1,false,B{11,22,33,44});
        auto d=parse_dds(b);check(d.format==DdsFormat::rgba8&&d.srgb,"RGBA8 DXGI metadata");
        check_pixel(decode_dds_rgba8(b,d),0,{11,22,33,44});
    });
    test("DDS uncompressed RGB24 BGR byte order and DWORD padding",[]{
        auto b=make_test_dds();b.resize(128);
        set32(b,8,0x100f);set32(b,12,2);set32(b,16,2);set32(b,20,8);
        set32(b,80,0x40);set32(b,84,0);set32(b,88,24);
        set32(b,92,0xff0000);set32(b,96,0xff00);set32(b,100,0xff);set32(b,104,0);
        B pixels{0,0,255,0,255,0,0,0,255,0,0,1,2,3,0,0};b.insert(b.end(),pixels.begin(),pixels.end());
        auto d=parse_dds(b);check(d.subresources[0].row_pitch==8,"DWORD row pitch");
        auto rgba=decode_dds_rgba8(b,d);
        check_pixel(rgba,0,{255,0,0,255});check_pixel(rgba,1,{0,255,0,255});
        check_pixel(rgba,2,{0,0,255,255});check_pixel(rgba,3,{3,2,1,255});
        set32(b,96,0xff0000);rejects([&]{(void)parse_dds(b);});
    });
    test("DDS malformed layout and resource limits",[]{
        auto b=make_test_dds();
        for(std::size_t i=0;i<b.size();++i)rejects([&]{(void)parse_dds(Bytes(b.data(),i));});
        auto x=b;set32(x,4,123);rejects([&]{(void)parse_dds(x);});
        x=b;set32(x,76,0);rejects([&]{(void)parse_dds(x);});
        x=b;set32(x,16,0xffffffff);rejects([&]{(void)parse_dds(x);});
        x=b;set32(x,28,8);rejects([&]{(void)parse_dds(x);});
        x=b;set32(x,112,0x200|0x400);rejects([&]{(void)parse_dds(x);});
        x=b;set32(x,112,0x200000);rejects([&]{(void)parse_dds(x);});
        x=dx10_dds(4,4,1,97,1,false,B(16,0));rejects([&]{(void)parse_dds(x);}); // typeless BC7
        Limits lim;lim.max_texture_dimension=3;rejects([&]{(void)parse_dds(b,lim);});
        lim=Limits{};lim.max_subresources=0;rejects([&]{(void)parse_dds(b,lim);});
        auto d=parse_dds(b);lim=Limits{};lim.max_decoded_bytes=63;rejects([&]{(void)decode_dds_rgba8(b,d,0,lim);});
        d.subresources[0].offset=std::numeric_limits<std::size_t>::max();rejects([&]{(void)decode_dds_rgba8(b,d);});
    });
    test("Deterministic 3000 bounded one-to-four-byte mutation probes",[]{
        std::mt19937 rng(0x71a1);const auto n1=make_test_nif(),n2=make_test_nif(false),dd=make_test_dds();
        Limits lim;lim.max_file_bytes=1<<20;lim.max_blocks=256;lim.max_strings=256;
        lim.max_vertices=256;lim.max_indices=768;lim.max_decoded_bytes=1<<20;
        lim.max_texture_dimension=128;lim.max_subresources=256;
        for(unsigned i=0;i<3000;++i){
            B b=i%3==0?n1:(i%3==1?n2:dd);
            const auto count=1+rng()%4;
            for(unsigned k=0;k<count;++k)b[rng()%b.size()]^=std::uint8_t(1u<<(rng()%8));
            try{if(i%3==2){auto d=parse_dds(b,lim);(void)decode_dds_rgba8(b,d,0,lim);}
                else{auto d=parse_nif(b,lim);for(const auto&m:d.meshes)if(m.world_transform_valid&&!m.has_skin){sky::SceneFrame frame;append_nif_mesh(m,frame);}}}
            catch(const std::runtime_error&){}
        }
    });
    std::cout<<"Asset tests: "<<tests<<" passed\n";
    return 0;
 }catch(const std::exception& e){std::cerr<<"FAIL "<<e.what()<<"\n";return 1;}
}
