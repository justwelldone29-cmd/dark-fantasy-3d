shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never, blend_mix;
#include "res://shaders/ether.gdshaderinc"

uniform float age;
uniform bool surface;
varying vec3 world;
varying float field_y;
void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	field_y=UV.y;
}

void fragment() {
	float y = field_y;
	// World sampling ties the wrinkles to the ground, rather than stretching
	// lines along a growing cylinder. The front rolls back into its own wake.
	float advect=age*3.47+UV.x*.46;
	float a = curl(world.xz*.91+vec2(y*1.3,-age*.48));
	float b = curl(world.xz*2.61+vec2(a*1.5,-advect+y*2.7));
	float c = curl(world.xz*5.8+vec2(b*1.39,advect+y*3.8));
	float folds=.23*a+.39*b+.38*c;
	float split=curl(world.xz*1.67+vec2(.3,age*1.03));
	float curls=.58+.42*smoothstep(.43,.76,split);
	float progress = smoothstep(0.,.066,age)*(1.-smoothstep(.55,1.,age));
	if (surface) {
		float centre = .26+.4*a;
		float hem = smoothstep(0.,.23,y)*(1.-smoothstep(.55,1.,y));
		float ridge = .57+folds*.75-.43*abs(centre-y);
		float hot=smoothstep(.66,1.0,ridge)*hem;
		vec3 bottom=mix(vec3(.51,.075,.014),vec3(1.,.47,.065),smoothstep(.12,.57,hot));
		ALBEDO=mix(bottom,vec3(1.,.74,.26),smoothstep(.47,1.,hot));
		ALPHA=hot*progress*.84;
	} else {
		float tongues = smoothstep(.29,.69,folds-y*.27+.22);
		float break_edge = smoothstep(.10,.28,y)*(1.-smoothstep(.37,.96,y+(1.-a)*.22));
		float fever = smoothstep(.24,.84,folds+.31-y*.73);
		vec3 edge = mix(vec3(.56,.068,.012),vec3(1.,.39,.041),smoothstep(.08,.58,fever));
		ALBEDO=mix(edge,vec3(1.,.89,.55),smoothstep(.53,.96,fever));
		ALPHA=tongues*break_edge*progress*.88*curls;
	}
}
