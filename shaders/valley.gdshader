shader_type spatial;
uniform sampler2D earth : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_map : filter_linear_mipmap, repeat_enable;
varying vec3 world;
varying float slope;
void vertex(){
	world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	slope = NORMAL.y;
}
void fragment(){
	vec2 p = world.xz * .39 + vec2(.05,.18) * world.y;
	vec3 floor_tex = texture(earth,p).rgb;
	vec3 boulder = texture(stone,p * .63).rgb;
	float rubble = 1. - smoothstep(.60,.95,slope);
	float snow = smoothstep(9.,19.,world.y + boulder.r*8. - rubble*12.);
	float wet = 1.-smoothstep(-.7,-.05,world.y);
	ALBEDO = mix(mix(floor_tex*vec3(.62,.63,.54), boulder*.57, max(rubble,wet)), vec3(.63,.75,.86)*(.8+.5*boulder.r),snow);
	ROUGHNESS = mix(texture(roughness_map,p).r,.28,wet);
	NORMAL_MAP = texture(detail,p).rgb;
	NORMAL_MAP_DEPTH = .7 - snow*.4;
}
