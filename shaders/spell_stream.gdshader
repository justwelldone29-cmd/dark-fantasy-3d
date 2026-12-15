shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled, blend_add, depth_draw_never;

// Turbulent hot core under the separately lit smoke and sparks. The cone
// geometry is soft-masked so there is no hard outline or screen dependency.
uniform vec4 hot : source_color = vec4(1.0, 0.26, 0.04, 1.0);
uniform vec4 pale : source_color = vec4(1.0, 0.81, 0.36, 1.0);
uniform float visual_time = 0.0;
uniform float opacity = 0.0;
uniform float noise_rate = 13.0;
varying float axial;

float hash2(vec2 xy) {
	vec3 v = fract(vec3(xy.xyx) * 0.1031);
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float fog_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1,0)), f.x),
		mix(hash2(i + vec2(0,1)), hash2(i + vec2(1,1)), f.x), f.y);
}

void vertex() {
	axial = clamp(VERTEX.y + 0.5, 0.0, 1.0);
	float bulge = sin(axial * 15.0 - visual_time * noise_rate * 0.48);
	VERTEX.xz *= (0.66 + 0.28 * sin(axial * 2.7)) * (1.0 + bulge * 0.17);
}

void fragment() {
	float t = visual_time * noise_rate;
	float base = fog_noise(vec2(UV.x * 10.1 + axial * 3.2, axial * 10.0 - t * 0.80));
	float eddies = fog_noise(vec2(UV.x * 20.2 - axial * 4.7 - base * 2.8, axial * 17.0 - t * 1.47));
	float hot_plume = smoothstep(0.39, 0.83, base * 0.74 + eddies * 0.48);
	float fade_out = 1.0 - smoothstep(0.63, 1.0, axial + eddies * 0.22);
	float edge = smoothstep(0.04, 0.58, abs(dot(normalize(NORMAL), normalize(VIEW))));
	ALBEDO = mix(hot.rgb, pale.rgb, smoothstep(0.29, 0.88, hot_plume) * 0.78);
	ALPHA = hot_plume * edge * fade_out * smoothstep(0.0, 0.07, axial) * opacity;
}
