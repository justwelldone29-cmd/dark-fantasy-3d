shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D ripples : hint_normal, filter_linear_mipmap, repeat_enable;
varying vec3 world_pos;
varying float decline;

void vertex() {
	world_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	decline=1.-abs(normalize(MODEL_NORMAL_MATRIX*NORMAL).y);
	// Upstream +X; the animation rides down the same channel as UV.y.
	float depth = smoothstep(.015,.23,min(UV.x,1.-UV.x));
	VERTEX.y += .011*sin(UV.y*23.+UV.x*8.+TIME*4.5)*depth;
}

float water_hash(vec2 x) {
	vec3 p=fract(vec3(x.xyx)*.1031);
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}
float water_noise(vec2 x) {
	vec2 i=floor(x), f=fract(x);
	f=f*f*(3.-2.*f);
	return mix(mix(water_hash(i),water_hash(i+vec2(1.,0.)),f.x),
		mix(water_hash(i+vec2(0.,1.)),water_hash(i+vec2(1.)),f.x),f.y);
}

void fragment() {
	float side=abs(UV.x*2.-1.);
	float dip=smoothstep(.04,.44,decline);
	float traveled=TIME*mix(.37,.84,dip);
	vec2 sheet=vec2(UV.x*5.2,UV.y*1.76+traveled);
	sheet.x+=.12*sin(UV.y*11.+TIME*2.7)+.073*sin(UV.y*29.+TIME*1.2);
	vec3 first=texture(ripples,sheet).rgb;
	vec3 crossgrain=texture(ripples,vec2(UV.x*9.17+.12*sin(UV.y*5.1),UV.y*3.1+traveled*1.56)).rgb;
	float depth=1.-smoothstep(.37,.98,side);
	float shore=smoothstep(.81,.985,side)*(1.-dip*.85);
	// Water breaking at three rock shelves and pooling in the basin;
	// collect whitewater rather than tinting the whole creek vivid blue.
	float steps=max(exp(-pow((world_pos.x-18.66)*2.9,2.)),
		max(exp(-pow((world_pos.x-20.25)*3.1,2.)),exp(-pow((world_pos.x-22.49)*3.1,2.))));
	float lip=max(steps*.86,exp(-pow((world_pos.x-16.05)*1.1,2.))*.83);
	float bits=first.g*.54+crossgrain.r*.46;
	// Stretch noise in the direction of flow, then tear the filaments
	// at a different speed. No regular stripes/printed waterfall texture.
	float turbulence=water_noise(vec2(UV.x*5.7,UV.y*5.1+traveled*4.2));
	float thread=water_noise(vec2(UV.x*16.1+turbulence*2.7,
		UV.y*2.95+traveled*2.7+crossgrain.g*.12));
	float spray=water_noise(vec2(UV.x*27.3+thread*.68,UV.y*25.+traveled*18.));
	float breaking=smoothstep(.31,.77,thread*.62+bits*.20+turbulence*.12+spray*.20);
	float collisions=smoothstep(.29,.77,bits*.46+spray*.27+turbulence*.36);
	float foam=clamp(breaking*dip*.66+lip*(.10+.59*collisions)+shore*(.025+.30*collisions),0.,.84);
	float angle=abs(dot(VIEW,normalize(NORMAL)));
	float fres=pow(1.-clamp(angle,0.,1.),4.);
	float creekbed=smoothstep(.22,.80,turbulence*.64+first.r*.36);
	vec3 shallows=mix(vec3(.096,.109,.072),vec3(.156,.166,.114),creekbed);
	vec3 basin=mix(shallows,vec3(.025,.056,.046),depth);
	basin*=mix(.78,1.24,smoothstep(.13,.74,bits));
	basin=mix(basin,vec3(.23,.30,.29),fres*.36);
	vec3 whitewater=mix(vec3(.39,.46,.43),vec3(.65,.72,.69),collisions);
	ALBEDO=mix(basin,whitewater,foam);
	EMISSION=whitewater*(.014+dip*.008+foam*.029)*foam;
	NORMAL_MAP=mix(first,crossgrain,.39);
	NORMAL_MAP_DEPTH=mix(.50,.25,foam);
	ROUGHNESS=mix(.32,.68,foam);
	SPECULAR=mix(.37,.22,foam);
}
