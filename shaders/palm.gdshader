shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_mix, depth_draw_never;
#include "res://shaders/ether.gdshaderinc"

uniform vec3 tint : source_color;
uniform float phase;
uniform float gain;
uniform int element;

// Palm-sized charge. The light stays on the skin; wisps and sparks leave it.
void vertex() {
	vec3 axis=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),1.);
	MODELVIEW_MATRIX=VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0]*axis.x,INV_VIEW_MATRIX[1]*axis.y,INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
}
void fragment() {
	vec2 p=UV*2.0-1.0;
	float r=length(p);
	float a=atan(p.y,p.x+.00001);
	float hot=float(element==0);
	float frost=float(element==1);
	float shock=float(element==2);
	float t=phase*(2.9+shock*3.5);
	float wave = sin(a*3.+t*2.6+r*8.);
	float mist=curl(p*3.+vec2(wave*.45,t));
	float detail=curl(p*7.+vec2(t*.54,1.6*t)+mist*2.);
	float edge = r+(mist-.5)*.42+(detail-.5)*.23;
	float arc = exp(-abs(r-.48-.12*wave-.04*detail)*(25.+shock*18.));
	float vapor = 1.-smoothstep(.12,.78,edge);
	float core=1.-smoothstep(.08,.38,edge);
	float glint = pow(abs(cos(a*3.+frost*phase)),30.)*(1.-smoothstep(.13,.74,r))*frost;
	vec3 white=mix(vec3(.94,.99,1.),vec3(1.,.92,.52),hot);
	vec3 base = mix(tint,white,clamp(core+glint+arc*(.55+shock*.4),0.,1.));
	ALBEDO = base;
	ALPHA = clamp((vapor*.80 + core*.55 + arc*.50 + glint*.55 + .17*(1.-r))*gain,0.,1.)*(1.-smoothstep(.7,1.,r));
}
