shader_type spatial;
render_mode cull_disabled;
uniform sampler2D ripples : hint_normal, repeat_enable, filter_linear_mipmap;
varying vec2 world;
void vertex(){
	world = (MODEL_MATRIX*vec4(VERTEX,1.)).xz;
	VERTEX.y += .035*sin(world.x*3.+world.y+TIME*2.);
}
void fragment(){
	vec3 a=texture(ripples,world*.134+vec2(.01,-.05)*TIME).rgb;
	vec3 b=texture(ripples,world.yx*.22-vec2(.025,.01)*TIME).rgb;
	NORMAL_MAP=mix(a,b,.44);
	NORMAL_MAP_DEPTH=.61;
	float rim=pow(1.-clamp(dot(VIEW,NORMAL),0.,1.),3.);
	ALBEDO=mix(vec3(.026,.108,.13),vec3(.3,.4,.45),rim);
	ROUGHNESS=.21;
	SPECULAR=.8;
}
