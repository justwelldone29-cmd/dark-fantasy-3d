shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
uniform sampler2D baked_views : source_color, filter_linear_mipmap,repeat_disable;
uniform bool shadow_mask=false;
varying float tint;
varying float distal;

void vertex(){
	vec3 a=MODEL_MATRIX[3].xyz;
	vec3 right=normalize(vec3(INV_VIEW_MATRIX[0].x,0.00001,INV_VIEW_MATRIX[0].z));
	float w=length(MODEL_MATRIX[0].xyz);
	float h=length(MODEL_MATRIX[1].xyz);
	float d=distance(INV_VIEW_MATRIX[3].xz,a.xz);
	distal=smoothstep(164.,300.,d);
	// Photographed around the model's actual shape at eight headings.
	// Holding the original yaw keeps nearby branches from swapping sides.
	float view_angle=atan(-right.z,right.x)/6.28318530718-INSTANCE_CUSTOM.g;
	float slot=mod(floor(8.*view_angle+.5)+8.,8.);
	float kind=clamp(floor(INSTANCE_CUSTOM.r*3.),0.,2.);
	UV=(vec2(slot,kind)+clamp(UV,vec2(.007),vec2(.993)))/vec2(8.,3.);
	vec3 p=right*VERTEX.x*w+vec3(0.,VERTEX.y*h,0.);
	if(!shadow_mask)p.y-=smoothstep(269.,362.,d)*h*13.;
	MODELVIEW_MATRIX=VIEW_MATRIX*mat4(vec4(1.,0.,0.,0.),vec4(0.,1.,0.,0.),vec4(0.,0.,1.,0.),MODEL_MATRIX[3]);
	VERTEX=p*INSTANCE_CUSTOM.a;
	NORMAL=vec3(0.,1.,0.);
	tint=mix(.88,1.10,INSTANCE_CUSTOM.b);
}

void fragment(){
	vec4 c=texture(baked_views,UV);
	if(c.a < .36-distal*.14)discard;
	ALBEDO=c.rgb*vec3(.89,.94,.88)*tint;
	NORMAL=(VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz;
	ROUGHNESS=1.;
	EMISSION=ALBEDO*.07;
}
