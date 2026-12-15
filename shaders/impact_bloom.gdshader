shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, blend_mix;
#include "res://shaders/ether.gdshaderinc"
uniform float age;
uniform float phase;
void fragment() {
	vec2 p=UV*2.-1.;
	float d=length(p);
	float turn=sin(phase*2.87+age*4.7)*.75;
	float t=age*2.8;
	vec2 e=vec2(turn*.5,-t);
	float a=curl(p*1.8+vec2(phase)+e);
	float b=curl(p*4.6+vec2(a*1.9,-t*1.43)+phase*.5);
	float f=curl(p*9.4+vec2(a*1.3,b*1.5-t*2.6)+turn);
	float w=.40*a+.39*b+.21*f;
	float fade=1.-smoothstep(.3,.95,age);
	float edge=1.-smoothstep(.62,1.001,d+(.4-w)*.67);
	float flame=smoothstep(.23,.71,w+(.73-d)*.51)*fade;
	float core=pow(flame,2.);
	float heat=clamp(flame*.76+.17*a+.24*core-age*.32,0.,1.);
	vec3 soot=mix(vec3(.12,.073,.045),vec3(.29,.14,.075),b);
	vec3 fire=mix(vec3(.82,.137,.019),vec3(1.,.53,.074),smoothstep(.29,.83,heat));
	fire=mix(fire,vec3(1.,.905,.53),smoothstep(.69,.99,heat)*(1.-smoothstep(.14,.57,age)));
	vec3 tone=mix(soot,fire,smoothstep(.09,.38,flame));
	ALBEDO=tone;
	ALPHA=edge*(.79*flame+.32*smoothstep(.14,.82,age)*(1.-age))*(1.-smoothstep(.72,1.,d));
}
