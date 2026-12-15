// Value noise shared by the plume, the hand corona and the blast front.
// No screen/depth reads or new texture dependencies on mobile.
float grain(vec2 p) {
	vec3 v = fract(vec3(p.xyx) * vec3(0.1031,0.1030,0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x+v.y)*v.z);
}
float curl(vec2 p) {
	vec2 i=floor(p);
	vec2 f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(grain(i),grain(i+vec2(1,0)),f.x),
	           mix(grain(i+vec2(0,1)),grain(i+vec2(1,1)),f.x),f.y);
}
