shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D source_color_map : source_color, filter_linear_mipmap,repeat_disable;
uniform bool has_source=false;
uniform bool vertex_tint=false;
uniform vec4 tint : source_color=vec4(1.);
uniform bool is_cloth=false;
uniform bool is_welt=false;
uniform int weave_style=0;
uniform float hem_z=0.0;

varying vec4 rest_field;
varying vec4 skin_marks;

void vertex(){
	// These coordinates were written in the unposed hand frame, so wrinkles
	// travel with the original skin and don't slide during casts or walking.
	rest_field=CUSTOM0;
	skin_marks=CUSTOM1;
}

float band(float x,float edge1,float edge2){
	return 1.0-smoothstep(edge1,edge2,abs(x));
}

float filtered_cos(float p){
	return cos(p)*(1.0-smoothstep(1.05,2.60,fwidth(p)));
}

vec3 small_relief(vec3 n,vec3 view_p,float height_metres){
	vec3 px=dFdx(view_p),py=dFdy(view_p);
	vec3 rx=cross(py,n),ry=cross(n,px);
	float det=dot(px,rx);
	vec3 lift=rx*dFdx(height_metres)+ry*dFdy(height_metres);
	return normalize(n*max(abs(det),0.0000001)-lift*sign(det));
}

void fragment(){
	vec3 p=rest_field.xyz;
	vec3 base=tint.rgb*(has_source?texture(source_color_map,UV).rgb:vec3(1.));
	if(vertex_tint)base*=COLOR.rgb;
	float relief=0.;
	if(is_cloth){
		float a=atan(p.y*.93,p.x);
		float z=p.z;
		float tilt=weave_style==0?.28:(weave_style==1?-.54:.71);
		float loose=sin(a*11.4+z*69.)+.51*sin(a*24.-z*78.);
		float u=a*61.+tilt*z*395.+.58*loose;
		float v=z*1735.+sin(a*16.+z*24.)*.78;
		float warp=filtered_cos(u);
		float woof=filtered_cos(v);
		float grain=.52*warp+.21*woof+.27*warp*woof;
		float fold=.5+.5*cos(z*146.+1.4*sin(a*5.+z*28.)+.57*sin(a*3.)+.39*loose);
		float rumple=.5+.5*cos(z*97.-1.65*sin(a*4.-z*9.));
		float trace=sin(a*3.0+1.6)+.53*cos(a*7.+.4);
		float lengthwise=pow(clamp(.28+.55*trace,0.,1.),5.);
		float seam_y=z-hem_z-.0024*sin(a*3.);
		float edge=band(seam_y,.0016,.0070);
		float seam=band(seam_y-.0052,.0007,.00165);
		float stitches=seam*smoothstep(-.13,.37,filtered_cos(a*34.+.36*sin(a*3.)));
		float scuff=(.5+.5*sin(a*9.+z*81.+.47*loose))*(.5+.5*cos(a*5.-z*59.));
		float strength=is_welt?.72:1.;
		vec3 shades=vec3(.973,.964,.951);
		if(weave_style==0)shades=vec3(.926,.98,.963);
		else if(weave_style==1)shades=vec3(1.035,.996,.966);
		else shades=vec3(1.029,.993,.927);
		float worn=(.79+.18*fold+.105*rumple+.041*grain)*strength+(1.-strength);
		ALBEDO=base*shades*worn*(1.-.16*edge-.10*lengthwise);
		ALBEDO+=base*(.073*scuff+.075*edge)+(base*.23+vec3(.023,.018,.014))*stitches;
		// A trace of matte fibre above the black dye is visible at grazing
		// light, without recolouring Miku's signature turquoise piping.
		if(weave_style==0){
			float black_dye=1.-smoothstep(.030,.145,max(base.r,max(base.g,base.b)));
			float loose_fibre=.24+.36*rumple+.38*scuff+.26*grain;
			ALBEDO+=black_dye*loose_fibre*vec3(.0054,.0087,.0117);
		}
		ROUGHNESS=is_welt?.77:.87+.068*scuff;
		SPECULAR=is_welt?.23:.18;
		AO=.90+.08*fold-.055*lengthwise;
		relief=.000085*grain+.00086*fold+.00038*rumple+.00027*edge+.00023*stitches;
	} else {
		float dorsal=smoothstep(-.26,.60,rest_field.w);
		float palm=1.-dorsal;
		float pad=skin_marks.w;
		float line=skin_marks.y;
		float x=p.x;
		float inside=1.-smoothstep(.026,.046,abs(x));
		float inner=(1.-smoothstep(-.020,-.006,p.z))*smoothstep(-.088,-.078,p.z);
		float line1=band(p.z+.051+.25*x+2.7*x*x+.0022*cos(x*69.),.0005,.00330);
		float line2=band(p.z+.069-.122*x-4.1*x*x+.0018*sin(x*125.),.0005,.00245);
		float arc_distance=length(vec2((x-.017)*.90,(p.z+.046)*.76))-.021;
		float arc=band(arc_distance,.0006,.00255)*smoothstep(-.014,.017,x);
		float palm_fold=clamp(.43*line1+.39*line2+.48*arc,0.,1.)*inside*palm*inner;
		float hand_lines=clamp(line*.63+palm_fold*.59,0.,1.);
		float bone=skin_marks.x*dorsal;
		float cuticle=skin_marks.z*dorsal;
		float soft=filtered_cos(p.x*2190.+p.z*1435.)*filtered_cos(p.y*1965.-p.z*1860.);
		vec3 circulation=vec3(.06,-.035,-.054)*(pad*.75+bone*.39+palm_fold*.4);
		ALBEDO=base*(vec3(.987,.974,.968)+circulation)*(1.-.151*hand_lines+.031*soft);
		ALBEDO=mix(ALBEDO,base*vec3(1.088,1.045,1.018),cuticle*.57);
		ROUGHNESS=mix(.69+.08*hand_lines-.082*bone,.42,cuticle*.70);
		SPECULAR=.285+cuticle*.065;
		AO=.985-.088*hand_lines;
		relief=.00052*bone-.00014*hand_lines+.00006*soft+.00017*cuticle;
		BACKLIGHT=ALBEDO*vec3(.145,.065,.044)*(.59+.41*pad);
	}
	NORMAL=small_relief(normalize(NORMAL),VERTEX,relief);
	AO_LIGHT_AFFECT=.19;
}
