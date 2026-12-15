shader_type spatial;
render_mode cull_disabled;
void vertex(){
	vec3 p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	float gust = sin(p.z*.6 + p.x*.3 + TIME*1.8) + .4*sin(p.z*1.3+TIME*3.2);
	VERTEX.x += max(VERTEX.y,0.)*.65*gust;
	COLOR = vec4(mix(vec3(.036,.054,.018),vec3(.24,.27,.11),clamp(VERTEX.y,0.,1.)),1.);
}
void fragment(){ALBEDO=COLOR.rgb;ROUGHNESS=.96;}
