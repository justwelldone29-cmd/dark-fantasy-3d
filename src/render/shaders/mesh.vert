#version 450
layout(location = 0) in vec3 position;
layout(location = 1) in vec3 color;
layout(location = 0) out vec3 v_color;
layout(push_constant) uniform DrawConstants { mat4 view_projection; } constants;
void main() {
    gl_Position = constants.view_projection * vec4(position, 1.0);
    v_color = color;
}
