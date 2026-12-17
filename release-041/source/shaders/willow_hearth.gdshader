shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_mix;

// Three small hearth sprites share one draw, using a moving noise field
// instead of separate opaque cone flames or a screen texture.
varying float phase;
float he_hash(vec2 x) {
	vec3 p=fract(vec3(x.xyx)*.1031);
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
float he_noise(vec2 x) {
	vec2 i=floor(x), f=fract(x);
	f=f*f*(3.-2.*f);
	return mix(mix(he_hash(i),he_hash(i+vec2(1.,0.)),f.x),
		mix(he_hash(i+vec2(0.,1.)),he_hash(i+vec2(1.)),f.x),f.y);
}
void vertex() {
	vec3 anchor=MODEL_MATRIX[3].xyz;
	vec3 right=normalize(vec3(INV_VIEW_MATRIX[0].x,0.,INV_VIEW_MATRIX[0].z));
	phase=INSTANCE_CUSTOM.x;
	vec3 q=anchor+right*VERTEX.x*.68+vec3(0.,VERTEX.y*.58,0.);
	POSITION=PROJECTION_MATRIX*VIEW_MATRIX*vec4(q,1.);
}
void fragment() {
	float y=1.-UV.y;
	float t=TIME+phase*6.37;
	float wind=(he_noise(vec2(t*1.78,y*2.7+phase))-.5)*y*.26;
	float x=(UV.x-.5)*2.-wind;
	float wide=.79*(1.-y*.82);
	float body=1.-smoothstep(wide*.37,wide,abs(x));
	float n=he_noise(vec2(x*3.23+y*2.07,y*7.1-t*6.07));
	float cut=he_noise(vec2(x*7.9+phase*4.3,y*3.3-t*4.36));
	float front=smoothstep(.22,.74,n*.72+cut*.28);
	float weight=body*(1.-smoothstep(.77,1.0,y))*smoothstep(.01,.13,y);
	float spots=weight*smoothstep(.24,.74,front+.23*(1.-y));
	float white=smoothstep(.48,.84,spots)*(1.-smoothstep(.05,.67,y));
	vec3 orange=mix(vec3(.83,.19,.04),vec3(1.,.51,.115),spots);
	ALBEDO=mix(orange,vec3(1.,.82,.38),white*.81);
	ALPHA=spots*.93;
}
