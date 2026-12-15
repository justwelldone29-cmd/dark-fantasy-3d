shader_type spatial;
render_mode cull_disabled, shadows_disabled, fog_disabled;
#include "res://shaders/ether.gdshaderinc"
varying vec3 crystal;
void vertex() {
	crystal=VERTEX;
}
void fragment() {
	vec2 st=vec2(crystal.x*.95+crystal.z*.72,crystal.y*2.8);
	float etch=curl(st*vec2(2.3,7.6));
	float h = st.x*12.+st.y*3.9+etch*3.;
	float cleft = 1.-smoothstep(.018,.09,abs(fract(h)-.5));
	float growth=curl(st*5.1+vec2(etch,0.));
	float dense_pow=smoothstep(.25,.9,growth+cleft*.47);
	float sheer=pow(1.-abs(dot(NORMAL,VIEW)),2.2);
	vec3 deep=vec3(.071,.22,.45);
	vec3 milk=vec3(.45,.85,.96);
	float vein=.38+.40*dense_pow+.26*sheer;
	ALBEDO=mix(deep,milk,vein);
	ROUGHNESS=.35;
	METALLIC=.21;
	SPECULAR=.54;
	float bead=smoothstep(.21,.53,crystal.y)+smoothstep(.46,.26,abs(crystal.x))*.16;
	EMISSION=mix(vec3(.027,.144,.252),vec3(.29,.70,.91),clamp(cleft*.24+sheer*.34+bead*.35+growth*.16,0.,1.))*.82;
}
