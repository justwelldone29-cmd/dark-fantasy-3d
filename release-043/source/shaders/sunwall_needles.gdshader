shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform sampler2D needle_color : source_color, filter_linear_mipmap,repeat_disable;
uniform sampler2D needle_normal : hint_normal, filter_linear_mipmap,repeat_disable;
uniform bool spruce;
varying float h;

void vertex(){
	vec3 x=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	h=smoothstep(.70,16.9,VERTEX.y);
	float gust=sin(TIME*1.11+x.z*.133+x.x*.102)+.48*cos(TIME*1.91+x.x*.92);
	float flutter=.31*sin(TIME*2.15+dot(x.xz,vec2(.81,.85)));
	float scale=mix(.083,.070,float(spruce));
	VERTEX.x+=(gust+flutter)*h*scale;
	VERTEX.z+=.049*cos(TIME*1.35+x.x*.35+x.z*.26)*h;
}

void fragment(){
	vec4 c=texture(needle_color,UV);
	if(c.a < .401)discard;
	vec3 up=(VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz;
	NORMAL=normalize(mix(FRONT_FACING?NORMAL:-NORMAL,up,.30));
	NORMAL_MAP=texture(needle_normal,UV).rgb;
	NORMAL_MAP_DEPTH=.43;
	vec3 texel=pow(max(c.rgb,vec3(.002)),vec3(.68));
	float fresh=smoothstep(.02,.16,c.g-c.r*.49);
	vec3 dye=mix(vec3(.94,1.08,.96),vec3(1.01,1.36,.97),fresh);
	vec3 card_occlusion=mix(vec3(.58),COLOR.rgb,.72);
	ALBEDO=texel*dye*card_occlusion*mix(vec3(.95,1.04,.99),vec3(1.14,1.15,.99),h);
	BACKLIGHT=ALBEDO*.23;
	EMISSION=ALBEDO*vec3(.28,.31,.19);
	ROUGHNESS=.93;
}
