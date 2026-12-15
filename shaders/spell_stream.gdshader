shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_mix, depth_draw_never;
#include "res://shaders/ether.gdshaderinc"

// A view-facing strip connecting the live palm and the current ray contact.
// Independent fronts peel away from the core, rather than a solid laser cone.
uniform float phase;
uniform float gain;
uniform float length_m;
uniform bool cold;
varying vec2 coord;

void vertex() {
	coord=vec2(VERTEX.x*2.0,VERTEX.y+0.5);
	VERTEX.x *= 0.095 + 0.905*pow(coord.y,0.79);
}
void fragment() {
	float t=coord.y;
	float u=coord.x;
	float speed = cold ? 5.3 : 8.6;
	float travel = t*length_m*1.65-phase*speed;
	float a = curl(vec2(u*2.6+t,travel));
	float b = curl(vec2(u*6.4-a*1.6,travel*2.3+a*1.6));
	float c = curl(vec2(u*12.7+b*1.3,travel*3.1));
	float swirls = a*.46+b*.34+c*.2;
	float center = .21*sin(11.0*t-phase*7.0) + (a-.5)*.51;
	float lane = abs(u-center);
	float fuel = (1.0-smoothstep(.04,.96,lane))*(1.0-smoothstep(.71,1.19,t+.34*(1.0-b)));
	float heat = smoothstep(.19,.89,swirls*1.06+fuel*.49);
	float core = smoothstep(.42,.93,1.0-lane) * (.78-.56*t);
	float veil = smoothstep(.12,.64,swirls + fuel*.69-.33) * fuel;
	float opacity = max(veil,core*.84)*(1.-smoothstep(.58,.98,t+.12*a));
	vec3 edge = cold ? vec3(.12,.39,.61) : vec3(.70,.105,.015);
	vec3 body = cold ? vec3(.46,.79,.96) : vec3(1.,.43,.045);
	vec3 heart = cold ? vec3(.91,.995,1.) : vec3(1.,.945,.61);
	vec3 tone = mix(edge,body,smoothstep(.14,.83,heat));
	tone = mix(tone,heart,smoothstep(.41,.97,heat*core+heat*.28));
	if (cold) {
		float ice = smoothstep(.65,.94,b+.3*a-.28*lane)*.56;
		tone=mix(tone,vec3(.94,1.,1.),ice);
		opacity*=.72;
	}
	ALBEDO=tone;
	ALPHA = clamp(opacity*gain*1.25,0.,1.)*(1.-smoothstep(.88,1.,abs(u)))*(1.-smoothstep(.94,1.,t));
}
