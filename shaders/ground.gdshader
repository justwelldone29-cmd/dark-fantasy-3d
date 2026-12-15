shader_type spatial;
uniform sampler2D powder : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D powder_normal : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D powder_rough : repeat_enable, filter_linear_mipmap;
uniform sampler2D powder_height : repeat_enable, filter_linear_mipmap;
uniform sampler2D granite : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D rock_normal : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D grit : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grit_normal : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec3 p;
varying vec3 n;
void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	n = NORMAL;
}
void fragment() {
	vec2 xz = p.xz;
	vec2 skin = xz*.38 + p.y*.055;
	vec3 snow = texture(powder,skin).rgb;
	vec3 earth = texture(grit,skin*.86).rgb;
	float grains = texture(powder_height,skin).r;
	float patches = texture(powder_height,xz*.055).r;
	float ridge = texture(granite,xz*.08).r;
	vec2 cliff_uv = vec2(p.x*.62+p.z*.73,p.y*.86+p.x*.18);
	vec3 cliff = texture(granite,cliff_uv*.165).rgb;
	vec3 rock = mix(cliff,texture(granite,skin*.54).rgb,smoothstep(.57,.98,n.y));
	float road = abs(p.x-(2.3*sin(p.z*.135)-p.z*.18));
	float verge = smoothstep(.15,2.3,road + .95*grains+ridge*1.3-.9);
	float damp = smoothstep(.17,.8,patches+grains*.2);
	float snowline = .60 + (1.-verge)*.13 - clamp(p.y*.026,-.07,.5);
	float drift = smoothstep(snowline-.085,snowline+.09,patches*.57+grains*.32+ridge*.4+verge*.16);
	float top = smoothstep(.55,.88,n.y+(cliff.r-.4)*.43);
	float blanket = top*drift;
	vec3 path = mix(rock*.64,earth*vec3(.75,.59,.53),smoothstep(.72,.96,n.y) * (.58+.4*grains));
	vec3 white = mix(snow,vec3(.86,.87,.88),.3)*(.74+.26*damp);
	ALBEDO = mix(path,white,blanket);
	ROUGHNESS = mix(.86,max(.79,texture(powder_rough,skin).r),blanket);
	vec3 rough = mix(texture(rock_normal,skin).rgb,texture(grit_normal,skin*.86).rgb,smoothstep(.62,.95,n.y));
	NORMAL_MAP = mix(rough,texture(powder_normal,skin).rgb,blanket);
	NORMAL_MAP_DEPTH = mix(.85,.47,blanket);
	SPECULAR = .16;
}
