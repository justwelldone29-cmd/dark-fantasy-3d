#pragma once
#include <cstdint>
#include <vector>
#include <array>
namespace sky {
struct Vec3 { float x=0,y=0,z=0; };
struct Vertex { Vec3 position; Vec3 color; Vec3 normal{0,1,0}; std::array<float,2> uv{0,0}; };
struct TextureImage { std::uint32_t width=0,height=0; std::vector<std::uint8_t> rgba8; bool srgb=true; };
struct MeshBatch { std::uint32_t first_index=0,index_count=0; std::int32_t texture_index=-1; };
struct InputState { float move_x=0, move_y=0, look_x=0, look_y=0; bool jump=false,attack=false,interact=false; };
struct Camera { Vec3 position{0,2.0f,5.0f}; float yaw=0,pitch=0; float fov_degrees=70; };
struct SceneFrame { std::vector<Vertex> vertices; std::vector<std::uint32_t> indices; Camera camera; std::array<float,4> clear{0.12f,0.18f,0.25f,1.0f}; std::vector<TextureImage> textures; std::vector<MeshBatch> batches; // empty batches = legacy untextured whole mesh
 bool terrain_lighting=false; };
}
