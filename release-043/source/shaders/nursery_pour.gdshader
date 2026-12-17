shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

// The short falling column is nearly clear; brighter broken rims and ripples
// travel down it. It is intentionally not an opaque, hose-like tube.
uniform float wet_length : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	VERTEX.x += sin(UV.y * 19.0 - TIME * 13.0) * 0.0061 * UV.y;
	VERTEX.z += cos(UV.y * 13.0 - TIME * 15.0) * 0.0040 * UV.y;
}

void fragment() {
	if (UV.y > wet_length) { discard; }
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.8);
	float layer = sin(UV.y * 111.0 - TIME * 29.0 + 1.35 * sin(UV.x * 17.0 + UV.y * 29.0));
	float edge = smoothstep(0.72, 0.99, layer) * (0.32 + rim * 0.68);
	float scatter = smoothstep(0.91, 1.0, UV.y) * 0.18;
	ALBEDO = mix(vec3(0.155, 0.286, 0.289), vec3(0.653, 0.769, 0.731), rim * 0.68 + edge * 0.23 + scatter);
	ALPHA = 0.21 + rim * 0.36 + edge * 0.19 + scatter;
	ROUGHNESS = 0.13;
	SPECULAR = 0.86;
	EMISSION = vec3(0.142, 0.169, 0.167) * (edge * 0.23 + rim * 0.05);
}
