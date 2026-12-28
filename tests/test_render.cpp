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

#if !defined(__ANDROID__) && !defined(SKY_RENDER_TEST_HEADLESS)
    Renderer renderer;
    require(!renderer.initialize(nullptr) && !renderer.ready(),"host incorrectly claims Android renderer active");
    require(renderer.draw(SceneFrame{})==DrawResult::Fatal,"host must not substitute a software renderer");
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
    vk.shutdown();
    std::cout << "headless Vulkan WSI: " << (checks-previous_checks)
              << " pixel/lifecycle checks passed (host-only Vulkan driver, not Android GPU validation)\n";
#endif
}
