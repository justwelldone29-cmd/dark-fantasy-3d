// Host-only Vulkan WSI screenshot runner, not an Android performance result.
#include "sky/probe.hpp"
#include "sky/render.hpp"
#include <fstream>
#include <iostream>
int main(int argc,char** argv){
 if(argc!=3){std::cerr<<"usage terrain_preview writable_directory output.ppm\n";return 2;}
 auto p=sky::probe::run_terrain_probe(argv[1]);std::cout<<p.summary()<<"\n";
 if(!p.ok())return 1;
 sky::render::HeadlessTestWindow window{960,540};
 sky::render::Renderer renderer;
 if(!renderer.initialize(&window)){std::cerr<<renderer.last_error()<<"\n";return 1;}
 auto result=renderer.draw_cached(p.frame,1);
 if(result!=sky::render::DrawResult::Presented){std::cerr<<renderer.last_error()<<"\n";return 1;}
 auto shot=renderer.test_readback_rgba8();
 std::ofstream out(argv[2],std::ios::binary);
 out<<"P6\n"<<shot.width<<" "<<shot.height<<"\n255\n";
 for(std::size_t i=0;i<shot.rgba8.size();i+=4)out.write(reinterpret_cast<char*>(shot.rgba8.data()+i),3);
 if(!out)return 1;
 std::cout<<"Headless Vulkan terrain preview: "<<shot.width<<"x"<<shot.height<<" (host software Vulkan, not Android)\n";
}
