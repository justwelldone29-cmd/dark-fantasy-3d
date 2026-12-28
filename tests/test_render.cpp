#include <sky/render.hpp>
#include <cassert>
#include <cmath>
#include <iostream>
#include <limits>
#include <stdexcept>

namespace {
int checks = 0;
void require(bool condition,const char* message) {
    ++checks;
    if (!condition) throw std::runtime_error(message);
}

std::array<float,4> transform(const sky::render::Matrix4& m,sky::Vec3 p) {
    std::array<float,4> result{};
    const std::array<float,4> v{p.x,p.y,p.z,1};
    for (unsigned row=0; row<4;++row)
        for (unsigned col=0;col<4;++col)
            result[row] += m[col*4+row]*v[col];
    return result;
}

bool near(float a,float b,float tol=1e-4f) { return std::abs(a-b)<tol; }
}

int main() {
    using namespace sky;
    using namespace sky::render;
    SceneFrame frame;
    std::string reason;
    require(validate_scene(frame,&reason) && reason.empty(),"empty clear-only frame rejected");
    frame.vertices = {
        {{-0.8f,-0.8f,-3},{1,0,0}},
        {{ 0.8f,-0.8f,-3},{0,1,0}},
        {{ 0,    0.8f,-3},{0,0,1}}
    };
    require(validate_scene(frame,&reason),"valid non-indexed triangle rejected");
    frame.indices={0,1,2};
    require(validate_scene(frame,&reason),"valid indexed triangle rejected");
    frame.indices[2]=3;
    require(!validate_scene(frame,&reason) && !reason.empty(),"out-of-range mesh index accepted");
    frame.indices={0,1};
    require(!validate_scene(frame),"partial triangle accepted");
    frame.indices={0,1,2};
    frame.vertices[1].position.z=std::numeric_limits<float>::quiet_NaN();
    require(!validate_scene(frame),"non-finite vertex accepted");
    frame.vertices[1].position.z=-3;
    frame.vertices[1].color.y=std::numeric_limits<float>::infinity();
    require(!validate_scene(frame),"non-finite color accepted");
    frame.vertices[1].color.y=1;
    frame.camera.fov_degrees=180;
    require(!validate_scene(frame),"invalid FOV accepted");
    frame.camera.fov_degrees=70;
    frame.clear[0]=std::numeric_limits<float>::quiet_NaN();
    require(!validate_scene(frame),"non-finite clear color accepted");
    frame.clear[0]=0;
    require(validate_scene(frame,&reason) && reason.empty(),"valid frame after rejection failed");
    frame.indices.clear();
    frame.vertices.pop_back();
    require(!validate_scene(frame),"partial non-indexed triangle accepted");

    frame.vertices.push_back({{0,0,-3},{1,1,1}});
    frame.indices={0,1,2};
    frame.vertices[1].normal.x=std::numeric_limits<float>::infinity();
    require(!validate_scene(frame),"non-finite normal accepted");
    frame.vertices[1].normal={0,0,0};
    frame.vertices[1].uv[1]=std::numeric_limits<float>::quiet_NaN();
    require(!validate_scene(frame),"non-finite UV accepted");
    frame.vertices[1].uv={0,0};
    frame.textures.push_back({1,1,{255,0,0,255},true});
    frame.batches.push_back({0,3,0});
    require(validate_scene(frame),"valid textured indexed frame rejected");
    frame.textures[0].rgba8.pop_back();
    require(!validate_scene(frame),"RGBA8 byte count mismatch accepted");
    frame.textures[0].rgba8.push_back(255);
    frame.textures[0].width=0;
    require(!validate_scene(frame),"zero texture width accepted");
    frame.textures[0].width=kMaxTextureDimension+1;
    require(!validate_scene(frame),"oversized texture dimension accepted");
    frame.textures[0].width=1;
    frame.batches[0].texture_index=-1;
    require(validate_scene(frame),"white fallback batch rejected");
    frame.batches[0].texture_index=-2;
    require(!validate_scene(frame),"invalid negative texture index accepted");
    frame.batches[0].texture_index=1;
    require(!validate_scene(frame),"missing texture index accepted");
    frame.batches[0]={1,3,0};
    require(!validate_scene(frame),"unaligned batch first index accepted");
    frame.batches[0]={0,2,0};
    require(!validate_scene(frame),"partial batch triangle accepted");
    frame.batches[0]={0,6,0};
    require(!validate_scene(frame),"out-of-bounds batch accepted");
    frame.batches[0]={0,0,0};
    require(!validate_scene(frame),"zero batch accepted");
    frame.batches[0]={0,3,0};
    frame.indices.clear();
    require(!validate_scene(frame),"non-indexed batch accepted");
    frame.indices={0,1,2};
    frame.textures.resize(kMaxTextures+1,{1,1,{0,0,0,255},false});
    require(!validate_scene(frame),"oversized texture count accepted");
    frame.textures.resize(1);
    frame.batches.clear();
    require(validate_scene(frame),"legacy empty batches with valid texture inventory rejected");
    require(texture_mip_levels(512,512)==10 && texture_mip_bytes(512,512)==1398100,
            "square mip-chain count or memory size is incorrect");
    require(texture_mip_levels(3,5)==3 && texture_mip_bytes(3,5)==72,
            "non-power-of-two mip-chain layout is incorrect");
    require(texture_mip_levels(1,8)==4 && texture_mip_bytes(1,8)==60,
            "one-dimensional mip-chain layout is incorrect");
    require(!texture_mip_levels(0,8) && !texture_mip_bytes(kMaxTextureDimension+1,8),
            "invalid mip-chain dimensions accepted");

    DynamicMesh posed;
    require(validate_dynamic_mesh(posed,&reason) && reason.empty(),"empty dynamic proxy rejected");
    posed.vertices=frame.vertices;
    posed.indices={0,1,2};
    require(validate_dynamic_mesh(posed),"valid indexed dynamic mesh rejected");
    posed.indices[2]=3;
    require(!validate_dynamic_mesh(posed),"out-of-bounds dynamic index accepted");
    posed.indices={0,1};
    require(!validate_dynamic_mesh(posed),"partial dynamic index triangle accepted");
    posed.indices.clear();
    require(validate_dynamic_mesh(posed),"valid non-indexed dynamic mesh rejected");
    posed.vertices.pop_back();
    require(!validate_dynamic_mesh(posed),"partial dynamic vertex triangle accepted");
    posed.vertices.push_back({{0,0,-1},{1,1,1}});
    posed.vertices[0].position.y=std::numeric_limits<float>::quiet_NaN();
    require(!validate_dynamic_mesh(posed),"non-finite posed vertex accepted");
    posed.vertices[0].position.y=0;
    posed.vertices[0].normal.z=std::numeric_limits<float>::infinity();
    require(!validate_dynamic_mesh(posed),"non-finite posed normal accepted");
    posed.vertices.resize(kMaxDynamicVertices+1);
    require(!validate_dynamic_mesh(posed),"oversized proxy vertex array accepted");
    posed.vertices.clear();
    posed.indices.resize(kMaxDynamicIndices+1);
    require(!validate_dynamic_mesh(posed),"oversized proxy index array accepted");

    Camera camera;
    camera.position={0,0,0};
    camera.fov_degrees=90;
    const auto matrix=camera_view_projection(camera,1,1,10);
    auto center=transform(matrix,{0,0,-2});
    require(near(center[0],0) && near(center[1],0) && center[3]>0,"-Z forward failed");
    auto n=transform(matrix,{0,0,-1});
    auto f=transform(matrix,{0,0,-10});
    require(near(n[2]/n[3],0) && near(f[2]/f[3],1),"Vulkan [0,1] clip depth failed");
    auto up=transform(matrix,{0,1,-2});
    require(up[1]<0,"positive-height Vulkan viewport Y flip missing");
    auto right=transform(matrix,{1,0,-2});
    require(right[0]>0,"camera right sign wrong");
    const auto wide=camera_view_projection(camera,2,1,10);
    require(near(wide[0],matrix[0]/2),"aspect handling failed");

    constexpr float pi=3.141592653589793238f;
    camera.yaw=pi/2;
    const auto turned=camera_view_projection(camera,1,1,10);
    auto along=transform(turned,{2,0,0});
    require(near(along[0],0) && near(along[1],0) && along[3]>0,"+yaw should face +X");
    camera.yaw=0;
    camera.pitch=pi/4;
    auto raised=transform(camera_view_projection(camera,1,1,10),{0,2,-2});
    require(near(raised[0],0) && near(raised[1],0) && raised[3]>0,"positive pitch should face upward");
    camera.pitch=0;
    camera.position={3,4,5};
    auto shifted=transform(camera_view_projection(camera,1,1,10),{3,4,3});
    require(near(shifted[0],0) && near(shifted[1],0) && near(shifted[3],2),"view translation failed");
    bool threw=false;
    try { (void)camera_view_projection(camera,0,1,10); } catch(const std::invalid_argument&) { threw=true; }
    require(threw,"zero aspect accepted");
    threw=false;
    try { (void)camera_view_projection(camera,1,1,0.5f); } catch(const std::invalid_argument&) { threw=true; }
    require(threw,"invalid clipping planes accepted");

    // Surface logical aspect, natural image extent, clip-space clockwise
    // pre-rotation and reflection order can be verified without Vulkan.
    using ST=SurfaceTransform;
    constexpr std::array orientations{ST::Identity,ST::Rotate90,ST::Rotate180,ST::Rotate270,
                                      ST::Mirror,ST::MirrorRotate90,ST::MirrorRotate180,ST::MirrorRotate270};
    camera.position={0,0,0};camera.yaw=0;camera.pitch=0;camera.fov_degrees=90;
    const auto normal_clip=transform(camera_view_projection(camera,2,1,10),{.8f,.3f,-2});
    const float x=normal_clip[0],y=normal_clip[1];
    const std::array<std::array<float,2>,8> expected{{{x,y},{-y,x},{-x,-y},{y,-x},
                                                      {-x,y},{-y,-x},{x,-y},{y,x}}};
    for(unsigned i=0;i<orientations.size();++i) {
        const auto orientation=orientations[i];
        const auto layout=choose_surface_layout({1200,600},{1,1},{4096,4096},orientation,511);
        const bool quarter=i%2==1;
        require(layout.logical.width==1200 && layout.logical.height==600 && layout.pre==orientation &&
                layout.image.width==(quarter?600u:1200u) && layout.image.height==(quarter?1200u:600u),
                "natural image extent or pretransform incorrect");
        const auto actual=transform(surface_camera_view_projection(camera,layout,1,10),{.8f,.3f,-2});
        require(near(actual[0],expected[i][0]) && near(actual[1],expected[i][1]) &&
                near(actual[2],normal_clip[2]) && near(actual[3],normal_clip[3]),
                "surface pretransform changed orientation incorrectly, aspect or depth");
        const auto along_x=transform(surface_camera_view_projection(camera,layout,1,10),{1,0,-2});
        const auto along_y=transform(surface_camera_view_projection(camera,layout,1,10),{0,1,-2});
        const auto physical=[&](auto v){return std::hypot(v[0]*layout.image.width,v[1]*layout.image.height)/v[3];};
        require(near(physical(along_x),physical(along_y),.001f),"surface rotation stretches equal world axes");
    }
    const auto compositor=choose_surface_layout({1200,600},{1200,600},{1200,600},ST::Rotate90,3);
    require(compositor.pre==ST::Identity && compositor.image.width==1200 && compositor.image.height==600,
            "fixed extent with identity support did not fall back to compositor rotation");
    const auto inherited=choose_surface_layout({1200,600},{1,1},{4096,4096},ST::Inherit,256);
    require(inherited.pre==ST::Inherit && inherited.image.width==1200,"inherited orientation rejected");
    threw=false;
    try { (void)choose_surface_layout({1200,600},{1200,600},{1200,600},ST::Rotate90,2); }
    catch(const std::invalid_argument&) {threw=true;}
    require(threw,"unsupported image extent would have been stretched instead of rejected");

#if !defined(__ANDROID__) && !defined(SKY_RENDER_TEST_HEADLESS)
    Renderer renderer;
    require(!renderer.initialize(nullptr) && !renderer.ready(),"host incorrectly claims Android renderer active");
    require(renderer.draw(SceneFrame{})==DrawResult::Fatal,"host must not substitute a software renderer");
    require(renderer.draw_cached(SceneFrame{},1)==DrawResult::Fatal,"cached host renderer incorrectly active");
    require(renderer.draw_cached(SceneFrame{},1,DynamicMesh{})==DrawResult::Fatal,"dynamic host renderer incorrectly active");
#endif
    std::cout << "render core: " << checks << " checks passed (mesh validation, camera; not Android GPU execution)\n";
#ifdef SKY_RENDER_TEST_HEADLESS
    const int previous_checks = checks;
    HeadlessTestWindow window;
    Renderer vk;
    if (!vk.initialize(&window)) throw std::runtime_error(vk.last_error());
    auto present = [&](const SceneFrame& next) {
        for (int attempt=0;attempt<20;++attempt) {
            const auto outcome = vk.draw(next);
            if (outcome==DrawResult::Presented) return;
            if (outcome!=DrawResult::Retry) throw std::runtime_error(vk.last_error());
        }
        throw std::runtime_error("Vulkan smoke: presentation never completed");
    };
    auto color_is = [](const std::array<uint8_t,4>& p,unsigned channel) {
        return p[channel]>230 && p[(channel+1)%3]<20 && p[(channel+2)%3]<20 && p[3]>230;
    };

    // Overlapping red near triangle and blue far triangle, near first.
    // Readback proves that the draw pipeline, depth and indexed uploads
    // are executing; absent depth the later blue triangle would win.
    SceneFrame next;
    next.camera.position={0,0,0};
    next.camera.fov_degrees=90;
    next.clear={0,1,0,1};
    next.vertices={
        {{-0.8f,-0.8f,-1},{1,0,0}},{{0.8f,-0.8f,-1},{1,0,0}},{{0,0.8f,-1},{1,0,0}},
        {{-1.6f,-1.6f,-2},{0,0,1}},{{1.6f,-1.6f,-2},{0,0,1}},{{0,1.6f,-2},{0,0,1}}
    };
    next.indices={0,1,2,3,4,5};
    present(next);
    require(color_is(vk.test_readback_pixel(32,32),0),"indexed depth test center is not red");
    require(color_is(vk.test_readback_pixel(0,0),1),"clear-only corner is not green");
    for(int frame_index=0;frame_index<12;++frame_index) present(next);
    require(color_is(vk.test_readback_pixel(32,32),0),"repeated present/readback failed");
    auto bad=next;
    bad.indices[5]=500;
    require(vk.draw(bad)==DrawResult::InvalidFrame,"GPU renderer accepted invalid index");
    present(next);
    require(color_is(vk.test_readback_pixel(32,32),0),"valid frame failed after invalid input");

    window.width=0;
    vk.notify_resize();
    require(vk.draw(next)==DrawResult::Retry,"zero-sized surface did not defer presentation");
    window.width=96;
    window.height=72;
    vk.notify_resize();
    present(next);
    require(color_is(vk.test_readback_pixel(48,36),0),"resized framebuffer center is not red");

    SceneFrame unindexed=next;
    unindexed.indices.clear();
    unindexed.vertices.erase(unindexed.vertices.begin(),unindexed.vertices.begin()+3);
    present(unindexed);
    require(color_is(vk.test_readback_pixel(48,36),2),"non-indexed draw center is not blue");
    SceneFrame clear_only;
    clear_only.clear={1,0,1,1};
    present(clear_only);
    auto magenta=vk.test_readback_pixel(48,36);
    require(magenta[0]>230 && magenta[1]<20 && magenta[2]>230,"clear-only frame not magenta");
    vk.shutdown();
    require(!vk.ready(),"shutdown did not release ready state");
    if (!vk.initialize(&window)) throw std::runtime_error(vk.last_error());
    present(next);
    require(color_is(vk.test_readback_pixel(48,36),0),"reinitialized swapchain failed");

    // Explicitly technical texture fixtures — raw RGBA8 bytes such as the
    // asset decoder's output, not game imagery. Four texels prove UV order.
    window.width=64;
    window.height=64;
    vk.notify_resize();
    auto make_quad = [](SceneFrame& f,float x0,float x1,float y0,float y1,float z,
                        int texture,Vec3 color=Vec3{1,1,1}) {
        const auto v = static_cast<uint32_t>(f.vertices.size());
        const auto first = static_cast<uint32_t>(f.indices.size());
        const Vec3 n{0,1,0};
        f.vertices.insert(f.vertices.end(),{
            {{x0,y1,z},color,n,{0,0}},{{x1,y1,z},color,n,{1,0}},
            {{x0,y0,z},color,n,{0,1}},{{x1,y0,z},color,n,{1,1}}
        });
        f.indices.insert(f.indices.end(),{v,v+2,v+1,v+1,v+2,v+3});
        f.batches.push_back({first,6,texture});
    };
    SceneFrame uv;
    uv.camera.position={0,0,0}; uv.camera.fov_degrees=90; uv.clear={0,0,0,1};
    uv.textures.push_back({2,2,{255,0,0,255, 0,255,0,255,
                               0,0,255,255, 255,255,0,255},true});
    make_quad(uv,-.8f,.8f,-.8f,.8f,-1,0);
    present(uv);
    auto mostly = [](const std::array<uint8_t,4>& p,unsigned channel) {
        return p[channel]>190 && p[(channel+1)%3]<100 && p[(channel+2)%3]<100;
    };
    require(mostly(vk.test_readback_pixel(19,19),0),"texture top-left red/UV not preserved");
    require(mostly(vk.test_readback_pixel(44,19),1),"texture top-right green/UV not preserved");
    require(mostly(vk.test_readback_pixel(19,44),2),"texture bottom-left blue/UV not preserved");
    const auto yellow=vk.test_readback_pixel(44,44);
    require(yellow[0]>190 && yellow[1]>190 && yellow[2]<100,"texture bottom-right yellow/UV not preserved");
    const auto bulk=vk.test_readback_rgba8();
    require(bulk.width==64 && bulk.height==64 && bulk.rgba8.size()==64*64*4 &&
            bulk.rgba8[(19*64+19)*4]>190,"bulk RGBA8 readback dimensions/content invalid");

    SceneFrame multi;
    multi.camera=uv.camera; multi.clear=uv.clear;
    multi.textures={{1,1,{255,0,0,255},true},{1,1,{0,0,255,255},true}};
    make_quad(multi,-.9f,-.1f,-.65f,.65f,-1,0);
    make_quad(multi,.1f,.9f,-.65f,.65f,-1,1);
    auto present_cached = [&](const SceneFrame& next,uint64_t revision) {
        for(int attempt=0;attempt<20;++attempt) {
            const auto outcome=vk.draw_cached(next,revision);
            if(outcome==DrawResult::Presented) return;
            if(outcome!=DrawResult::Retry) throw std::runtime_error(vk.last_error());
        }
        throw std::runtime_error("cached Vulkan smoke: presentation never completed");
    };
    const auto before=vk.test_stats();
    present_cached(multi,1);
    require(color_is(vk.test_readback_pixel(16,32),0) &&
            color_is(vk.test_readback_pixel(48,32),2),"per-batch texture binding failed");
    const auto stats1=vk.test_stats();
    require(stats1.geometry_uploads==before.geometry_uploads+1 &&
            stats1.texture_upload_submissions==before.texture_upload_submissions+1 &&
            stats1.texture_image_uploads==before.texture_image_uploads+2,
            "initial static mesh/textures not uploaded exactly once");
    multi.camera.position.x=.02f;
    present_cached(multi,1);
    const auto stats2=vk.test_stats();
    require(stats2.geometry_uploads==stats1.geometry_uploads &&
            stats2.texture_image_uploads==stats1.texture_image_uploads &&
            stats2.texture_upload_submissions==stats1.texture_upload_submissions,
            "camera-only cached frame reuploaded static geometry/texture data");
    multi.textures[0].rgba8={0,255,0,255};
    present_cached(multi,2);
    require(color_is(vk.test_readback_pixel(16,32),1),"updated texture did not reach GPU");
    const auto stats3=vk.test_stats();
    require(stats3.geometry_uploads==stats2.geometry_uploads+1 &&
            stats3.texture_image_uploads==stats2.texture_image_uploads+1 &&
            stats3.texture_upload_submissions==stats2.texture_upload_submissions+1,
            "changed revision did not upload one changed texture/cache geometry");
    multi.textures[0].rgba8[0]=255; multi.textures[0].rgba8[1]=0;
    present(multi); // legacy draw detects the in-place edit by exact content
    require(color_is(vk.test_readback_pixel(16,32),0),"legacy texture edit left stale GPU image");

    // A -1 batch uses white fallback, preserving authored vertex color.
    multi.batches[1].texture_index=-1;
    multi.vertices[4].color=multi.vertices[5].color=multi.vertices[6].color=multi.vertices[7].color={0,1,0};
    present_cached(multi,3);
    require(color_is(vk.test_readback_pixel(48,32),1),"untextured batch white fallback failed");
    const auto before_resize=vk.test_stats();
    window.width=96; window.height=72;
    vk.notify_resize(); present_cached(multi,3);
    require(color_is(vk.test_readback_pixel(30,36),0) && color_is(vk.test_readback_pixel(66,36),1),
            "textured batch after swapchain recreation failed");
    const auto after_resize=vk.test_stats();
    require(after_resize.geometry_uploads==before_resize.geometry_uploads &&
            after_resize.texture_image_uploads==before_resize.texture_image_uploads,
            "swapchain resize invalidated stable GPU mesh/textures");

    SceneFrame lighting;
    lighting.camera=uv.camera; lighting.clear={0,0,1,1};
    lighting.terrain_lighting=true;
    lighting.textures={{1,1,{255,255,255,255},true}};
    make_quad(lighting,-.8f,.8f,-.8f,.8f,-1,0);
    present(lighting);
    const auto sunlit=vk.test_readback_pixel(48,36);
    for(auto& vert:lighting.vertices) vert.normal={0,-1,0};
    present(lighting);
    const auto shaded=vk.test_readback_pixel(48,36);
    require(sunlit[0]>shaded[0]+30 && sunlit[1]>shaded[1]+30,"directional lighting ignores normal");
    for(auto& vert:lighting.vertices) vert.normal={0,0,0};
    present(lighting);
    const auto no_normal=vk.test_readback_pixel(48,36);
    require(no_normal[0]>shaded[0] && no_normal[3]>230,"missing normal fallback failed");

    // Same apparent-size red quad at vastly different distances proves fog.
    lighting.vertices.clear();lighting.indices.clear();lighting.batches.clear();
    lighting.textures[0].rgba8={255,0,0,255};
    make_quad(lighting,-.8f,.8f,-.8f,.8f,-1,0);
    present(lighting);
    auto red_near=vk.test_readback_pixel(48,36);
    for(auto& v:lighting.vertices) {
        v.position.x*=800;v.position.y*=800;v.position.z*=800;
    }
    present(lighting);
    auto blue_far=vk.test_readback_pixel(48,36);
    require(red_near[0]>190 && red_near[2]<20 && blue_far[2]>190 && blue_far[0]<red_near[0]/2,
            "distance fog did not blend distant surface into clear color");

    // SRGB metadata must affect hardware sample color-space conversion.
    SceneFrame gray=uv;
    gray.textures={{1,1,{128,128,128,255},true}};
    present(gray);
    const auto srgb=vk.test_readback_pixel(48,36);
    gray.textures[0].srgb=false;
    present(gray);
    const auto linear=vk.test_readback_pixel(48,36);
    require(linear[0]>srgb[0]+30,"SRGB and linear texture views produced identical color conversion");

    // A heavily minified odd-size one-texel checker is intentionally
    // impossible to render without mip filtering. Full chain must converge
    // to the same gamma-aware average as a uniform RGBA8 reference.
    SceneFrame checker=uv;
    auto& tex=checker.textures[0];
    tex.width=63;tex.height=65;tex.srgb=true;tex.rgba8.resize(63u*65u*4u);
    for(uint32_t y=0;y<tex.height;++y) for(uint32_t x=0;x<tex.width;++x) {
        const uint8_t c=(x+y)%2 ? 255 : 0;
        const auto i=(y*tex.width+x)*4;
        tex.rgba8[i]=tex.rgba8[i+1]=tex.rgba8[i+2]=c;tex.rgba8[i+3]=255;
    }
    for(auto& v:checker.vertices){v.uv[0]*=64;v.uv[1]*=64;}
    present(checker);
    const auto minified=vk.test_readback_pixel(44,34);
    const auto minified_other=vk.test_readback_pixel(54,39);
    checker.textures[0]={1,1,{188,188,188,255},true}; // sRGB encoding of 0.5 linear
    present(checker);
    const auto gamma_reference=vk.test_readback_pixel(44,34);
    require(std::abs(int(minified[0])-int(gamma_reference[0]))<5 &&
            std::abs(int(minified_other[0])-int(gamma_reference[0]))<5,
            "heavily minified sRGB checker did not converge to gamma-aware mip average");
    // Linear input should instead converge to the byte-space average 128.
    checker.textures[0]={63,65,std::vector<uint8_t>(63u*65u*4u),false};
    auto& texlinear=checker.textures[0];
    for(uint32_t y=0;y<texlinear.height;++y) for(uint32_t x=0;x<texlinear.width;++x) {
        const uint8_t c=(x+y)%2 ? 255 : 0;
        const auto i=(y*texlinear.width+x)*4;
        texlinear.rgba8[i]=texlinear.rgba8[i+1]=texlinear.rgba8[i+2]=c;texlinear.rgba8[i+3]=255;
    }
    present(checker);
    const auto minified_linear=vk.test_readback_pixel(44,34);
    checker.textures[0]={1,1,{128,128,128,255},false};
    present(checker);
    const auto linear_reference=vk.test_readback_pixel(44,34);
    require(std::abs(int(minified_linear[0])-int(linear_reference[0]))<5,
            "heavily minified linear checker did not converge to mip average");

    // Independent dynamic world-space proxy test. A static textured blue
    // surface must remain bound in its own buffers while a green posed
    // triangle moves, and static depth must occlude the proxy behind it.
    window.width=64;window.height=64;vk.notify_resize();
    SceneFrame static_world;
    static_world.camera=uv.camera;static_world.clear={0,0,0,1};
    static_world.textures={{1,1,{0,0,255,255},true}};
    make_quad(static_world,-1.8f,1.8f,-1.8f,1.8f,-2,0);
    DynamicMesh actor;
    actor.vertices={
        {{-.22f,-.5f,-1},{0,1,0}},{{.22f,-.5f,-1},{0,1,0}},{{0,.5f,-1},{0,1,0}}
    };
    actor.indices={0,1,2};
    auto present_actor = [&](const SceneFrame& world,const DynamicMesh& mesh,uint64_t revision=100) {
        for(int attempt=0;attempt<20;++attempt) {
            auto outcome=vk.draw_cached(world,revision,mesh);
            if(outcome==DrawResult::Presented) return;
            if(outcome!=DrawResult::Retry) throw std::runtime_error(vk.last_error());
        }
        throw std::runtime_error("dynamic Vulkan smoke: presentation never completed");
    };
    present_actor(static_world,actor);
    require(color_is(vk.test_readback_pixel(32,32),1) && color_is(vk.test_readback_pixel(10,32),2),
            "dynamic proxy did not use independent white material/buffers and depth");
    const auto actor_initial=vk.test_stats();
    require(actor_initial.dynamic_geometry_uploads>0 && actor_initial.dynamic_buffer_reallocations==2,
            "dynamic triangle did not allocate/upload both actor buffers");
    for(auto& v:actor.vertices) v.position.x+=.6f;
    present_actor(static_world,actor);
    require(color_is(vk.test_readback_pixel(32,32),2) && color_is(vk.test_readback_pixel(51,32),1),
            "pose update did not move dynamic proxy independently of terrain");
    const auto actor_moved=vk.test_stats();
    require(actor_moved.geometry_uploads==actor_initial.geometry_uploads &&
            actor_moved.texture_image_uploads==actor_initial.texture_image_uploads &&
            actor_moved.texture_upload_submissions==actor_initial.texture_upload_submissions &&
            actor_moved.dynamic_geometry_uploads>actor_initial.dynamic_geometry_uploads &&
            actor_moved.dynamic_buffer_reallocations==actor_initial.dynamic_buffer_reallocations,
            "dynamic pose caused static upload or resized its unchanged-capacity buffers");
    for(auto& v:actor.vertices) {v.position.x-=.6f;v.position.z=-3;}
    present_actor(static_world,actor);
    require(color_is(vk.test_readback_pixel(32,32),2),"static terrain failed to occlude dynamic mesh");
    for(auto& v:actor.vertices) v.position.z=-1;
    actor.indices.clear();
    present_actor(static_world,actor);
    require(color_is(vk.test_readback_pixel(32,32),1),"non-indexed dynamic mesh failed");
    actor.indices={0,1,3};
    require(vk.draw_cached(static_world,100,actor)==DrawResult::InvalidFrame && vk.ready(),
            "malformed dynamic indices were accepted or poisoned renderer state");
    actor.indices={0,1,2};
    static_world.camera.position.x=.02f;
    window.width=96;window.height=72;vk.notify_resize();
    present_actor(static_world,actor);
    require(color_is(vk.test_readback_pixel(48,36),1),"dynamic mesh missing after camera change/resize");
    require(vk.test_stats().geometry_uploads==actor_initial.geometry_uploads &&
            vk.test_stats().dynamic_buffer_reallocations==actor_initial.dynamic_buffer_reallocations,
            "dynamic camera/resize invalidated stable GPU capacities");
    present_actor(static_world,DynamicMesh{});
    require(color_is(vk.test_readback_pixel(48,36),2),"empty dynamic mesh failed to hide previous actor");
    present_cached(static_world,100);
    require(color_is(vk.test_readback_pixel(48,36),2),"legacy cached overload displayed stale proxy");
    require(vk.test_stats().geometry_uploads==actor_initial.geometry_uploads,
            "hiding dynamic actor affected static cache");
    SceneFrame empty_world;
    empty_world.camera=uv.camera;empty_world.clear={0,0,0,1};
    present_actor(empty_world,actor,101);
    require(color_is(vk.test_readback_pixel(48,36),1),"dynamic-only scene failed to bind graphics pipeline");

    // Actual WSI pixel QA of pre-rotated image geometry. The host WSI itself
    // stays identity; the test window simulates the app-side pretransform.
    // Compare every pixel to the mathematical rotation of an upright
    // non-square framebuffer. This catches 90/270 sign AND stretched aspect.
    SceneFrame upright;
    upright.camera=uv.camera;upright.clear={0,0,0,1};
    make_quad(upright,-.97f,-.53f,.31f,.69f,-1,-1,{1,0,0});
    make_quad(upright,.53f,.97f,.31f,.69f,-1,-1,{0,1,0});
    make_quad(upright,-.97f,-.53f,-.69f,-.31f,-1,-1,{0,0,1});
    make_quad(upright,.53f,.97f,-.69f,-.31f,-1,-1,{1,0,1});
    window.width=96;window.height=64;window.simulate_pretransform=ST::Identity;
    vk.notify_resize();present_cached(upright,102);
    const auto baseline=vk.test_readback_rgba8();
    require(baseline.width==96 && baseline.height==64 && color_is(vk.test_readback_pixel(24,16),0) &&
            color_is(vk.test_readback_pixel(72,16),1) && color_is(vk.test_readback_pixel(24,48),2),
            "upright surface reference pixels missing");
    const auto before_transforms=vk.test_stats();
    for(unsigned i=0;i<orientations.size();++i) {
        window.simulate_pretransform=orientations[i];
        vk.notify_resize();present_cached(upright,102);
        const auto oriented=vk.test_readback_rgba8();
        const bool quarter=i%2==1;
        require(oriented.width==(quarter?baseline.height:baseline.width) &&
                oriented.height==(quarter?baseline.width:baseline.height),"WSI pre-rotated extent incorrect");
        std::size_t differing=0;
        for(uint32_t y=0;y<baseline.height;++y) for(uint32_t x=0;x<baseline.width;++x) {
            const uint32_t mx=i>=4?baseline.width-1-x:x;
            uint32_t nx=mx,ny=y;
            switch(i%4) {
                case 1:nx=baseline.height-1-y;ny=mx;break;
                case 2:nx=baseline.width-1-mx;ny=baseline.height-1-y;break;
                case 3:nx=y;ny=baseline.width-1-mx;break;
                default:break;
            }
            const auto o=(std::size_t(ny)*oriented.width+nx)*4;
            const auto b=(std::size_t(y)*baseline.width+x)*4;
            bool matches=true;
            for(unsigned c=0;c<4;++c) if(oriented.rgba8[o+c]!=baseline.rgba8[b+c]) matches=false;
            if(!matches) ++differing;
        }
        require(differing<=4,"actual Vulkan framebuffer differs from expected oriented pixels/aspect");
    }
    require(vk.test_stats().geometry_uploads==before_transforms.geometry_uploads &&
            vk.test_stats().texture_image_uploads==before_transforms.texture_image_uploads,
            "changing surface orientation invalidated static data cache");
    vk.shutdown();
    std::cout << "headless Vulkan WSI: " << (checks-previous_checks)
              << " pixel/lifecycle checks passed (host-only Vulkan driver, not Android GPU validation)\n";
#endif
}
