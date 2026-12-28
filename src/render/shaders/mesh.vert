#version 450
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 color;
layout(location = 2) in vec3 normal;
layout(location = 3) in vec2 uv;
layout(location = 0) out vec3 v_color;
layout(location = 1) out vec3 v_normal;
layout(location = 2) out vec2 v_uv;
layout(location = 3) out vec3 v_position;
layout(push_constant) uniform DrawConstants {
    mat4 view_projection;
    vec4 camera_lighting;
    vec4 fog_color_density;
} constants;
void main() {
    gl_Position = constants.view_projection * vec4(position, 1.0);
    v_color = color;
    v_normal = normal;
    v_uv = uv;
    v_position = position;
}
