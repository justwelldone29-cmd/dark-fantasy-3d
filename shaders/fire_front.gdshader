shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_mix, depth_draw_never;
#include "res://shaders/ether.gdshaderinc"
uniform float age;
uniform float seed;
uniform float span;
varying float height;

void vertex() {
	height=VERTEX.y+.5;
	float ruffle=sin(UV.x*125.66+age*7.)*.035+sin(UV.x*43.98-age*4.)*.044;
	VERTEX.xz*=1.+ruffle*(.6+height)+.031*sin(height*8.+UV.x*92.+age*4.)-.11*height*height;
	VERTEX.y+=ruffle*height;
}
void fragment() {
	float y=height;
	float t=age*6.;
	float w=UV.x*span+seed;
	float draft=curl(vec2(w*.46,2.9*y-t));
	float a=curl(vec2(w+draft*1.8,5.6*y-t*1.43));
	float b=curl(vec2(w*2.7+a*1.1,11.4*y-t*2.2));
	float c=curl(vec2(w*7.7+b*1.1,23.*y-t*3.1));
	float field=.27*draft+.30*a+.25*b+.18*c;
	float flame = smoothstep(.16,.60,field-(y-.34)*.68+(.3-age*.35)*.26);
	float heat = smoothstep(.18,.88,field*1.34+.17-y*.83);
	vec3 fire = mix(vec3(.77,.10,.021),vec3(1.,.52,.083),smoothstep(.08,.55,heat));
	fire = mix(fire,vec3(1.,.967,.77),smoothstep(.48,.97,heat));
	ALBEDO=fire;
	ALPHA = flame*(1.-smoothstep(.41,1.,age))*(1.-smoothstep(.66,1.,y))*smoothstep(.10,.42,y+.18*(field-.4));
}
