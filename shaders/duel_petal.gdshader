// SPDX-License-Identifier: CC0-1.0
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, shadows_disabled;

varying vec4 pulse;

void vertex() {
	pulse = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 p=UV;
	float center=1.-smoothstep(.01,.13,abs(p.x-.5));
	float branch=pow(.5+.5*cos(p.y*47.+22.*abs(p.x-.5)),17.);
	float ribs=center*.28+branch*.07;
	float fade=smoothstep(.17,.48,p.y);
	vec3 root=vec3(.20,.015,.029);
	vec3 tip=mix(vec3(.69,.049,.10),vec3(.97,.28,.078),pulse.y);
	ALBEDO=mix(root,tip,fade)+vec3(.65,.20,.071)*ribs;
	ROUGHNESS=.57;
	EMISSION=tip*(.06+pulse.x*.27+ribs*.23);
}
