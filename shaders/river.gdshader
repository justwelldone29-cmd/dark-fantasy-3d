shader_type spatial;
render_mode cull_disabled, depth_prepass_alpha;
uniform sampler2D ripple: hint_normal, repeat_enable, filter_linear_mipmap;
uniform bool falls = false;
varying vec3 pos;
void vertex(){
	pos = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	if(!falls) VERTEX.y += .035*sin(pos.z*2.7 + TIME*1.6)+.018*cos(pos.x*3.1-TIME*1.3);
}
void fragment(){
	vec2 uv = falls ? pos.xy*vec2(.55,.14) : pos.xz*.19;
	float t = TIME * (falls ? 1.5 : -.18);
	vec3 r = texture(ripple,uv+vec2(.02*t,t)).xyz;
	vec3 s = texture(ripple,uv*1.66+vec2(.16*t,t*.7)).xyz;
	float fresnel = pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),3.);
	ALBEDO = mix(vec3(.016,.095,.102),vec3(.43,.58,.63),falls ? r.g : fresnel);
	ROUGHNESS = .18;
	SPECULAR = .9;
	NORMAL_MAP = (r+s)*.5;
	NORMAL_MAP_DEPTH = falls ? 1.2 : .43;
	ALPHA = falls ? .8 : .68+fresnel*.28;
}
