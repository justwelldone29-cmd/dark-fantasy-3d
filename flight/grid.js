// One metre per unit. The map and the streamed meshes use the same lots.
export const STEP=64
export const stops=[
 ['Крыша',0,0,31.2,0,5.3],['Биржа',19,55,48,-28.7,5.4],
 ['Переход',2,34,20,-2.27,13.8],['Панорама',5,-42,128,-2,-25],
 ['Мост',-92,-183,32,63,-7],['Парк',-188,-114,21,-53,3],
 ['Порт',185,-167,17,49,1],['Эстакада',209,102,17,93,-6]
]
export function random(i,j,salt=0){
 let seed=Math.imul(i,284927581)^Math.imul(j,11257391)^Math.imul(salt+37,27003479)
 seed=Math.imul(seed^(seed>>>16),0x45d9f3b)
 return (a=0,b=1)=>{
   seed=(seed+0x6d2b79f5)|0
   let t=Math.imul(seed^seed>>>15,1|seed)
   t=t+Math.imul(t^t>>>7,61|t)^t
   return a+(b-a)*((t^t>>>14)>>>0)/4294967296
 }
}
export const mod=(a,b)=>a-b*Math.floor(a/b)
export const river=j=>mod(j+3,19)<2
export const crossing=i=>mod(i,9)===0
export const onPier=(i,j)=>j===-1 && (i===4||i===5)
export const park=(i,j)=>j===-1 && i===-4
// Centres, widths, depths, rooflines and rotations of the original Blender buildings.
export const core=[
 [0,-2.4,23.5,26.8,28.4,0],[-38,129,38,32,29,-15],[53,165,32,36,79.38,17],
 [-93,162,28,40,108.9,-12],[108,135,32,31,69,20],[-1,183,34,36,32.67,-14],
 [-48,74,28,32,58.08,-9],[46,76,33,32,43.56,13],[-25.82,65,12.4,26,21.78,-8],
 [26,111,24,25,39.93,9],[48,39,25,21,47.19,9],[-31,33,26,20,25.41,-13],
 [-2,95,24,19,14.52,-15],[17,39,16,19,18.15,15],
 [-157,243,45,38,134.31,-18.63],[-50,228,39,33,83.49,18.92],[-30,262,31,33,61.71,10.59],
 [47,234,37,35,61.71,-17.42],[125,224,29,26,94.38,13.8],[174,212,37,44,112.53,10.62],
 [-66,340,43,43,105.27,2.54],[49,338,31,48,87.12,8.02]
].map(([x,y,w,d,h,angle])=>({x,y,w,d,h,angle:angle*Math.PI/180}))
export function lot(i,j){
 const x=i*STEP,y=j*STEP
 const r=random(i,j,7)
 const data={i,j,x,y,buildings:[],land:'town'}
 const empty=land=>({...data,land})
 if(river(j))return empty('water')
 if(onPier(i,j))return empty('port')
 if(park(i,j))return empty('wheel')
 if(j>=0&&j<=5&&Math.abs(i)<=3){
   if(Math.abs(i)<=1 && j<=5 && (j!==0 || !i))return empty('old')
   if((j===2&&Math.abs(i)===2)||(j===3&&Math.abs(i)===2)||(j===4&&Math.abs(i)===2)||(i===3&&(j===3||j===4)))return empty('old')
 }
 // A patchwork of low-rise brick, residential, civic and financial districts.
 const zone=random(Math.floor((i+1)/4),Math.floor(j/3),18)()
 const coast=river(j-1)||river(j+1)
 const central=Math.hypot(i,j-1)<5
 if((i===2 && j===1)||(i===-3 && j===-1)||(!central && r()<(coast?.18:.11)))return empty('grove')
 if(!central && !coast && r()<.056)return empty('water')
 const pair=r()<(zone<.4?.53:.18)
 const axis=r()>.5
 const high=zone>.68 || r()<.13
 const angle=(central||r()>.88)?r(-.15,.15):0
 for(let k=0;k<1+Number(pair);k++){
   const off=pair? (k?12:-12) : 0
   const w=pair&&axis?r(14,19):r(27,39)
   const d=pair&&!axis?r(14,19):r(26,38)
   const u=x+(axis?off:0)+r(-1,1),v=y+(!axis?off:0)+r(-1,1)
   let n=pair?Math.floor(r(3,14)):Math.floor(r(5,high?37:21))
   if(i===-1&&j===0)n=11
   if(i===1&&j===0)n=8
   if(coast)n=Math.min(n,Math.floor(r(4,13)))
   if(i===0&&j===6)n=18
   if(i===2&&j===6)n=42
   if(Math.abs(i)===2&&j===5)n=19
   const kind=n>=23?Math.floor(r(2,5)):Math.floor(r(0,5))
   const floor=r(3.35,3.98)
   const step=n>16&&r()>.45
   data.buildings.push({x:u,y:v,w,d,n,floor,h:n*floor+.64,kind,angle,step})
 }
 return data
}
