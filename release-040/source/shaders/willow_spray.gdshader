shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_mix;

// One small MultiMesh, transparent local mist only after water hits a lip.
// No screen/depth texture and no additional material samplers.
uniform vec4 mist_tint : source_color=vec4(.72,.80,.76,.32);
varying float seed;
varying float release;
varying float opacity;

float willow_hash(vec2 x) {
	vec3 p=fract(vec3(x.xyx)*.1031);
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
float willow_noise(vec2 x) {
	vec2 i=floor(x), f=fract(x);
	f=f*f*(3.-2.*f);
	return mix(mix(willow_hash(i),willow_hash(i+vec2(1.,0.)),f.x),
		mix(willow_hash(i+vec2(0.,1.)),willow_hash(i+vec2(1.)),f.x),f.y);
}
void vertex() {
	seed=INSTANCE_CUSTOM.x;
	float age=fract(TIME*mix(.19,.31,seed)+INSTANCE_CUSTOM.y);
	release=age;
	vec3 spot=MODEL_MATRIX[3].xyz+vec3(-age*(.49+seed*.81),age*(.30+seed*.61),sin(seed*18.6+age*1.67)*age*.48);
	float radius=INSTANCE_CUSTOM.z*(.67+age*.63);
	float d=distance(spot,INV_VIEW_MATRIX[3].xyz);
	opacity=smoothstep(.01,.22,age)*(1.-smoothstep(.53,1.,age))*
		smoothstep(.75,2.6,d)*(1.-smoothstep(27.,43.,d))*INSTANCE_CUSTOM.w;
	vec3 world=spot+INV_VIEW_MATRIX[0].xyz*VERTEX.x*radius*1.85+INV_VIEW_MATRIX[1].xyz*VERTEX.y*radius;
	POSITION=PROJECTION_MATRIX*VIEW_MATRIX*vec4(world,1.);
}
void fragment() {
	vec2 at=UV*2.-1.;
	float soft=1.-smoothstep(.13,1.,length(at));
	vec2 phase=vec2(seed*19.6,seed*33.1)+vec2(-release*.72,release*1.34);
	float turbulence=willow_noise(at*2.8+phase)*.71+willow_noise(at*5.2-phase*.7)*.29;
	ALBEDO=mist_tint.rgb;
	ALPHA=mist_tint.a*opacity*soft*soft*smoothstep(.13,.72,turbulence);
}
