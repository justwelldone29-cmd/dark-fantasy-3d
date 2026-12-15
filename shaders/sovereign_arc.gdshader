shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_add, depth_draw_never;
#include "res://shaders/ether.gdshaderinc"
uniform float phase;
uniform float length_m;
void fragment() {
	float x=UV.x*2.-1.;
	float z=UV.y;
	float pulse=phase*7.7-z*length_m*.71;
	float shock = curl(vec2(pulse*1.65,z*length_m*3.8));
	float swell = .82+.18*sin(2.8*pulse);
	float lift = sin(z*length_m*3.2-phase*14.4)*.16 + (shock-.5)*.19;
	float d=abs(x-lift);
	float centre = 1.-smoothstep(.019,.22,d);
	float halo = (1.-smoothstep(.10,.86,d))*swell;
	float thread = curl(vec2((x+lift)*6.8+phase*2.,pulse*2.7));
	float sparks = smoothstep(.54,.87,thread)*halo*(.72+.23*shock);
	float helix = 1.-smoothstep(.018,.12,abs(x-sin(pulse*3.8+2.2*shock)*.57));
	vec3 rim=mix(vec3(.19,.16,.91),vec3(.32,.59,1.),shock);
	ALBEDO=mix(rim,vec3(.92,.97,1.),smoothstep(.07,.90,centre));
	float tips = smoothstep(0.,.061,z)*(1.-smoothstep(.94,1.003,z));
	ALPHA=clamp(centre*.96+sparks*.74+halo*.17+helix*.22,0.,1.)*tips*(1.-smoothstep(.72,.99,abs(x)));
}
