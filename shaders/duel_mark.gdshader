// SPDX-License-Identifier: CC0-1.0
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_mix, depth_draw_never;

uniform vec3 ink : source_color = vec3(.96,.54,.24);
uniform int pattern = 0; // 0 radial, 1 lane, 2 fan
uniform float angle = 1.0; // exact half-angle measured from forward
uniform float charge = 0.0;
uniform float flash = 0.0;
uniform float presence = 1.0;

float line(float d, float width) {
	return 1.0-smoothstep(width,width+max(.001,fwidth(d)),abs(d));
}

void fragment() {
	vec2 p=(UV-.5)*2.;
	float r=length(p);
	float a=atan(p.x,p.y+.00001);
	float d=r;
	if (pattern==1) d=max(abs(p.x),abs(p.y));
	if (pattern==2) d=max(r,abs(a)/angle);
	if (d>1.0) discard;

	float outline=line(d-.966,.014);
	float inside=1.-smoothstep(.97,1.,d);
	float veins=0.;
	float beat=1.;
	if (pattern==1) {
		float tooth=fract(p.y*4.-charge*2.0);
		veins=.6*line(abs(p.x)-(.28+tooth)*.54,.022)*smoothstep(.08,.33,tooth);
		beat=1.-abs(p.y-(2.*charge-1.));
	} else if (pattern==2) {
		veins=.85*line(sin(a*11.5),.09)*smoothstep(.14,.28,r) + .57*line(r-.7,.012);
		beat=1.-abs(r-charge);
	} else {
		// Nested eight-leaf rosettes.
		float leaf = .64+.145*cos(a*8.+r*.85);
		veins = .8*line(r-leaf,.015)+.42*line(r-(.37+.11*cos(a*8.+.42)),.014);
		beat=1.-abs(r-charge);
	}
	float pulse = pow(clamp(beat,0.,1.),18.);
	float fill=(.11+.18*charge)*inside;
	ALBEDO=mix(ink,vec3(1.,.88,.66),min(.91,.42*outline+.38*pulse+.65*flash));
	ALPHA=presence*clamp(fill+.88*outline+.35*veins+.62*pulse+.66*flash,0.,1.);
}
