shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;
#include "res://shaders/ether.gdshaderinc"

varying vec3 local;
void vertex() {
	local = normalize(VERTEX);
	float wave = sin(TIME*25.+VERTEX.x*21.)*sin(TIME*12.+VERTEX.y*16.);
	VERTEX *= 1.+wave*.091;
}
void fragment() {
	vec2 p=local.xy*2.3+local.z;
	float a=curl(p+vec2(TIME*2.,-TIME*4.));
	float b=curl(p*3.+vec2(a*2.,-TIME*7.));
	float field=.42*a+.58*b;
	vec3 body=mix(vec3(.79,.108,.022),vec3(1.,.61,.12),smoothstep(.12,.49,field));
	float edge=pow(1.-abs(dot(NORMAL,VIEW)),2.0);
	ALBEDO=mix(body,vec3(1.,.986,.78),smoothstep(.42,.78,field+edge*.35));
}
