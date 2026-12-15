shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, blend_mix, depth_draw_never;

uniform vec3 ink : source_color;
uniform float charge;
uniform bool lane;
uniform float burst;

float line(float d, float half_width) {
	float aa = max(fwidth(d),.003);
	return 1.0-smoothstep(half_width,half_width+aa,abs(d));
}

void fragment() {
	vec2 p = (UV-.5)*2.;
	float r=lane ? abs(p.x) : length(p);
	if (max(abs(p.x),abs(p.y))>1.) discard;
	float a=atan(p.y,p.x+.00001);
	float wave=mix(.06,.97,charge);
	float edge=line(r-.97,.018)+.60*line(r-.83,.007);
	float boundary=1.-smoothstep(.97,1.,r);
	float pattern;
	if (lane) {
		pattern=.65*line(p.x,.02)+.52*line(abs(fract(p.y*4.+charge*2.)-.5)-.28*r,.028);
	} else {
		// Nested triangles, rotating in opposite directions inside the fixed danger ring.
		float k=2.0943951;
		float t1=cos(mod(a+.75*charge,k)-k*.5)*r;
		float t2=cos(mod(a+1.0471976-.75*charge,k)-k*.5)*r;
		pattern=.6*line(t1-.405,.008)+.6*line(t2-.405,.008);
		pattern+=.7*line(sin(a*12.+charge*3.),.08)*smoothstep(.82,.88,r);
	}
	float pulse = line(r-wave,.026)+.33*exp(-abs(r-wave)*10.);
	float glyph = (pattern*.68+edge+(.12+.26*charge)+pulse*.71)*boundary;
	ALBEDO=mix(ink,vec3(1.,.86,.94),min(1.,.42*edge+.27*pulse+burst));
	ALPHA=clamp(glyph*(.8+.2*charge)+burst*boundary,0.,1.);
}
