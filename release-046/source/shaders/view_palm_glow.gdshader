shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// One view-space card, physically depth-tested against the existing fingers.
// Signed-distance tongues, filaments, and embers are drawn from original math;
// no flipbook assets, offscreen blur, extra mesh, or new dynamic light.
uniform vec4 tint : source_color = vec4(.96,.43,.09,1.);
uniform float energy = .3;
uniform float presence = 1.;
uniform float seed = 0.;
uniform int shape = 0;
uniform float phase_clock = 0.;

float hash2(vec2 p) {
	vec3 v=fract(p.xyx*vec3(.1031,.1030,.0973));
	v+=dot(v,v.yzx+33.33);
	return fract((v.x+v.y)*v.z);
}
float noise2(vec2 p) {
	vec2 i=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(hash2(i),hash2(i+vec2(1.,0.)),f.x),
	           mix(hash2(i+vec2(0.,1.)),hash2(i+vec2(1.,1.)),f.x),f.y);
}
vec2 rotate_p(vec2 p,float a) {
	float c=cos(a), s=sin(a);
	return vec2(c*p.x-s*p.y,s*p.x+c*p.y);
}
float line_ink(float dist,float width) {
	return 1.-smoothstep(width*.3,width,abs(dist));
}
float pin(vec2 p,float width) {
	return 1.-smoothstep(width*.30,width,length(p));
}
float band(float x,float low,float high) {
	return smoothstep(low,low+.10,x)*(1.-smoothstep(high-.15,high,x));
}

// Different root, burn height, lean, and cutout for each nested flame sheet.
// In particular the tips break into separate curls instead of a filled oval.
vec3 tongue(vec2 p,float t,float root,float height,float drift,float delay,float rough) {
	float y=p.y+.145;
	float k=clamp(y/height,0.,1.);
	float curl=sin(k*5.7-delay-t*5.2)*(.034+.18*k)*k
	          +cos(k*9.3+delay-t*7.9)*.058*k;
	float axis=root*(1.-k*.66)+drift*k+curl+rough*k*.15;
	float width=mix(.124,.005,k)*(.83+.17*cos(k*8.3+delay-t*4.9));
	float d=abs(p.x-axis+rough*(.065+.074*k));
	float living=band(y,-.045,height);
	float shell=(1.-smoothstep(width*.28,width+.051,d))*living;
	float hot=(1.-smoothstep(width*.13,width*.71+.012,d))*living;
	hot*=1.-smoothstep(.31,.82,k);
	float edge=shell*(.28+.28*k)*(1.-hot*.58);
	return vec3(shell,hot,edge);
}

float embers(vec2 p,float t) {
	float ink=0.;
	for(int j=0;j<4;j++) {
		float k=float(j);
		float life=fract(t*(.67+k*.053)+k*.217);
		float spawn=floor(t*(.67+k*.053)+k*.217);
		float s=hash2(vec2(k*1.71+seed,spawn));
		vec2 flying=vec2((s-.5)*(.24+.53*life)+.10*sin(life*5.+s*7.)*life,
		                 -.05+life*(.60+.36*s));
		float flicker=band(life,.065,.95)*(.53+.47*sin(s*9.+life*17.)*sin(s*9.+life*17.));
		ink=max(ink,flicker*pin((p-flying)*vec2(1.0,.62),.015+.009*s));
	}
	return ink;
}

void vertex() {
	// Tail extends above the palm; resting cards stay under the fingertip
	// silhouette and the palm's actual game/world origin is never moved.
	vec2 spread=vec2(1.42,1.69);
	vec2 lift=vec2(0.,.04);
	if(shape==0) { spread=vec2(1.36,1.75); lift=vec2(0.,.33); }
	if(shape==1) { spread=vec2(1.49,1.46); lift=vec2(0.,.17); }
	if(shape==2) { spread=vec2(1.41,1.43); lift=vec2(0.,.10); }
	if(shape==3) { spread=vec2(1.40,1.60); lift=vec2(0.,.15); }
	VERTEX.xy=VERTEX.xy*spread+lift;
}
void fragment() {
	vec2 p=(UV-.5)*vec2(2.,-2.);
	float t=mod(phase_clock,81.)+seed;
	float charge=clamp(energy,0.,1.);
	float power=smoothstep(.22,.71,charge);
	float aura=0., body=0., core=0., speck=0.;
	vec3 cold=tint.rgb, middle=tint.rgb, hot=vec3(1.,.98,.93);
	if(shape==0) {
		// In the idle stance this is a burning shape, not a light painted on
		// the hand: a low core and separate upper tongues that climb and split.
		float rise=p.y+.14;
		float moving=noise2(vec2(p.x*7.7,p.y*5.9-t*6.4));
		float detail=noise2(vec2(p.x*18.+moving*1.35,p.y*14.-t*9.));
		float fine=noise2(vec2(p.x*29.+moving*.4,p.y*24.-t*12.));
		float wave=moving-.5+(detail-.5)*.49+(fine-.5)*.25;
		float h0=.71+.11*sin(t*5.8)+.09*sin(t*11.4)+power*.09;
		float h1=.53+.12*sin(t*6.4+1.6)+power*.11;
		float h2=.58+.13*sin(t*6.8+3.1)+power*.07;
		vec3 a=tongue(p,t,-.081,h0,-.045,0.,wave);
		vec3 b=tongue(p,t, .098,h1, .132,2.1,wave*.75-.09);
		vec3 c=tongue(p,t,-.177,h2,-.146,4.4,wave*.84+.06);
		float burn=smoothstep(.22,.74,.52*moving+.37*detail+.28*fine);
		float cohesion=pin((p+vec2(.008,.102))*vec2(.77,1.42),.235);
		float mask=1.-smoothstep(.20,.54,abs(p.x+.075*sin(rise*6.3-t*4.)));
		float hazy=mask*band(rise,-.09,.87)*smoothstep(.46,.79,detail*.64+moving*.46)*.26;
		body=max(a.x*.98,max(b.x*.94,c.x*.80))*(.36+.61*burn);
		body=max(max(body,cohesion*.67*(.61+.39*fine)),hazy);
		core=max(max(a.y*.88,max(b.y*.77,c.y*.57))*(.41+.64*burn),
		         cohesion*(.62+.49*detail));
		core+=.27*hazy;
		aura=.225*pin((p+vec2(.016,.09))*vec2(.84,1.19),.48)
		    +.29*hazy+.18*max(a.z,max(b.z,c.z));
		speck=.89*embers(p,t);
		cold=mix(vec3(.86,.153,.028),tint.rgb,.27);
		middle=vec3(1.,.62,.182);
		hot=vec3(1.,.972,.759);
	} else if(shape==1) {
		// Moving wisps and flecks escaping a small frost core; no solid sphere.
		vec2 q=rotate_p(p,.24);
		float n=noise2(q*vec2(6.6,5.6)+vec2(-t*1.6,t*.68));
		float v=noise2(q*vec2(10.2,12.2)+vec2(t*1.08,-t*1.8)+n*.7);
		float fog=length((q+vec2(.025,.055))*vec2(.80,1.38))+(n-.55)*.34;
		float a=abs(q.y-.077*sin(q.x*8.6+t*3.1)-.087+(n-.53)*.177);
		float b=abs(q.y+.071*sin(q.x*10.4-t*3.0)+.091-(v-.54)*.146);
		float rim=1.-smoothstep(.25,.78,abs(q.x));
		aura=.30*(1.-smoothstep(.11,.70,fog))*(.36+.64*n);
		body=max(line_ink(a,.145)*(.26+.52*v),line_ink(b,.089)*(.22+.58*n))*rim;
		body=max(body,.47*(1.-smoothstep(.04,.44,fog))*smoothstep(.39,.75,n));
		core=.58*pin(q*vec2(1.,1.51),.21)+.16*line_ink(a,.026)*rim*v;
		speck=.67*embers(rotate_p(p,1.05)*vec2(.88,1.11),t*.60);
		cold=mix(tint.rgb,vec3(.37,.69,.97),.55);
		middle=vec3(.57,.84,1.);
		hot=vec3(.90,.975,1.);
	} else if(shape==2) {
		// Segmented bows with genuine elbows and branches; taper into air.
		// Change branch seed on alternating beats, not full-screen strobing.
		float beat=floor(t*12.);
		for(int j=0;j<4;j++) {
			float i=float(j);
			vec2 q=rotate_p(p,i*1.62+t*.22+.28*sin(beat*.41+i*2.9));
			float d1=hash2(vec2(i+2.7,beat))-.5;
			float d2=hash2(vec2(i+9.1,beat+1.9))-.5;
			float u=clamp(q.y,0.,.88);
			float knee1=mix(0.,d1*.36,clamp(u/.20,0.,1.));
			float knee2=mix(d1*.36,-d2*.48,clamp((u-.20)/.23,0.,1.));
			float knee3=mix(-d2*.48,d1*.37+d2*.12,clamp((u-.43)/.28,0.,1.));
			float x=u<.20?knee1:(u<.43?knee2:knee3);
			x+=sin(u*43.+i+beat)*.023*smoothstep(.03,.24,u);
			float lim=.45+.37*hash2(vec2(i+41.5,beat));
			float lit=band(q.y,-.038,lim)*(.69+.31*sin(i*2.2+beat)*sin(i*2.2+beat));
			float d=q.x-x;
			float fork=(q.x-d1*.36-(q.y-.20)*(.66+d2*.53));
			float twig=band(q.y,.199,min(lim+.06,.74));
			float tip=mix(.032,.016,smoothstep(.10,.71,q.y));
			core=max(core,line_ink(d,tip)*lit);
			core=max(core,line_ink(fork,.015)*twig*.72);
			body=max(body,max(line_ink(d,tip+.048)*lit*.65,line_ink(fork,.044)*twig*.39));
		}
		core=max(core,.92*pin(p,.13));
		aura=.25*pin(p,.48);
		cold=mix(tint.rgb,vec3(.26,.41,.92),.69);
		middle=vec3(.53,.69,1.);
		hot=vec3(.91,.957,1.);
	} else if(shape==3) {
		// White-gold filaments curl around a shared root and unspool upward.
		// Asymmetric terms intentionally avoid a static target/circle.
		float y=p.y+.06;
		float noise=noise2(vec2(p.x*8.6+y*2.7,y*8.1-t*3.7));
		float tears=noise2(vec2(p.x*14.+noise*1.4,y*13.-t*5.8));
		float rise=band(y,-.11,.76);
		float twist=sin(y*6.3-t*3.85)*(.12+.18*max(y,0.))+.11*y;
		float strand=sin(y*7.7-t*3.8+2.35)*(.06+.16*max(y,0.))-.10*y;
		float sail=smoothstep(.28,.77,noise*.78+tears*.37);
		float warp=(noise-.5)*.075+(tears-.5)*.039;
		float a=p.x-twist+warp;
		float b=p.x-strand-warp*.63;
		float v1=rise*(.42+.58*sail);
		float v2=band(y,-.23,.54)*(.35+.57*noise);
		body=max(line_ink(a,.132)*v1,line_ink(b,.103)*v2*.71);
		core=max(line_ink(a,.043)*v1*.76,line_ink(b,.031)*v2*.54);
		core=max(core,.81*pin((p+vec2(.006,.041))*vec2(.94,1.29),.214)*(.61+.39*tears));
		aura=.34*pin((p+vec2(.034,.012))*vec2(.88,1.17),.52)*(.37+.63*noise);
		speck=.74*embers(p+vec2(.01,-.029),t*.81);
		cold=mix(tint.rgb,vec3(.91,.57,.181),.54);
		middle=vec3(1.,.79,.402);
		hot=vec3(1.,.982,.848);
	} else {
		// Alteration turns two crescent ribbons; illusion is a colored haze;
		// conjuration winds violet filaments. Existing spell-specific tint
		// remains visible instead of reducing every school to one palette.
		float r=length(p);
		float n=noise2(p*vec2(6.5,8.0)+vec2(t*.63,-t*.77));
		vec2 q=rotate_p(p,t*(shape==6?.86:.33)-r*5.7);
		float f=1.-smoothstep(.44,.80,r);
		if(shape==4) {
			float y=q.y-(.27+.11*sin(q.x*5.-t*2.4));
			body=max(line_ink(y,.091),.78*line_ink(y+.51,.067))*f;
			core=.66*pin(p,.21)+.30*line_ink(y,.027)*f;
		} else if(shape==5) {
			float y=p.y+sin(p.x*7.+t*3.4)*.14;
			body=line_ink(y,.23)*(.29+.61*n)*(1.-smoothstep(.31,.77,abs(p.x)));
			core=.53*pin(q*vec2(.85,1.53),.24);
		} else {
			float y=abs(q.y)-r*.21;
			body=line_ink(y,.14)*f*(.36+.64*n);
			core=.56*pin(p,.22)+.41*line_ink(y,.035)*f;
		}
		aura=.31*pin(p*vec2(.88,1.12),.69)*(.38+.55*n);
		speck=.49*embers(q,t*.67)*f;
		middle=mix(tint.rgb,vec3(.84,.86,1.),.43);
	}
	float trim=(1.-smoothstep(.83,1.,abs(p.x)))*(1.-smoothstep(.89,1.,abs(p.y)));
	float coverage=clamp(aura+body*.87+core*.58+speck*.71,0.,1.);
	vec3 radiance=mix(cold,middle,clamp(body*.66+core*.46+speck*.75,0.,1.));
	radiance=mix(radiance,hot,clamp(core*.88+speck*.82,0.,.985));
	ALBEDO=radiance;
	ALPHA=coverage*trim*clamp(presence,0.,1.)*(.92+.08*power);
}
