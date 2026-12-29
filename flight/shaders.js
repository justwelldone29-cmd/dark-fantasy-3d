export const skyFn = `
uniform sampler2D sky;
const vec3 sun = vec3(.760,-.355,.545);
vec3 env(vec3 d){
  d=normalize(d);
  vec2 uv=vec2(0.5-(atan(d.y,d.x)-2.019)/6.2831853,0.5+atan(d.z*1.31,length(d.xy))/3.1415926);
  vec3 c=texture2D(sky,uv).rgb;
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
void main(){
  vec4 p=vec4(position,1.);
  #ifdef USE_INSTANCING
    p=instanceMatrix*p;
  #endif
  P=(modelMatrix*p).xyz;
  T=tint;
  gl_Position=projectionMatrix*viewMatrix*vec4(P,1.);
}`
export const fragmentShader=skyFn+`
varying vec4 T;
varying vec3 P;
uniform sampler2D wall, brick, rust, bark, moss, concrete, lime, sm;
uniform mat4 sunView;
uniform float span;
float shadowAt(vec3 pos,float facing){
 vec3 u=(sunView*vec4(pos,1.)).xyz*.5+.5;
 if(any(lessThan(u,vec3(.001)))||any(greaterThan(u,vec3(.999))))return 1.;
 float d=u.z-(.000065+(1.-facing)*.00031);
 vec2 p=u.xy*span-.5, st=fract(p);
 vec2 a=(floor(p)+.5)/span;
 vec2 b=vec2(1./span,0.);
 float s=mix(step(d,texture2D(sm,a).x),step(d,texture2D(sm,a+b).x),st.x);
 float t=mix(step(d,texture2D(sm,a+b.yx).x),step(d,texture2D(sm,a+b.xx).x),st.x);
 return mix(s,t,st.y);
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
   color=mix(vec3(.052,.146,.146),env(reflect(-v,N)),.14+.59*fresnel)*(.6+.4*light);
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
 float low=1.-smoothstep(2.,56.,P.z);
 float thin=1.-exp(-max(0.,dist-6.)*(.00205+low*.0042)-.0000028*dist*dist);
 vec3 haze=mix(vec3(.565,.657,.698),vec3(.91,.829,.686),pow(max(dot(-v,vec3(.4,.82,.41)),0.),6.));
 color=mix(color,haze,thin);
 color=clamp((color-.39)*1.069+.39,0.,1.);
 gl_FragColor=vec4(color,1.);
}`
