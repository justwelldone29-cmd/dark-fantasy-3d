shader_type spatial;
render_mode cull_disabled;
uniform sampler2D needles : source_color, filter_linear_mipmap,repeat_disable;
varying float dust;
void vertex(){
	vec3 p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	VERTEX.x += UV.x*(sin(TIME*1.6+p.z*.36)+sin(TIME*.75+p.y*.23))*.023;
	dust = clamp(.15 + .16*sin(p.y*8.6+p.x*.63) + .11*cos(p.z*4.8) + .022*p.y,0.,.75);
}
void fragment(){
	vec4 leaf = texture(needles,UV);
	if(leaf.a < .36) discard;
	vec3 green = leaf.rgb * vec3(.38,.47,.42);
	ALBEDO = mix(green,vec3(.51,.55,.57),dust*smoothstep(.12,.48,leaf.g))*COLOR.rgb;
	NORMAL = normalize(mix(FRONT_FACING ? NORMAL : -NORMAL, (VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz, .46));
	ROUGHNESS = .92;
	SPECULAR = .1;
}
