shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// A single view-space surface for each hand. No additional particles,
// textures, or draw calls. The hand still occludes the far side of the spell.
uniform vec4 tint : source_color = vec4(.96,.43,.09,1.);
uniform float energy = .3;
uniform float presence = 1.;
uniform float seed = 0.;
uniform int shape = 0;

float hash21(vec2 p) {
	vec3 v=fract(p.xyx*vec3(.1031,.1030,.0973));
	v+=dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}
float noise2(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash21(i),hash21(i+vec2(1.,0.)),f.x),
	           mix(hash21(i+vec2(0.,1.)),hash21(i+vec2(1.,1.)),f.x),f.y);
}
mat2 spin(float a) {
	float c=cos(a), s=sin(a);
	return mat2(vec2(c,s),vec2(-s,c));
}
float pin(vec2 p,float width) {
	return 1.-smoothstep(width*.3,width,length(p));
}
float softline(float d,float w) {
	return 1.-smoothstep(w*.27,w,abs(d));
}
float grains(vec2 p,float t,float frequency,float reach) {
	vec2 grid=p*frequency;
	vec2 cell=floor(grid);
	float a=hash21(cell+seed);
	vec2 jitter=vec2(hash21(cell+vec2(89.,11.)),a)*.65+.175;
	vec2 q=fract(grid)-jitter;
	float blink=.39+.61*pow(.5+.5*sin(t*(4.+a*5.)+a*59.),3.);
	return pin(q,.16+.059*a)*step(.30,a)*blink*(1.-smoothstep(.20,reach,length(p)));
}
void vertex() {
	// Keep the anchor at the palm centre but give flame and vapor room to
	// clear the fingertips. Arcs were already the widest of the spell styles.
	vec2 spread=vec2(1.48,1.52);
	if(shape==0) spread=vec2(1.57,1.84);
	if(shape==1) spread=vec2(1.68,1.59);
	if(shape==2) spread=vec2(1.32,1.36);
	VERTEX.xy*=spread;
}
void fragment() {
	vec2 p=(UV-.5)*vec2(2.,-2.);
	float r=length(p);
	float t=mod(TIME,500.)+seed;
	float charge=clamp(energy,0.,1.);
	float aura=0., body=0., core=0., sparkle=0.;
	vec3 cold=tint.rgb, hot=vec3(1.,.98,.93);
	if(shape==0) {
		// Flame sheets curl upwards from the palm, with dark gaps between them.
		vec2 q=p+vec2(0.,.16);
		float lift=max(q.y,0.);
		float low=1.-smoothstep(.0,.26,-q.y);
		float n=noise2(vec2(q.x*4.4,q.y*3.1-t*2.7));
		float detail=noise2(vec2(q.x*9.8-n,q.y*7.4-t*5.2));
		float width=max(0.,.48-.57*lift);
		float crack=sin(14.*q.x+5.9*q.y-2.7*t+n*3.8)*.16;
		float lean=.114*sin(lift*8.6-t*3.3+seed)*lift+.14*(n-.5);
		float plume=width-abs(q.x-lean)+.25*(detail-.49)+crack;
		float mouth=smoothstep(.03,.38,plume)*low;
		float tips=1.-smoothstep(.56,1.02,q.y+(n-.49)*.37);
		body=smoothstep(.017,.19,plume)*(.51+.42*n)*low*tips;
		core=mouth*(1.-smoothstep(.02,.58,length(q*vec2(1.05,.82))))*(.66+.25*detail);
		aura=.22*(1.-smoothstep(.08,.72,length(q*vec2(1.,.76))))*(.59+.45*n);
		sparkle=grains(p+vec2(.02,-.16*fract(t*.77)),t,11.,.99)*.86*low*tips;
		// Restrict drifting embers to the card rather than following their UV drift.
		sparkle=max(sparkle,.36*grains(p,t,12.,.91))*smoothstep(-.43,.04,p.y);
		cold=mix(vec3(.86,.12,.028),tint.rgb,.46);
		hot=vec3(1.,.87,.56);
	} else if(shape==1) {
		// Two layers of breath-like vapor and sparse flakes instead of a crystal globe.
		vec2 q=spin(.24*sin(t*.71))*p;
		float n=noise2(q*vec2(3.6,4.7)+vec2(-t*.71,t*.54));
		float w=noise2(q*vec2(8.7,6.1)+vec2(t*.66,-t*.77)+n*1.3);
		float mist=length(q*vec2(.9,1.27))+(n-.52)*.44+(w-.5)*.24;
		aura=.66*(1.-smoothstep(.095,.89,mist))*(.51+.45*n);
		float veil=smoothstep(.36,.86,n*.69+w*.43);
		body=(1.-smoothstep(.08,.72,mist))*veil*.70;
		core=(1.-smoothstep(.02,.44,length(p)))*(.28+.33*veil);
		sparkle=grains(p,t,8.,.83)*.72;
		cold=mix(tint.rgb,vec3(.43,.71,.99),.63);
		hot=vec3(.86,.965,1.);
	} else if(shape==2) {
		// Forks leave the same hot point. Two frequencies keep the arcs jagged
		// without making isolated strobes or broad white radial bars.
		float cycle=floor(t*16.);
		for(int j=0;j<4;j++) {
			float i=float(j);
			vec2 q=spin(i*1.55+t*.33+.31*sin(cycle*1.81+i))*p;
			float line=noise2(vec2(q.y*13.+i*8.,cycle*.63))-.5;
			float knee=smoothstep(.014,.24,q.y);
			float arc=(line*.52+.088*sin(q.y*36.-t*12.+i))*knee;
			float d=abs(q.x-arc)+max(-q.y,0.)*.86;
			float lim=.53+.32*hash21(vec2(i+seed,cycle));
			float fade=(1.-smoothstep(lim-.21,lim,q.y))*smoothstep(-.18,.0,q.y);
			float fork=(q.x-arc-(q.y-.31)*(.56-.23*i));
			float branch=smoothstep(.27,.39,q.y)*(1.-smoothstep(.47,lim+.06,q.y));
			core=max(core,softline(d,.029)*fade);
			core=max(core,.54*softline(fork,.021)*branch);
			body=max(body,fade*softline(d,.107)*.64);
		}
		core=max(core,.82*pin(p,.18));
		aura=.23*(1.-smoothstep(.02,.61,r));
		cold=mix(tint.rgb,vec3(.37,.33,.98),.59);
		hot=vec3(.91,.935,1.);
	} else {
		// Non-elemental magic shares the same mobile budget, not the same silhouette.
		vec2 q=spin(.25*sin(t*.78))*p;
		float n=noise2(q*4.6+vec2(t*.28,-t*.67));
		float w=noise2(q*9.1+n*1.8-vec2(t*.20,t*.35));
		float mist=length(q*vec2(.89,1.17))+(n-.46)*.30;
		vec2 flow=spin(t*(shape==6?.93:.48)-r*5.)*q;
		if(shape==3) {
			float soft=(1.-smoothstep(.04,.62,mist));
			body=soft*(.53+.27*w);
			core=pin(p,.46)*(.58+.18*sin(t*4.9));
			sparkle=grains(flow,t,8.,.70)*.66;
			cold=mix(tint.rgb,vec3(1.,.63,.18),.48);
			hot=vec3(1.,.925,.64);
		} else if(shape==4) {
			float ribbon=abs(flow.y)-(.23+.068*n);
			body=softline(ribbon,.103)*(1.-smoothstep(.22,.68,r))*(.61+.28*w);
			core=.66*pin(p,.34);
		} else if(shape==5) {
			float sweep=abs(q.y+sin(q.x*5.-t*3.)*.087);
			body=(1.-smoothstep(.0,.32,sweep))*(1.-smoothstep(.24,.70,abs(q.x)))*(.46+.44*n);
			core=.64*pin(q*vec2(.85,1.6),.33);
		} else {
			body=softline(flow.y,.23)*(1.-smoothstep(.31,.77,r))*(.31+.68*w);
			core=(.52+.22*n)*pin(p,.36);
		}
		aura=.24*(1.-smoothstep(.12,.79,mist))*(.44+.55*n);
	}
	float limit=1.-smoothstep(.82,1.0,r);
	float opacity=clamp(aura+body*.82+core*.62+sparkle*.63,0.,1.);
	float white=clamp(core*.91+sparkle*.82,0.,.965);
	ALBEDO=mix(cold,hot,white);
	ALPHA=opacity*limit*clamp(presence,0.,1.)*(.76+.24*charge);
}
