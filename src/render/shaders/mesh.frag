#version 450
layout(location = 0) in vec3 v_color;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in vec2 v_uv;
layout(location = 3) in vec3 v_position;
layout(set = 0, binding = 0) uniform sampler2D diffuse_map;
layout(location = 0) out vec4 out_color;
layout(push_constant) uniform DrawConstants {
    mat4 view_projection;
    vec4 camera_lighting;
    vec4 fog_color_density;
} constants;
void main() {
    vec3 surface_rgb = v_color * texture(diffuse_map, v_uv).rgb;
    if (constants.camera_lighting.w > 0.5) {
        // Original static test illumination, not Skyrim material/sky data.
        // Normals may be absent/degenerate. Avoid normalize(0).
        float len2 = dot(v_normal, v_normal);
        float diffuse = len2 > 1e-10
            ? max(dot(v_normal * inversesqrt(len2), normalize(vec3(-0.42, 0.78, 0.46))), 0.0)
            : 0.5;
        vec3 ambient = vec3(0.44, 0.49, 0.55);
        vec3 sunlight = vec3(0.90, 0.86, 0.72);
        surface_rgb *= ambient + sunlight * diffuse;
        float distance_to_camera = length(v_position - constants.camera_lighting.xyz);
        // Keep nearby terrain detailed while making distant geometry blend
        // into the clear color. No sky/weather simulation is implied.
        float optical_depth = max(distance_to_camera - 20.0, 0.0) * constants.fog_color_density.w;
        float fog = clamp(1.0 - exp(-optical_depth), 0.0, 1.0);
        surface_rgb = mix(surface_rgb, constants.fog_color_density.rgb, fog);
    }
    // Diffuse-only opaque pass: DDS alpha material semantics are not inferred.
    out_color = vec4(surface_rgb, 1.0);
}
