shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D grass : source_color, filter_linear_mipmap,repeat_disable;
varying vec3 tint;
varying float distance_cut;
varying float frost;
varying float stand;
void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float d = distance(INV_VIEW_MATRIX[3].xz,base.xz);
	distance_cut = smoothstep(13.,47.,d);
	float breeze=sin(dot(base.xz,vec2(.21,.17))+TIME*1.43);
	float gust=sin(dot(base.xz,vec2(.49,.31))+TIME*2.08)*(.53+.47*breeze);
	float ripple=sin(TIME*3.1+base.z+.52*base.x);
	VERTEX.xz+=vec2(.065*gust+.018*ripple,.031*breeze-.018*ripple)*UV2.y*UV2.y;
	stand=sin(base.x*.12+base.z*.05+2.7*sin(base.z*.081))*.5+.5;
	VERTEX.y *= 1.-smoothstep(42.,62.,d);
	frost = smoothstep(.18,.70,1.-COLOR.a);
	tint=mix(vec3(.47,.52,.33),COLOR.rgb,.66);
}
void fragment() {
	vec3 clump = texture(grass,UV).rgb;
	if(max(clump.g,clump.r) < mix(.095,.038,distance_cut))discard;
	float value = max(clump.g,clump.r*.91);
	vec3 olive=mix(vec3(.23,.30,.15),vec3(.66,.69,.43),value);
	vec3 straw=mix(vec3(.25,.26,.12),vec3(.77,.67,.41),value);
	float tip=smoothstep(.05,.96,UV2.y);
	vec3 blade=mix(olive,straw,smoothstep(.45,.95,stand)*.72);
	vec3 stem=mix(vec3(.27,.28,.22),vec3(1.,.98,.85),tip);
	ALBEDO=tint*blade*stem*(1.-.14*distance_cut);
	vec3 cold = mix(vec3(.11,.092,.064),vec3(.39,.34,.23),value);
	cold=mix(cold,vec3(.65,.74,.77),smoothstep(.59,.98,UV2.y));
	ALBEDO=mix(ALBEDO,cold,frost);
	EMISSION = ALBEDO*vec3(.14,.16,.12);
	NORMAL=(VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz;
	ROUGHNESS = .91;
}
