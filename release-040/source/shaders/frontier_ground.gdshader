shader_type spatial;
uniform sampler2DArray forest_color : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2DArray forest_normal_rough : repeat_enable, filter_linear_mipmap;
uniform sampler2D rock : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D snow : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
// Terrain layers keep their existing packed color/normal/roughness textures.
uniform bool natural_projection = true;
varying vec3 world_p;
varying vec3 terrain_n;
varying vec4 channels;
void vertex() {
	world_p=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	terrain_n=normalize(MODEL_NORMAL_MATRIX*NORMAL);
	channels=COLOR;
}
void fragment() {
	vec2 xz=world_p.xz;
	vec2 uv=xz*.54;
	float fleck=texture(noise_map,xz*.066).r;
	float macro=texture(noise_map,xz*.018+.17).r;
	float islands=texture(noise_map,xz*.043+vec2(.31,.82)).r;
	float pebbles=texture(noise_map,xz*.92+vec2(.77,.15)).r;
	vec3 climate=channels.rgb;
	// A worn road crown, narrow wheel bands and moss at broken shoulders.
	// Use the original distance mask, so this follows actual lane layout.
	float wear=channels.a+(fleck-.5)*.24+(pebbles-.5)*.09;
	float trail=smoothstep(.20,.86,wear);
	float wheel=(1.-smoothstep(.030,.18,abs(wear-.68)))*smoothstep(.39,.60,wear);
	float dust=smoothstep(.57,.85,wear)*smoothstep(.32,.68,.67*pebbles+.33*fleck);
	float wet=smoothstep(.26,.64,.59*macro+.39*islands+.16*pebbles);
	vec3 n=normalize(terrain_n);
	float ledge=smoothstep(.12,.46,1.-n.y);
	vec2 leaf_uv=uv*.88;
	vec2 dirt_uv=uv*.79;
	if(natural_projection){
		// Different orientations and slow local distortions prevent the three
		// scans from repeating on the same grid. No extra sample on flat land.
		vec2 warp=vec2(fleck-.5, islands-.5)*.22;
		uv=uv+warp;
		leaf_uv=(mat2(vec2(.82,.572),vec2(-.572,.82))*uv)*.88+vec2(.21,-.37);
		dirt_uv=(mat2(vec2(.955,-.296),vec2(.296,.955))*uv)*.79+vec2(-.09,.73);
		ledge=smoothstep(.105,.47,1.-n.y+(islands-.5)*.065);
	}
	vec3 moss=texture(forest_color,vec3(uv,0.)).rgb;
	vec3 leaf=texture(forest_color,vec3(leaf_uv,1.)).rgb;
	vec3 dirt=texture(forest_color,vec3(dirt_uv,2.)).rgb;
	vec4 nr=texture(forest_normal_rough,vec3(uv,0.));
	vec4 dirt_nr=texture(forest_normal_rough,vec3(dirt_uv,2.));
	vec4 leaf_nr=texture(forest_normal_rough,vec3(leaf_uv,1.));
	if(natural_projection){
		leaf_nr.xy=mat2(vec2(.82,-.572),vec2(.572,.82))*(leaf_nr.xy-.5)+.5;
		dirt_nr.xy=mat2(vec2(.955,.296),vec2(-.296,.955))*(dirt_nr.xy-.5)+.5;
	}
	float litter=smoothstep(.20,.72,climate.b*.63+macro*.53-.08);
	vec3 meadow=moss*mix(vec3(.65,.78,.62),vec3(.34,.48,.42),climate.g);
	meadow*=mix(vec3(.71,.77,.67),vec3(1.12,1.10,.91),smoothstep(.20,.75,islands+fleck*.12));
	vec3 mulch=leaf*mix(vec3(.83,.71,.58),vec3(.98,.70,.41),climate.b);
	vec3 floor_rgb=mix(meadow,mulch,litter);
	vec4 blend_nr=mix(nr,leaf_nr,litter);
	float shed=mix(.05,.70,wet);
	vec3 humus=dirt*mix(vec3(.72,.67,.59),vec3(.53,.50,.47),wet*.67+climate.g*.25);
	floor_rgb=mix(floor_rgb,humus,shed);
	blend_nr=mix(blend_nr,dirt_nr,shed);
	if(natural_projection){
		// Vertical faces project from the visible sides, not from a single
		// oblique plane that crushes the pattern on one set of slopes.
		vec2 along_x=vec2(world_p.x+.17*world_p.y,world_p.y)*.49;
		vec2 along_z=vec2(world_p.z-.17*world_p.y,world_p.y)*.49+vec2(.49,.2);
		vec2 x_dx=dFdx(along_x), x_dy=dFdy(along_x);
		vec2 z_dx=dFdx(along_z), z_dy=dFdy(along_z);
		if(ledge>.001){
			vec2 run=abs(n.zx);
			float pick=run.x/(run.x+run.y+.001);
			float side=smoothstep(.30,.70,pick);
			vec3 granite_x=textureGrad(rock,along_x,x_dx,x_dy).rgb;
			vec3 granite_z=textureGrad(rock,along_z,z_dx,z_dy).rgb;
			vec3 granite=mix(granite_z,granite_x,side);
			granite*=mix(.54,.77,smoothstep(.12,.87,fleck*.45+macro*.55));
			floor_rgb=mix(floor_rgb,granite,ledge);
		}
	}else{
		vec3 granite=texture(rock,vec2(world_p.x+world_p.z*.66,world_p.y+world_p.z*.24)*.39).rgb;
		floor_rgb=mix(floor_rgb,granite*.68,ledge);
	}
	float frost=climate.r*smoothstep(.02,.85,macro+.34)*(1.-ledge*.65);
	floor_rgb=mix(floor_rgb,texture(snow,uv*.76).rgb*vec3(.75,.82,.86),frost);
	vec3 track=dirt*mix(vec3(.63,.56,.47),vec3(.76,.77,.75),climate.r);
	track*=mix(.89,1.21,dust)*(1.-wheel*.23);
	float margin=smoothstep(.13,.43,wear)*(1.-smoothstep(.53,.72,wear));
	floor_rgb=mix(floor_rgb,meadow,margin*.30*islands*(1.-ledge)*(1.-frost));
	floor_rgb=mix(floor_rgb,track,trail);
	blend_nr=mix(blend_nr,dirt_nr,trail);
	ALBEDO=floor_rgb;
	NORMAL_MAP=mix(blend_nr.rgb,vec3(.5,.5,1.),ledge*.5+frost*.25);
	// The distant relief stays present without grain aliasing in motion.
	float close=1.-smoothstep(20.,87.,length(VERTEX));
	NORMAL_MAP_DEPTH=mix(.50,.89,close)*(1.-wheel*.18);
	ROUGHNESS=clamp(mix(blend_nr.a,.91,max(ledge,frost))-wheel*.10-wet*.071*(1.-frost),.48,.99);
	SPECULAR=mix(.12,.22,wheel*wet);
}
