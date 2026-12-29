// The districts south of the roof and either side of the flooded valley.
// Coordinates stay in the same east, north, elevation system as the Blender file.
export function outskirts(THREE, scene, material) {
  let state = 0x98422421
  const rng = () => (state = (Math.imul(state, 1664525) + 1013904223) >>> 0) / 4294967296
  const range = (a,b) => a+(b-a)*rng()
  const pick = array => array[Math.floor(rng()*array.length)]
  const walls = [
    [168,150,125,1], [137,139,124,1], [143,131,112,1],
    [185,149,126,2], [169,119,96,2], [187,162,136,2],
    [90,110,110,3], [87,108,118,3], [115,126,126,3]
  ]
  const glass = [[40,59,62,4],[55,76,80,4],[65,84,86,4],[33,44,47,4],[36,49,53,4],[20,25,24,0],[79,90,90,4]]
  const iron=[64,68,64,3], girder=[90,70,53,3], slab=[113,113,99,1], coping=[144,139,116,1]
  const stone=[89,88,77,1], moss=[[58,73,36,6],[59,79,45,6],[49,62,31,6],[74,87,46,6]]
  const timber=[112,83,55,5]
  const batches = new Map()
  let group, cx, cy, c, s
  function face(color,a,b,d,e) {
    const n = group.p.length / 3
    for (const [x,y,z] of e ? [a,b,d,e] : [a,b,d]) {
      group.p.push(cx+c*x-s*y,cy+s*x+c*y,z)
      group.t.push(...color)
    }
    group.i.push(n,n+1,n+2)
    if (e) group.i.push(n,n+2,n+3)
  }
  function box(color,x,y,z,w,d,h) {
    const a=x-w/2,b=x+w/2,l=y-d/2,r=y+d/2,top=z+h
    face(color,[a,l,z],[b,l,z],[b,l,top],[a,l,top])
    face(color,[b,l,z],[b,r,z],[b,r,top],[b,l,top])
    face(color,[b,r,z],[a,r,z],[a,r,top],[b,r,top])
    face(color,[a,r,z],[a,l,z],[a,l,top],[a,r,top])
    face(color,[a,l,top],[b,l,top],[b,r,top],[a,r,top])
  }
  function tank(x,y,z) {
    for(const i of [-1.6,1.6]) for (const j of [-1.6,1.6])
      box(girder,x+i,y+j,z,.27,.27,3.8)
    box(iron,x,y,z+3.5,5.6,5.6,.38)
    const ring=(i,h,r=2.57)=>[x+r*Math.cos(i*Math.PI/6),y+r*Math.sin(i*Math.PI/6),z+h]
    for(let i=0;i<12;i++){
      face(timber,ring(i,3.85),ring(i+1,3.85),ring(i+1,9.3),ring(i,9.3))
      for(const h of [4.1,6.6,8.85])
        face(iron,ring(i,h,2.61),ring(i+1,h,2.61),ring(i+1,h+.14,2.61),ring(i,h+.14,2.61))
      face(girder,ring(i,9.3,2.9),ring(i+1,9.3,2.9),[x,y,z+10.83])
    }
  }
  function aerial(x,y,z,h,close){
    box(iron,x,y,z,.32,.32,h)
    if(!close) return
    for(let j=0;j<4;j++) {
      const t=z+h*(.48+j*.12)
      box(j===0 ? girder : iron,x,y,t,3.85-j*.66,.17,.15)
    }
    for(const k of [-1,1]) {
      const p=[x+5*k,y,z]
      face(iron,p,[x,y,z+h*.66],[x,y,z+h*.62])
    }
  }

  function build(x,y,w,d,storeys,kind,lod,angle) {
    // Split the horizon into nine cullable sectors, keeping draw calls low.
    const sector = y < -79 ? (x < -105 ? 0 : x > 105 ? 2 : 1)
      : x < 0 ? (y < 48 ? 3 : y < 157 ? 4 : 5)
      : (y < 48 ? 6 : y < 157 ? 7 : 8)
    if (!batches.has(sector)) batches.set(sector,{p:[],t:[],i:[]})
    group=batches.get(sector)
    cx=x; cy=y; c=Math.cos(angle); s=Math.sin(angle)
    const floor=range(3.43,4.05), H=storeys*floor
    const brick=kind>=3 && kind<6, curtain=kind>=6
    const cladding=walls[kind], top=curtain ? iron : coping
    box(cladding,0,0,-.8,w,d,H+.8)
    // Rows of punched openings, ribbon glazing or curtain walls.
    const bay=brick?range(2.94,3.8):range(3.4,5.13)
    for (let side=0;side<4;side++) {
      const A=[-w/2,w/2,w/2,-w/2][side], B=[-d/2,-d/2,d/2,d/2][side]
      const dx=[1,0,-1,0][side],dy=[0,1,0,-1][side]
      const width=side%2?d:w
      const pt=(t,z,q)=>[A+t*dx+q*dy,B+t*dy-q*dx,z]
      const panel=(col,a,b,z,t,q=.073)=>face(col,pt(a,z,q),pt(b,z,q),pt(b,t,q),pt(a,t,q))
      const columns=Math.max(2,Math.round((width-1.6)/bay)), step=(width-1.6)/columns
      const gap=brick ? .29 : curtain ? .036 : .148
      if (lod===0) {
        const failed=Math.floor(range(-2,columns)), damage=range(.03,.24)
        for(let j=0;j<storeys;j++){
          const bottom=j*floor+(curtain ? .43 : .92), upper=(j+1)*floor-.54
          for(let k=0;k<columns;k++){
            const start=.8+(k+gap)*step,end=.8+(k+1-gap)*step
            const broken=rng()<damage || (k===failed&&rng()<.61)
            panel(broken ? glass[5] : pick(glass),start,end,bottom,upper)
            if (brick || k%3===0)
              panel(brick ? stone : iron,start-.07,end+.07,bottom-.13,bottom,.164)
            if (!broken && (curtain || (k+j+side)%3===1))
              panel(iron,start,end,upper-.58,upper-.49,.11)
            if(broken && rng()<.35)
              face(glass[2],pt(start,bottom,.096),pt(end,bottom,.096),pt(start,bottom+.9,.096))
          }
          if(brick && j%4===0) panel(stone,0,width,bottom-.32,bottom-.07,.122)
        }
        if(!brick) for(let j=0;j<=columns;j++){
          const X=.8+step*j
          panel(curtain ? iron : coping,X-.1,X+.1,.2,H,.143)
        }
        // Irregular runs of vegetation hanging down from sills and parapets.
        for(let k=0;k<3;k++){
          const mid=range(.16,.84)*width, z=k===0?H+.52:Math.floor(range(2,storeys))*floor+.84
          const length=range(2,Math.min(11,z))
          for(let i=-3;i<=3;i++){
            const a=mid+i*.54, u=.32+range(0,.15)
            const f=length*range(.44,1)*(1-.16*Math.abs(i)), v=range(-.62,.62)
            face(pick(moss),pt(a+v,z-f,.37),pt(a+u,z-.23,.56),pt(a-u,z+.06,.4))
          }
        }
      } else {
        const stride=lod===1?1:2
        for(let j=0;j<storeys;j+=stride){
          const lo=j*floor+.94, hi= Math.min(H-.58,lo+floor*(stride-.41))
          panel(pick(glass), .74,width-.74,lo,hi,.129)
        }
        if(lod===1 && (!curtain || rng()<.4)){
          const count=brick?columns:Math.ceil(columns/2)
          for(let j=1;j<count;j++){
            const X=j*width/count, margin=brick ? .61 : .3
            panel(cladding,X-margin,X+margin,0,H,.19)
          }
        }
      }
    }
    box(top,0,0,H-.07,w+.51,d+.51,.52)
    const roofType=rng()
    if(roofType<.27 && !brick) {
      let z=H+.45
      const size=range(.68,.89)
      for(let j=0;j<3;j++){
        const span=size*(1-.23*j),h=range(3.7,7.8)
        box(cladding,0,0,z,w*span,d*span,h)
        z+=h
      }
      aerial(0,0,z,range(7,21),lod===0)
    } else {
      const h=range(3.1,6.8)
      box(pick([stone,cladding,slab]),-w*.18,0,H+.39,w*.38,d*.54,h)
      if(roofType>.68 || (brick && lod===0)){
        if(lod===0) tank(w*.22,d*.14,H+.42)
        else box(iron,w*.22,d*.11,H+.43,3.5,4.1,h*.67)
      } else if(roofType>.36) aerial(-w*.18,0,H+.41+h,range(8,19),lod===0)
      if(lod===0) {
        for(let i=0;i<3;i++)
          box(iron,w*.12+i*1.35,-d*.29,H+.42,.71,.65,range(1.7,3.5))
      }
    }
  }

  // Local blocks leave the existing lane and its original sight lines open.
  const blocks=[
    [-84,-5,31,29,16,6],[-39,-8,24,25,10,3],[39,-6,25,28,8,4],[80,-9,29,23,14,1],
    [-106,-55,23,31,12,5],[-63,-53,31,27,19,0],[-14,-54,32,28,7,3],[30,-55,25,31,16,7],
    [77,-54,28,28,10,5],[117,-43,26,22,18,8],
    [-92,39,28,27,9,5],[97,36,31,30,17,1],[-114,83,26,32,18,2],[118,83,26,31,12,3],
    [-166,131,31,30,23,7],[169,130,34,32,26,0]
  ]
  for (const b of blocks) build(...b,0,range(-.2,.2))
  for(let i=-6;i<=6;i++){
    for(let j=-4;j<=6;j++){
      const x=i*52+range(-5,5), y=j*52+range(-5,5)
      if(j>=-1 && (Math.abs(i)<3 || Math.abs(x)<Math.max(145,(y+23)*1.13+26))) continue
      if(j===2 && Math.abs(i)===3) continue
      const lod=j===-2 && Math.abs(i)<=1 ? 0 : Math.abs(i)>4 || j<-3 || j>4 ? 2 : 1
      if(j===2 && Math.abs(i)===4) {
        build(i*53, y, 29,30,17, i>0 ? 8 : 2,1,-.078)
        continue
      }
      build(x,y,range(26,38),range(26,38),Math.floor(range(8,34)),Math.floor(rng()*9),lod,range(-.24,.24))
    }
  }
  // Break up the waterline in the gaps between blocks, beyond the flight area.
  for(let i=-6;i<=6;i++){
    const h=14+Math.floor(range(0,20)+9*Math.cos(i*1.6))
    build(i*62+range(-5,5),range(-297,-277),range(31,49),range(33,50),h,i*i%9,2,range(-.24,.24))
  }
  for (const dir of [-1,1]) {
    for(let i=-2;i<=5;i++)
      build(dir*range(369,392),i*62+range(-7,7),range(32,44),range(28,44),
        Math.floor(range(11,38)),Math.floor(rng()*9),2,range(-.27,.27))
    build(dir*308,267,36,39,32,1,1,.09)
    build(dir*254,212,29,30,19,4,1,-.11)
  }
  for(const [id,batch] of batches){
    const geometry=new THREE.BufferGeometry()
    geometry.setAttribute('position',new THREE.Float32BufferAttribute(batch.p,3))
    geometry.setAttribute('tint',new THREE.Uint8BufferAttribute(batch.t,4,true))
    geometry.setIndex(batch.i)
    geometry.computeBoundingSphere()
    const mesh=new THREE.Mesh(geometry,material)
    mesh.name='Outer district '+id
    scene.add(mesh)
  }
}
