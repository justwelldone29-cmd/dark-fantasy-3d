shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_mix, depth_draw_never;
#include "res://shaders/ether.gdshaderinc"

// One mesh of advected, softly feathered world-space packets per hand.
// Rounded flame volumes, pale cores and wisps overlap as they stretch and
// curl. There is intentionally no continuous surface between the packets.
uniform float phase;
uniform float gain;
uniform float length_m;
uniform bool cold;
uniform float seed;

varying vec4 parcel;
varying float axial;

void vertex() {
	float id=round(COLOR.r*33.);
	float role=(id>=28.)?2.:((id>=22.)?1.:0.);
	float start=id<22.?id/22.:(id<28.?(id-22.)/6.:(id-28.)/6.);
	float rand0=grain(vec2(id*1.139+seed,47.41));
	float rand1=grain(vec2(id*2.85+seed,3.15));
	float g=phase*(cold?5.8:8.65)*( .86+.28*rand0)/max(length_m,.23)+start+rand1*.027;
	float life=fract(g);
	float meters=life*length_m;
	float parcel_seed=grain(vec2(id+seed,floor(g)));
	float swell=1.-exp(-meters*1.10);
	float tail=1.-smoothstep(.72,1.,life);
	float pad=clamp(length_m/.53,.34,1.);
	float roll=meters*(cold?1.19:1.75)+id*2.399+phase*(cold?2.45:3.74);
	float curl=(.04+.48*swell)*(role==0.?.62:(role==1.?1.00:1.20))*pad*(.54+parcel_seed*.57);
	vec2 orbit=vec2(cos(roll),sin(roll))*curl;
	vec2 drift=vec2(.079*sin(meters*2.62-phase*6.70+seed),
	               .064*cos(meters*3.18-phase*6.49-seed))*swell;
	// Finite transverse drift: a flame rises without divorcing from aim.
	orbit+=(drift+vec2(.026,(cold?-.12:.163)*life*life))*swell;

	float diameter=(.27+.89*swell)*(.72+.42*parcel_seed)*pad;
	if(role==1.) diameter*=1.33;
	if(role==2.) diameter=mix(.035,.105,parcel_seed)*(.73+.22*swell)*pad;
	float aspect=role==2.?mix(1.1,2.1,rand1):mix(.88,1.30,rand1);
	float turn=roll*.23+rand1*6.283;
	vec2 quad=vec2(UV.x-.5,(UV.y-.5)*aspect);
	vec2 oriented=vec2(quad.x*cos(turn)-quad.y*sin(turn),
	                   quad.x*sin(turn)+quad.y*cos(turn));

	// Local Y follows the exact wall-clipped ray. Move the card's x/y in
	// actual camera-facing metres, then project its fragments against the
	// axial range below to prevent even wide alpha edges spilling past hit.
	mat3 to_model=inverse(mat3(MODEL_MATRIX));
	vec3 camera_x=INV_VIEW_MATRIX[0].xyz;
	vec3 camera_y=INV_VIEW_MATRIX[1].xyz;
	vec3 face=to_model*((camera_x*oriented.x+camera_y*oriented.y)*diameter);
	VERTEX=vec3(orbit.x,life,orbit.y)+face;
	axial=VERTEX.y;
	float born=smoothstep(.011,.096,meters)*(1.-smoothstep(.82,1.,life));
	parcel=vec4(life,parcel_seed,role,born*(.84+.16*tail));
}

void fragment() {
	vec2 p=(UV-.5)*vec2(2.,-2.);
	float life=parcel.x,r=parcel.y,role=parcel.z;
	float qtime=phase*(cold?1.54:2.37)+r*7.7;
	vec2 twist=vec2(.13*sin(p.y*6.7+qtime*1.8),.11*sin(p.x*7.1-qtime*2.2));
	vec2 q=p+twist;
	float n0=curl(q*3.81+vec2(r*3.1,-qtime));
	float n1=curl(q*8.6+vec2(n0*1.71+qtime*.26,-qtime*1.57));
	float n2=curl(q*18.4+vec2(n1*1.39,-qtime*2.32+r*1.49));
	float ripples=.48*n0+.30*n1+.22*n2;
	float envelope=length(p*vec2(1.01,.92))+(ripples-.53)*.62;
	float fleck=1.-smoothstep(.04,.77,envelope);
	float smoke=1.-smoothstep(.09,.88,envelope);
	float core=1.-smoothstep(.02,.53,length((q+vec2(n0-.50,n1-.50)*.29)*vec2(.96,1.03)));
	float breakup=smoothstep(.20,.84,ripples+.23*core);
	float press=clamp(length_m/.66,.43,1.);
	float help_front=1.-smoothstep(.18,.48,life);
	float opacity=0.;
	float heat=0.;
	vec3 edge=vec3(.79,.095,.013), body=vec3(1.,.49,.062), heart=vec3(1.,.957,.72);
	if(cold) {
		edge=vec3(.43,.64,.78);
		body=vec3(.63,.86,.98);
		heart=vec3(.91,.985,1.);
		opacity=smoke*(.19+.23*breakup)*press;
		heat=clamp(.24+.54*core+.28*n2,0.,1.0);
	} else {
		opacity=fleck*(.19+.49*breakup)*press;
		heat=clamp(.11 + core*(.31+.37*help_front)+breakup*.48,0.,1.);
	}
	if(role==1.) {
		opacity=smoke*(.086+.12*breakup)*press;
		heat=clamp(heat*.46,0.,1.);
	}
	if(role==2.) {
		float fleck_dist=length(q*vec2(1.32,.72));
		opacity=(1.-smoothstep(.09,.67,fleck_dist))*(.36+.56*n2)*press;
		heat=.81+.18*n1;
	}

	float axial_clip=smoothstep(0.,min(.034,.12/max(length_m,.12)),axial)
	               *(1.-smoothstep(.91,1.,axial));
	float local_edge=(1.-smoothstep(.78,1.,abs(p.x)))*(1.-smoothstep(.78,1.,abs(p.y)));
	vec3 rgb=mix(edge,body,smoothstep(.105,.74,heat+breakup*.29));
	rgb=mix(rgb,heart,clamp(heat*.95,0.,.985));
	ALBEDO=rgb;
	ALPHA=axial_clip*local_edge*parcel.w*clamp(opacity*gain,0.,.67);
}
