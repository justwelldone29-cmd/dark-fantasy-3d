// SPDX-License-Identifier: CC0-1.0
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, fog_disabled, shadows_disabled, depth_draw_never;

uniform vec3 ink : source_color = vec3(1.0,.48,.12);
uniform float life : hint_range(0.,1.) = 0.0;
uniform float drift = 0.0;

void fragment() {
	float u=UV.x;
	float v=UV.y;
	float head=smoothstep(.04,.31,u)*(1.-smoothstep(.86,1.,u));
	float tooth=.85+.15*sin(u*55.+drift)+.08*cos(u*123.-drift*2.);
	float edge=.22+.12*sin(3.14159*u);
	float center=exp(-abs(v-edge)*(18.+13.*u));
	float sheen=exp(-abs(v-edge-.16)*9.)*.58;
	float fringe=smoothstep(.0,.11,v)*(1.-smoothstep(.45,1.,v));
	ALBEDO=mix(ink,vec3(1.,.95,.76),center*.71);
	ALPHA=max(0.,life)*head*(center*.91+sheen+fringe*.34)*tooth;
}
