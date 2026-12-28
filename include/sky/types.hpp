#pragma once
#include <cstdint>
#include <vector>
#include <array>
namespace sky {
struct Vec3 { float x=0,y=0,z=0; };
struct Vertex { Vec3 position; Vec3 color; };
struct InputState { float move_x=0, move_y=0, look_x=0, look_y=0; bool jump=false,attack=false,interact=false; };
struct Camera { Vec3 position{0,2.0f,5.0f}; float yaw=0,pitch=0; float fov_degrees=70; };
struct SceneFrame { std::vector<Vertex> vertices; std::vector<std::uint32_t> indices; Camera camera; std::array<float,4> clear{0.12f,0.18f,0.25f,1.0f}; };
}
