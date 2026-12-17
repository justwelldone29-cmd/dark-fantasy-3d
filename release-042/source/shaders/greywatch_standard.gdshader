shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D weave : source_color, filter_linear_mipmap, repeat_enable;

void vertex(){
	float t=UV.y;
	float phase=TIME*1.45+UV.x*5.8+MODEL_MATRIX[3].x*.37+VERTEX.x*.31;
	VERTEX.z+=(sin(phase+t*3.8)*.111+sin(phase*1.61-t*5.2)*.054)*t*t;
	VERTEX.x+=sin(phase-t*.7)*t*t*.027;
}

void fragment(){
	vec2 uv=UV;
	float grain=texture(weave,uv*vec2(4.7,7.1)).r;
	float fibres=sin(uv.x*355.)*sin(uv.y*530.)*.035;
	float narrow=min(uv.x,1.-uv.x);
	float hem=(1.-smoothstep(.046,.070,abs(narrow-.056)))*smoothstep(.025,.11,1.-uv.y);
	float fold=.8+.23*cos(uv.x*19.0+.92*sin(uv.y*3.5));
	vec2 mark=vec2(uv.x-.5,(uv.y-.435)*1.3);
	float ward=1.-smoothstep(.016,.029,abs(mark.x-abs(mark.y+.046)*.74));
	ward=max(ward,1.-smoothstep(.034,.052,abs(mark.x+abs(mark.y+.026)*.72)));
	ward*=(1.-smoothstep(.15,.20,abs(mark.y)))*(1.-smoothstep(.11,.162,abs(mark.x)));
	float stroke=(1.-smoothstep(.013,.025,abs(mark.x)))*(1.-smoothstep(.12,.18,abs(mark.y)));
	float dye=max(ward*.78,max(stroke,.76*hem))*(.78+.22*grain);
	vec3 faded=vec3(.105,.191,.210)*COLOR.rgb;
	vec3 gold=vec3(.52,.39,.245)*COLOR.rgb;
	ALBEDO=mix(faded,gold,dye)*(.72+grain*.51+fibres)*fold;
	ROUGHNESS=.93;
	SPECULAR=.17;
}
