shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_add, depth_draw_never;

// A narrow animated bright core underneath the mixed smoke and ember spray.
// All motion is analytic: one draw, no textures or scene sampling.
uniform vec4 hot : source_color = vec4(1.0, 0.5, 0.08, 1.0);
uniform vec4 pale : source_color = vec4(1.0, 0.81, 0.36, 1.0);
uniform float visual_time = 0.0;
uniform float opacity = 0.0;
uniform float noise_rate = 13.0;
varying float axial;

void vertex() {
	axial = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	float turbulence = sin(UV.x * 47.124 + axial * 18.0 - visual_time * noise_rate);
	VERTEX.xz *= 1.0 + turbulence * 0.21;
}

void fragment() {
	float ripple = sin(axial * 37.0 - visual_time * noise_rate + UV.x * 29.0);
	float strands = sin(axial * 74.0 - visual_time * noise_rate * 1.32 + UV.x * 62.83);
	float flame = smoothstep(-0.2, 0.92, ripple * 0.57 + strands * 0.43);
	float taper = smoothstep(0.0, 0.08, axial) * (1.0-smoothstep(0.66, 1.0, axial));
	ALBEDO = mix(hot.rgb, pale.rgb, flame);
	ALPHA = (0.25 + 0.70 * flame) * taper * opacity;
}
