shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// A narrow, sheltered brook, not the outdoor river or its water materials.
uniform float wet_length : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	if (UV.y > wet_length) { discard; }
	float lane = abs(UV.x * 2.0 - 1.0);
	float detail = UV.y * 22.0;
	float flux = sin(detail * 4.1 - TIME * 9.7 + UV.x * 10.1 + sin(detail * 1.6 - TIME * 2.0) * 1.09);
	float current = sin(UV.x * 25.0 + detail * 2.4 - TIME * 7.3);
	float stripes = smoothstep(0.46, 1.0, flux * 0.68 + current * 0.32);
	float gleam = stripes * (1.0 - smoothstep(0.53, 0.99, lane));
	float bank = smoothstep(0.61, 0.99, lane);
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = mix(vec3(0.039, 0.078, 0.074), vec3(0.275, 0.385, 0.367), 0.56 * gleam + rim * 0.36);
	ALBEDO = mix(ALBEDO, vec3(0.028, 0.05, 0.049), bank * 0.7);
	ROUGHNESS = mix(0.195, 0.51, bank);
	SPECULAR = 0.78;
	EMISSION = vec3(0.055, 0.09, 0.091) * (0.14 * gleam + 0.027);
}
