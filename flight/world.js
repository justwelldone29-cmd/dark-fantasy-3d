import * as T from 'three'
import {gunzipSync} from 'fflate'
import {outskirts} from './extension'
import {skyFn,vertexShader,fragmentShader} from './shaders'

function unpack(scene,bytes,material){
 const binary=gunzipSync(bytes)
 const n=new DataView(binary.buffer,binary.byteOffset,4).getUint32(0,true)
 const records=JSON.parse(new TextDecoder().decode(binary.subarray(4,n+4)))
 let offset=n+4
 const dynamic=[]
 for(const [name,count,nind,low,step,transforms] of records) {
    const xyz=new Float32Array(count*3), tint=new Uint8Array(count*4)
    const p=new Uint16Array(binary.buffer,offset+binary.byteOffset,count*3)
    offset+=count*6
    for(let i=0;i<count;i++){
      for(let j=0;j<3;j++)xyz[i*3+j]=low[j]+step[j]*p[j*count+i]
      for(let j=0;j<4;j++)tint[i*4+j]=binary[offset+j*count+i]
    }
    offset+=count*4
    const ix=new Uint16Array(binary.buffer,binary.byteOffset+offset,nind).slice()
    offset+=nind*2
    const g=new T.BufferGeometry()
    g.setAttribute('position',new T.BufferAttribute(xyz,3))
    g.setAttribute('tint',new T.BufferAttribute(tint,4,true))
    g.setIndex(new T.BufferAttribute(ix,1))
    let obj
    if(transforms.length>1){
      obj=new T.InstancedMesh(g,material,transforms.length)
      const mats=transforms.map(a=>new T.Matrix4().fromArray(a))
      mats.forEach((m,i)=>obj.setMatrixAt(i,m))
      obj.frustumCulled=false
      g.computeBoundingSphere()
      const bounds=mats.map(m=>g.boundingSphere.clone().applyMatrix4(m))
      dynamic.push({obj,mats,bounds})
    }else{
      obj=new T.Mesh(g,material)
      obj.matrix.fromArray(transforms[0])
      obj.matrixAutoUpdate=false
      if(/Bentgrass|Pioneer clumps|Roof scree|Conduit|Fireweed|Understory|litter/.test(name))obj.userData.roof=true
    }
    obj.name=name
    scene.add(obj)
 }
 return dynamic
}
function unbase(x){
  const decoded=atob(x),bytes=new Uint8Array(decoded.length)
  for(let i=0;i<decoded.length;i++)bytes[i]=decoded.charCodeAt(i)
  return bytes
}
export async function makeWorld(canvas,assets){
 const renderer=new T.WebGLRenderer({canvas,alpha:false,antialias:true,powerPreference:'high-performance'})
 const scene=new T.Scene(),camera=new T.PerspectiveCamera(54,1,.09,1400)
 camera.up.set(0,0,1)
 const loader=new T.TextureLoader()
 const uniforms={}
 await Promise.all(['sky','concrete','moss','wall','brick','rust','lime','bark'].map(async name=>{
   const tex=await loader.loadAsync('data:image/jpeg;base64,'+assets[name])
   tex.wrapS=T.RepeatWrapping
   tex.wrapT=(name=='sky'?T.ClampToEdgeWrapping:T.RepeatWrapping)
   tex.anisotropy=2
   uniforms[name]={value:tex}
 }))
 const cityMat=new T.ShaderMaterial({uniforms,vertexShader,fragmentShader,side:T.DoubleSide})
 const cull=unpack(scene,unbase(assets.data),cityMat)
 outskirts(T,scene,cityMat)
 const size=Math.min(renderer.capabilities.maxTextureSize,2048)
 const shadow=new T.WebGLRenderTarget(size,size)
 shadow.depthTexture=new T.DepthTexture(size,size,T.UnsignedIntType)
 const sun=new T.OrthographicCamera(-174,174,174,-174,1,710)
 const target=new T.Vector3(0,94,34)
 sun.position.set(.760,-.355,.545).multiplyScalar(335).add(target)
 sun.up.set(0,0,1)
 sun.lookAt(target)
 sun.updateMatrixWorld()
 uniforms.sunView={value:new T.Matrix4().multiplyMatrices(sun.projectionMatrix,sun.matrixWorldInverse)}
 uniforms.sm={value:shadow.depthTexture}
 uniforms.span={value:size}
 scene.overrideMaterial=new T.MeshBasicMaterial({side:T.DoubleSide,colorWrite:false})
 renderer.setRenderTarget(shadow)
 renderer.render(scene,sun)
 renderer.setRenderTarget(null)
 scene.overrideMaterial.dispose()
 scene.overrideMaterial=null
 const background=new T.Mesh(new T.SphereGeometry(1140,48,32),new T.ShaderMaterial({
   side:T.BackSide,depthWrite:false,uniforms:{sky:uniforms.sky},
   vertexShader:'varying vec3 D;void main(){D=position;gl_Position=projectionMatrix*viewMatrix*vec4(cameraPosition+position,1.);}',
   fragmentShader:skyFn+' varying vec3 D; void main(){gl_FragColor=vec4(env(D),1.);}'
 }))
 background.frustumCulled=false
 background.renderOrder=10
 scene.add(background)
 const frustum=new T.Frustum(),vp=new T.Matrix4()
 const close=scene.children.filter(m=>m.userData.roof)
 function quality(q){
   const w=canvas.clientWidth,h=canvas.clientHeight
   if(!w||!h)return
   const maxPixels=w<1100?830000:2080000
   const ratio=Math.min(devicePixelRatio,2.1,Math.sqrt(maxPixels/(w*h)))*q
   camera.aspect=w/h
   camera.fov=Math.max(52,Math.min(83,2*Math.atan(.92/camera.aspect)*180/Math.PI))
   camera.updateProjectionMatrix()
   const width=Math.round(w*ratio),height=Math.round(h*ratio)
   if(canvas.width!==width||canvas.height!==height)renderer.setSize(width,height,false)
 }
 quality(1)
 const focus=new T.Vector3()
 function draw(pos,yaw,pitch){
   camera.position.set(pos.x,pos.y,pos.z)
   focus.set(Math.sin(yaw)*Math.cos(pitch),Math.cos(yaw)*Math.cos(pitch),Math.sin(pitch)).add(camera.position)
   camera.lookAt(focus)
   camera.updateMatrixWorld()
   frustum.setFromProjectionMatrix(vp.multiplyMatrices(camera.projectionMatrix,camera.matrixWorldInverse))
   for(const {obj,mats,bounds} of cull){
     let count=0
     for(let j=0;j<bounds.length;j++){
       if(!frustum.intersectsSphere(bounds[j]))continue
       if(camera.position.distanceTo(bounds[j].center)>165+7*bounds[j].radius)continue
       obj.setMatrixAt(count++,mats[j])
     }
     obj.instanceMatrix.needsUpdate=true
     obj.count=count
     obj.visible=count>0
   }
   for(const mesh of close)mesh.visible=Math.hypot(pos.x,pos.y-8,pos.z-30)<59
   renderer.render(scene,camera)
 }
 return {draw,quality}
}
