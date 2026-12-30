export const skyFn = `
uniform sampler2D sky;
const vec3 sun = vec3(.760,-.355,.545);
vec3 env(vec3 d){
  d=normalize(d);
  vec2 uv=vec2(0.5-(atan(d.y,d.x)-2.019)/6.2831853,0.5+atan(d.z*1.31,length(d.xy))/3.1415926);
  vec3 c=textureLod(sky,uv,0.).rgb;
  c=mix(vec3(.69,.755,.76),c,smoothstep(-.05,.085,d.z));
  float glint=max(0.,dot(d,sun));
  c+=vec3(.39,.285,.138)*pow(glint,26.)+vec3(1.)*pow(glint,2000.);
  return c;
}
`
export const vertexShader=`
attribute vec4 tint;
varying vec4 T;
varying vec3 P;
varying vec2 tile;
void main(){
  vec4 p=vec4(position,1.);
  #ifdef USE_INSTANCING
    p=instanceMatrix*p;
  #endif
  P=(modelMatrix*p).xyz;
  T=tint;
  tile=uv;
  gl_Position=projectionMatrix*viewMatrix*vec4(P,1.);
}`
export const fragmentShader=skyFn+`
varying vec4 T;
varying vec3 P;
varying vec2 tile;
uniform sampler2D wall, brick, rust, bark, moss, concrete, lime, sm;
uniform mat4 sunView;
uniform float span;
uniform sampler2D canopy, reflection;
uniform mat4 mirrorView;
uniform float waterMix;
float hash(vec2 p){
 vec3 t=fract(vec3(p.xyx)*vec3(.1031,.103,.0973));
 t+=dot(t,t.yzx+33.33);
 return fract((t.x+t.y)*t.z);
}
float shadowAt(vec3 pos,float facing){
 vec3 u=(sunView*vec4(pos,1.)).xyz*.5+.5;
 if(any(lessThan(u,vec3(.001)))||any(greaterThan(u,vec3(.999))))return 1.;
 float d=u.z-(.000065+(1.-facing)*.00031);
 vec2 p=u.xy*span-.5, st=fract(p);
 vec2 a=(floor(p)+.5)/span;
 vec2 b=vec2(1./span,0.);
 float s=mix(step(d,texture2D(sm,a).x),step(d,texture2D(sm,a+b).x),st.x);
 float t=mix(step(d,texture2D(sm,a+b.yx).x),step(d,texture2D(sm,a+b.xx).x),st.x);
 return mix(mix(s,t,st.y),1.,smoothstep(.405,.498,max(abs(u.x-.5),abs(u.y-.5))));
}
void main(){
 vec3 n=normalize(cross(dFdx(P),dFdy(P)));
 vec3 v=cameraPosition-P;
 float dist=length(v);
 v=normalize(v);
 float lit=dot(n,sun);
 int kind=int(floor(255.*T.a+.5));
 vec3 base=T.rgb;
 vec3 absn=abs(n);
 vec2 uv=absn.z>.64 ? P.xy : vec2(absn.y>absn.x?P.x:P.y,P.z);
 float shine=0.;
 #ifdef CUTOUT
   vec4 leaf=texture2D(canopy,vec2((tile.x+float(kind-16))*.5,tile.y));
   if(leaf.a<.32)discard;
   base*=leaf.rgb/max(leaf.a,.55);
   kind=6;
 #endif
 if(kind>=20){
   // Weathered bays with broken panes, dark reveals, louvers and mismatched blinds.
   vec2 xy=fract(tile), edge=min(xy,1.-xy);
   vec2 ij=floor(tile);
   vec2 gap=kind==20?vec2(.195,.194):kind==21?vec2(.14,.125):
            kind==22?vec2(.031,.094):kind==23?vec2(.021,.036):vec2(.074,.19);
   float rng=hash(ij+T.rg*43.);
   float stain=texture2D(lime,uv*vec2(.063,.017)).g;
   float damage=hash(ij+7.61);
   vec2 inner=edge-gap;
   if(min(inner.x,inner.y)>0.){
     bool frame=inner.x<.023||inner.y<.021||abs(xy.y-.671)<.014||
              (abs(xy.x-.5)<.013 && kind!=23);
     float split=hash(floor(vec2(tile.x*13.,tile.y*1.03)));
     if(frame){
       base*=mix(.27,.65,stain);
       kind=3;
     }else if(damage<.12||(damage<.29&&edge.x+edge.y>.32+split*.37)){
       kind=0;
       base=vec3(.052,.058,.053)*(.62+rng*.75);
     }else if(rng>.66&&rng<.75&&xy.y>(.39+damage*.25)){
       base=vec3(.41,.37,.31)*(.56+.37*step(.5,fract(xy.y*28.)));
       kind=0;
     }else{
       kind=4;
       base=mix(vec3(.064,.091,.087),vec3(.226,.31,.34),rng);
       base*=clamp(.65*stain+.58,.42,1.1);
       base*=.4+.6*smoothstep(0.,.11,min(inner.x,inner.y));
     }
   }else{
     if(inner.y>-.05&&xy.y<.5&&inner.x>-.034)base*=1.24;
     if(inner.y<-.05&&xy.y>.5)base*=.78;
     kind=kind==20?2:kind==23?3:1;
     base*=clamp(stain*1.24+.26,.55,1.2);
   }
 }
 if (kind==1 || kind==11 || kind==13){
   vec3 dust=texture2D(wall,uv*.14).rgb;
   vec3 concreteHue=kind==1?dust:texture2D(lime,uv*.111).rgb;
   float streak=texture2D(lime,uv*vec2(.115,.023)).g;
   base*=clamp((concreteHue-.49)*1.48+.85,.26,1.22)*clamp((streak-.51)*1.75+.77,.45,1.13);
 }else if (kind==2 || kind==12){
   vec3 b=texture2D(brick,uv*.37).rgb;
   base*=vec3(1.46,1.68,1.7)*b*clamp(texture2D(lime,uv*vec2(.102,.039)).g*1.56,.45,1.2);
 }else if (kind==3 || kind==10){
   vec3 r=texture2D(rust,uv*.65).rgb;
   base*=kind==10?clamp((r-.4)*1.47+.96,.22,1.09):clamp(r*1.51,.28,1.25);
   shine=.08;
 }else if(kind==5){
   base*=texture2D(bark,uv*vec2(.92,.56)).rgb*1.97;
 }else if(kind==14||kind==15||kind==19){
   vec3 cracks=texture2D(concrete,uv*.155).rgb;
   float grime=texture2D(lime,uv*.066).g;
   float growth=texture2D(wall,uv*.048).r*.52+grime*.48;
   if(kind==15){
     base=mix(cracks*.71,vec3(.35,.422,.197)*texture2D(moss,uv*.137).rgb*1.74,smoothstep(.35,.56,growth));
   }else if(kind==19){
     base=mix(cracks*.52,base*.94,smoothstep(.38,.57,cracks.g)*.86);
   }else{
     base=cracks*vec3(.52,.536,.512)*clamp(grime*1.52+.22,.47,1.15);
     base=mix(base,texture2D(moss,uv*.14).rgb*vec3(.43,.58,.21),smoothstep(.583,.655,growth));
     shine=.52*smoothstep(.485,.555,texture2D(wall,uv*.107).r);
   }
 }else if(kind==9){
   base=texture2D(moss,uv*.21).rgb*.86;
 }
 float lambert=max(0.,lit);
 if(kind==6){
   lambert=abs(lit)*.68+.21;
   base*=vec3(.94,1.04,.87);
 }
 float light=shadowAt(P,max(0.,lit));
 float bounce=clamp(.65+n.z*.22+min(P.z,80.)*.0014,.48,.96);
 vec3 ambient=vec3(.73,.822,.883)*bounce;
 vec3 key=vec3(1.04,.872,.593)*lambert*light;
 vec3 color=base*sqrt(ambient*ambient+key*1.18);
 float fresnel=pow(max(0.,1.-max(0.,dot(v,n))),3.);
 if(kind==4){
   vec3 ref=reflect(-v,n);
   float gr=texture2D(wall,uv*.125).g;
   vec3 glaze=env(ref);
   float k=.075+.18*light+.19*fresnel;
   color=mix(base*vec3(.87,.98,1.1),glaze,k*clamp(gr*1.3,.28,.96));
   color*=mix(.67,1.,smoothstep(4.,62.,P.z));
   shine=.7;
 }else if(kind==8){
   vec2 wave=texture2D(wall,P.xy*vec2(.035,.18)).rg-.55;
   vec3 N=normalize(n+vec3(wave*.27,0.));
   vec4 proj=mirrorView*vec4(P,1.);
   vec2 m=proj.xy/max(.01,proj.w)*.5+.5;
   vec2 ripple=vec2(wave.x,wave.y+texture2D(lime,P.xy*vec2(.13,.74)).g-.51);
   vec4 mirror=texture2D(reflection,clamp(m+ripple*vec2(.032,.086),.003,.997));
   vec3 skyColor=env(reflect(-v,N));
   vec3 reflected=mix(skyColor,mirror.rgb,waterMix*mirror.a);
   color=mix(vec3(.048,.142,.133),reflected,.25+.56*fresnel)*(.67+.33*light);
   shine=.95;
 }else if(kind==14){
   color=mix(color,env(reflect(-v,n))*(.36+.44*fresnel),shine*.48);
 }else if(kind==7){
   vec3 stone=texture2D(concrete,uv*.186).rgb;
   float wet=smoothstep(.56,.59,texture2D(wall,uv*.148).r);
   float green=smoothstep(.59,.7,texture2D(lime,uv*.063).g);
   vec3 soil=mix(stone*.68,texture2D(moss,uv*.22).rgb*.81,green);
   color=soil*sqrt(ambient*ambient+key);
   color=mix(color,env(reflect(-v,n))*(.15+.45*fresnel),wet*.73);
   shine=wet;
 }
 color+=vec3(1.,.89,.59)*pow(max(0.,dot(reflect(-sun,n),v)),55.)*shine*light;
 float low=(1.-smoothstep(2.,56.,P.z))*(1.-.84*smoothstep(48.,194.,cameraPosition.z));
 float thin=1.-exp(-max(0.,dist-6.)*(.00187+low*.0031)-.00000265*dist*dist);
 vec3 haze=mix(vec3(.565,.657,.698),vec3(.91,.829,.686),pow(max(dot(-v,vec3(.4,.82,.41)),0.),6.));
 color=mix(color,haze,thin);
 // Match the sky at the actual viewing angle, even above the skyline.
 if(dist>415.)color=mix(color,(env(-v)-.39)/1.069+.39,smoothstep(415.,788.,dist));
 color=clamp((color-.39)*1.069+.39,0.,1.);
 gl_FragColor=vec4(color,1.);
}`


// The water only needs the silhouettes and the broad colour of the quay.
export const mirrorShader=`
varying vec4 T;
varying vec3 P;
void main(){
 if(P.z<.12)discard;
 vec3 n=normalize(cross(dFdx(P),dFdy(P)));
 vec3 col=T.rgb*(.54+.34*max(0.,dot(n,vec3(.76,-.355,.545))));
 float d=distance(P,cameraPosition);
 gl_FragColor=vec4(mix(col,vec3(.61,.71,.72),smoothstep(14.,280.,d)),1.);
}`
export const leafDepth=`
uniform sampler2D canopy;
varying vec4 T;
varying vec2 tile;
void main(){
 float layer=floor(T.a*255.+.5)-16.;
 if(texture2D(canopy,vec2((tile.x+layer)*.5,tile.y)).a<.32)discard;
 gl_FragColor=vec4(0.);
}`
