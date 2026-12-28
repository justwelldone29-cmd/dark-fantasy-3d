// Host-only Vulkan WSI screenshot runner for the M3 technical location and
// native runtime proxy. The same API drives Android; this is not device or
// performance verification, nor a screenshot of original Skyrim resources.
#include "sky/probe.hpp"
#include "sky/assets.hpp"
#include "sky/render.hpp"
#include "sky/runtime.hpp"
#include <cmath>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string_view>

namespace {
using namespace sky;
void present(render::Renderer& renderer, const SceneFrame& world,
             const render::DynamicMesh& actor) {
    for (int attempt=0; attempt<20; ++attempt) {
        const auto result=renderer.draw_cached(world,1,actor);
        if (result==render::DrawResult::Presented) return;
        if (result!=render::DrawResult::Retry) throw std::runtime_error(renderer.last_error());
    }
    throw std::runtime_error("Vulkan presentation repeatedly deferred");
}
void write_ppm(const render::HeadlessTestImage& shot,const char* path) {
    std::ofstream out(path,std::ios::binary);
    out<<"P6\n"<<shot.width<<' '<<shot.height<<"\n255\n";
    for (std::size_t i=0;i<shot.rgba8.size();i+=4)
        out.write(reinterpret_cast<const char*>(shot.rgba8.data()+i),3);
    if (!out) throw std::runtime_error("Writing preview failed");
}
} // namespace

int main(int argc,char** argv) {
    try {
        if(argc<3 || argc>5) {
            std::cerr<<"usage location_preview writable_directory output.ppm [motion_seconds=2] [--oblivion]\n";
            return 2;
        }
        const float seconds=argc>=4?std::stof(argv[3]):2.0f;
        if(!std::isfinite(seconds)||seconds<0||seconds>5) throw std::invalid_argument("motion_seconds must be finite in [0,5]");
        const bool oblivion=argc==5&&std::string_view(argv[4])=="--oblivion";
        auto report=oblivion?sky::probe::run_oblivion_location_probe(argv[1]):sky::probe::run_location_probe(argv[1]);
        std::cout<<report.summary()<<'\n';
        if(!report.ok()||!report.spawn_feet||!report.terrain_height)
            throw std::runtime_error("Technical location import failed");
        auto parts=sky::assets::make_technical_avatar_parts();
        sky::runtime::ThirdPersonState controller;
        if(!sky::runtime::initialize_third_person(controller,*report.spawn_feet,report.spawn_yaw,report.terrain_height))
            throw std::runtime_error("Controller could not ground at spawn");
        const auto initial=controller.feet;
        sky::render::HeadlessTestWindow window{960,540};
        sky::render::Renderer renderer;
        if(!renderer.initialize(&window)) throw std::runtime_error(renderer.last_error());
        sky::render::DynamicMesh actor;
        auto render_pose=[&] {
            if(!sky::runtime::build_third_person_proxy_mesh(controller,parts,actor.vertices,actor.indices))
                throw std::runtime_error("Technical proxy could not assemble posed mesh");
            report.frame.camera=controller.camera;
            present(renderer,report.frame,actor);
        };
        render_pose();
        const auto initial_uploads=renderer.test_stats();
        sky::runtime::ThirdPersonInput input;
        input.move_y=1;
        input.run=true;
        const int steps=static_cast<int>(std::lround(60*seconds));
        for(int i=1;i<=steps;++i) {
            if(!sky::runtime::update_third_person(controller,input,1.0f/60,report.terrain_height))
                throw std::runtime_error("Runtime movement/orbit update failed");
            // Fixed-step actual runtime and several sampled real presentations;
            // no hand-authored avatar pose or separate camera for the screenshot.
            if(i%20==0 || i==steps) render_pose();
        }
        const float travelled=std::hypot(controller.feet.x-initial.x,controller.feet.z-initial.z);
        if(steps>0 && travelled<=0) throw std::runtime_error("Controller failed to move");
        const auto final_uploads=renderer.test_stats();
        if(final_uploads.geometry_uploads!=initial_uploads.geometry_uploads ||
           final_uploads.texture_image_uploads!=initial_uploads.texture_image_uploads ||
           final_uploads.texture_upload_submissions!=initial_uploads.texture_upload_submissions ||
           final_uploads.dynamic_buffer_reallocations!=initial_uploads.dynamic_buffer_reallocations)
            throw std::runtime_error("Stable terrain or proxy capacities unexpectedly reuploaded/reallocated");
        const auto shot=renderer.test_readback_rgba8();
        write_ppm(shot,argv[2]);
        std::cout<<"Native controller: "<<steps<<" fixed simulation steps, "<<travelled
                 <<"m displacement, "<<controller.speed<<"m/s, gait phase "<<controller.gait_phase
                 <<", grounded "<<controller.grounded<<", blocked "<<controller.blocked
                 <<", camera boom "<<controller.camera_distance<<"m\n";
        std::cout<<"Technical proxy "<<actor.vertices.size()<<" vertices / "<<actor.indices.size()/3
                 <<" triangles; static geometry uploads="<<final_uploads.geometry_uploads
                 <<", dynamic uploads="<<final_uploads.dynamic_geometry_uploads
                 <<", dynamic buffer allocations="<<final_uploads.dynamic_buffer_reallocations<<'\n';
        std::cout<<"Headless Vulkan location preview: "<<shot.width<<'x'<<shot.height
                 <<" (host software Vulkan, not Android device)\n";
    } catch(const std::exception& e) {std::cerr<<e.what()<<'\n';return 1;}
}
