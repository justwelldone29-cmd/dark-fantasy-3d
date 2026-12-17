shader_type spatial;
render_mode blend_mix, depth_draw_opaque, diffuse_burley;
uniform sampler2D worn_stone : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D worn_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D wear : hint_default_white, filter_linear_mipmap, repeat_enable;

float hash12(vec2 v){
	return fract(sin(dot(v,vec2(123.3,36.73)))*4375.751);
}
float grain(vec2 p){
	vec2 a=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash12(a),hash12(a+vec2(1.,0.)),f.x),
		mix(hash12(a+vec2(0.,1.)),hash12(a+vec2(1.,1.)),f.x),f.y);
}

void fragment(){
	vec2 p=UV2;
	float broad=grain(p*vec2(.76,.38));
	float fine=grain(p*1.83+vec2(8.7,3.8));
	vec3 stone=texture(worn_stone,UV).rgb;
	vec3 mask=texture(wear,UV).rgb;
	float edge=COLOR.a+(broad-.5)*.49+(fine-.5)*.24;
	float road=COLOR.a*smoothstep(.109,.54,edge);
	float salted=(1.-smoothstep(.41,.70,broad))*smoothstep(.36,.92,fine)*.18;
	vec3 base=stone*mix(vec3(.86,.88,.84),vec3(1.13,1.14,1.10),fine);
	base=mix(base,vec3(.49,.53,.55),salted);
	ALBEDO=base;
	NORMAL_MAP=texture(worn_normal,UV).rgb;
	NORMAL_MAP_DEPTH=.62;
	ROUGHNESS=mix(.79,.99,mask.g);
	AO=mix(.83,1.,mask.r);
	AO_LIGHT_AFFECT=.28;
	SPECULAR=.16;
	ALPHA=clamp(road*(.78+.22*smoothstep(.43,.86,mask.r)),0.,1.);
}
