shader_type spatial;
render_mode cull_disabled;
uniform sampler2D diffuse : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : filter_linear_mipmap_anisotropic;
uniform sampler2D metal : filter_linear_mipmap;
uniform sampler2D print_map : source_color, filter_linear_mipmap;
uniform sampler2D strands : filter_linear_mipmap;
uniform sampler2D fur : filter_linear_mipmap;
uniform sampler2D hue : source_color, filter_linear_mipmap;
uniform int part;
void fragment(){
 vec4 base=texture(diffuse,UV);
 vec4 nm=texture(relief,UV);
 vec3 c=base.rgb;
 float m=texture(metal,UV).r;
 float r=0.76-m*.44;
 vec2 nn=nm.rg;nn.y=1.-nn.y;
 float depth=.68;
 if(part==26 || part==7){
  c*=vec3(.87,.86,.75);
  m=clamp(.24+m*.5,.0,.63);
  r=.44;
 }else if(part==10 || part==33){
  float cover=texture(strands,UV).r;
  if(cover<.49)discard;
  float tint=texture(metal,UV).r;
  c=vec3(.45,.122,.061)*(.26+.63*tint)*(.7+.3*cover);
  r=.57;m=0.;depth=.4;
 }else if(part==8){
  float tufts=textureLod(fur,UV*14.,0.).r;
  if(tufts<.35)discard;
  c=vec3(.38,.3,.202)*(tufts*.5+.6);
  r=.92;m=0.;depth=.2;
 }else if(part==20 || part==5){
  if(base.a<.32)discard;
  c*=vec3(1.09,.93,.97);
  if(part==20){
   vec4 motif=texture(print_map,UV2);
   c=mix(c,vec3(.68,.46,.31)*(.65+.45*motif.r),motif.a*.87);
  }
  m=0.;r=.82;
 }else if(part==29 || part==30 || part==31){
  if(base.a<.4) discard;
  if(part!=29)c*=texture(hue,UV2).rgb*vec3(2.05,1.53,1.16);
  m=.04;r=.67;
 }else{
  if(base.a<.49)discard;
  if(part==6){c*=vec3(1.12,.91,.77);m=.035;r=.79;}
  if(part==4) c*=vec3(1.34,1.23,1.19);
 }
 ALBEDO=c;
 METALLIC=m;
 ROUGHNESS=r;
 NORMAL_MAP=vec3(nn,1.);
 NORMAL_MAP_DEPTH=depth;
}
