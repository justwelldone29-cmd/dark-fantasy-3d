shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
varying float height;
void vertex() {
	height = VERTEX.y + .5;
	float t = TIME*9.0 + MODEL_MATRIX[3].x*4. + MODEL_MATRIX[3].z;
	VERTEX.x += height*height*(sin(t)*.32+sin(t*2.7)*.11);
	VERTEX.y += height*.14*sin(t*1.72);
	VERTEX.z += height*height*cos(t)*.24;
}
void fragment() {
	ALBEDO = mix(vec3(2.,1.4,.51),vec3(1.,.14,.015),height);
	ALPHA = 1.-smoothstep(.48,1.,height);
}
