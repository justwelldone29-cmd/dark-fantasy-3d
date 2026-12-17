extends Node3D
## The bridge approach to Greywatch. All shapes here are local to the town;
## the legacy pass, gate switch, settlement and the dragon remain separate.

const MASON = preload("res://art/greywatch_gate/gate_masonry.res")
const PAVING = preload("res://art/greywatch_gate/gate_paving.res")
const ROAD = preload("res://shaders/greywatch_foundation.gdshader")
const PLANK = preload("res://art/willow_cabins/planks.res")
const ROCK_COLOR = preload("res://art/Rock058_1K-JPG_Color.jpg")
const ROCK_NORMAL = preload("res://art/Rock058_1K-JPG_NormalGL.jpg")
const ROCK_ROUGH = preload("res://art/Rock058_1K-JPG_Roughness.jpg")
const BOULDER_BANK = preload("res://scripts/ForestDebris.gd")
const LEAF = preload("res://art/willow/fern_3.res")
const CREST = preload("res://shaders/greywatch_standard.gdshader")
const CENTER_Z := -29.95
const MOUTH := 2.67
const TOWER := Vector2(6.76,-29.89)
const CLOTH_ROOTS: Array[Vector3] = [Vector3(-5.83,5.62,-30.88),Vector3(3.92,6.11,-30.84)]
const FRIEZE := Color("#9c978d")
const RIM := Color("#afa398")
const CHARCOAL := Color("#544d42")
const FERRIC := Color("#625b50")

var land:Node3D
var surf:Dictionary = {}
var palette:Dictionary = {}
var rng:=RandomNumberGenerator.new()
var verdict_points:Array[Vector4] = []
var retired:=0
var original_solid:=0
var _triangles:=0
var _skin_count:=0
var _ground_paths:=0

func build(world:Node3D,removed:int,solid_before:int)->void:
	land=world
	name="GreywatchGateSkin"
	retired=removed
	original_solid=solid_before
	rng.seed=160923
	_curtain(-23.3,-4.58,-1)
	_curtain(4.29,23.2,1)
	_gable_roof()
	_gate_throat()
	_shoulder()
	_sunken_left_buttress()
	_round_shoulder_collision()
	_worn_forecourt()
	_verge()
	_brackets()
	_commit_world()
	_gate_shadows()
	_standard()

func report()->Dictionary:
	return {"triangles":_triangles,"mesh_nodes":_skin_count,"retired_render_pieces":retired,"old_colliders":original_solid,
		"cobbles":_ground_paths,"verge":verdict_points.size(),"pbr":MASON.normal_enabled and MASON.ao_enabled}

func verify_verge()->bool:
	# Check the authored populations, not a headless MultiMesh data readback.
	if verdict_points.size()<20:
		return false
	for q:Vector4 in verdict_points:
		if absf(q.x) < 3.04 + q.w or q.z > -29.82:
			return false
		var probe:=to_global(Vector3(q.x,q.y,q.z))
		if absf(probe.y-land.surface_height(probe.x,probe.z))>.055:
			return false
	return true

func _earth(p:Vector2)->float:
	var q:=to_global(Vector3(p.x,0.,p.y))
	return float(land.surface_height(q.x,q.z))-global_position.y

func _shade(image:Color, variation:float)->Color:
	return image.lightened(variation*.22) if variation>=0. else image.darkened(-variation*.27)

func _warp_front(x:float,y:float)->float:
	return CENTER_Z-.36*(1.-clampf(y/6.1,0.,1.))-.058*sin(.73*x)-.041*cos(1.7+x*.43)

func _crest_y(x:float)->float:
	return 5.79+.16*sin(.62*x)+.13*cos(.29*x-1.6)+.10*sin(x*1.72)

func _curtain(start:float,end:float,sign_:int)->void:
	# Large unbroken stone face, small variable y/x panels, and stones in
	# scattered patches instead of outlining every edge the same way.
	var bays:=ceili((end-start)/1.16)
	for i in bays:
		var xa:=lerpf(start,end,i/float(bays))
		var xb:=lerpf(start,end,(i+1)/float(bays))
		var low_a:=minf(-.51,_earth(Vector2(xa,CENTER_Z))-.31)
		var low_b:=minf(-.50,_earth(Vector2(xb,CENTER_Z))-.31)
		var top_a:=_crest_y(xa)
		var top_b:=_crest_y(xb)
		for course in 7:
			var c:=course/7.
			var next:float=(course+1)/7.
			var ay:=lerpf(low_a,top_a,c)
			var by:=lerpf(low_b,top_b,c)
			var cy:=lerpf(low_b,top_b,next)
			var dy:=lerpf(low_a,top_a,next)
			var a:=Vector3(xa,ay,_warp_front(xa,ay))
			var b:=Vector3(xb,by,_warp_front(xb,by))
			var cc:=Vector3(xb,cy,_warp_front(xb,cy))
			var d:=Vector3(xa,dy,_warp_front(xa,dy))
			var near_ground:=1.-smoothstep(-.30,1.58,(ay+dy)*.5)
			var color:=Color("#a6a197").lerp(Color("#5d6252"),near_ground*.37)
			color=_shade(color,sin(i*.88+course*.53)*.19+cos(i*.47-course)*.13)
			_quad("face",a,b,cc,d,Vector3.FORWARD,color,Vector2(.31,.33))
		var crest_a:=Vector3(xa,top_a,_warp_front(xa,top_a)-.044)
		var crest_b:=Vector3(xb,top_b,_warp_front(xb,top_b)-.044)
		_quad("face",crest_a,crest_b,Vector3(xb,top_b+.02,-28.73),Vector3(xa,top_a+.02,-28.74),Vector3.UP,
			Color("#9b9b93"),Vector2(.48,.44))
		if i in [3,4,8,11,13,16] or i==bays-2:
			for n in [0,1,3]:
				if (i+n+sign_)%5==0:
					continue
				var px:float=lerpf(xa,xb,.55+.144*sin(i*1.9+n))
				var py:float=low_a+.55+n*.48+.14*cos(i*2.7)
				var place:=Vector3(px,py,_warp_front(px,py)-.046-.037*(i%3))
				_hewn("grain",place,Vector3(.68+absf(cos(i))* .61,.31+.116*sin(i*2.2-n),.31),
					Vector3(.034*cos(i*1.5),-.09*cos(i*.9+n),.034*sin(i*.88+n)),_shade(FRIEZE,.49*sin(i*1.77+n)),i*17+n)
	# Capstones are buried in the parapet below, with broken or missed places.
	var x:=start+.18
	var j:=0
	while x<end-.25:
		var dx:=rng.randf_range(.85,1.86)
		var span:=minf(dx,end-x)
		var cx:=x+span*.49
		var h:=_crest_y(cx)
		_hewn("grain",Vector3(cx,h+.064,-29.71+.035*cos(j*1.16)),Vector3(span*.987,.30,.87),
			Vector3(.022*sin(j*3.1),-.04*cos(j*1.63),.043*sin(j*2.9)),_shade(RIM,.49*sin(j*1.7+sign_)),220+j*7)
		x+=dx
		j+=1
	var towers:PackedFloat32Array = [-22.15,-19.77,-17.67,-14.92,-12.97,-10.23,-7.86,-5.27] if sign_<0 else [5.02,8.56,10.96,14.12,16.22,18.64,21.64]
	var peaks:PackedFloat32Array = [.88,.61,1.02,.37,.79,.0,.58,.87] if sign_<0 else [.52,.39,.73,1.02,0.,.75,.95]
	for i in towers.size():
		var cx:=towers[i]
		var height:=peaks[i]
		if height <= .08:
			continue
		var w:=1.01+.31*cos(i*2.1+sign_)
		var y:=_crest_y(cx)
		_hewn("grain",Vector3(cx,y+height*.48-.03,-29.73),Vector3(w,height+.083,.63),
			Vector3(.013*sin(i*2.3),.08*sin(i*1.48+sign_),.066*cos(i*1.82)),_shade(FRIEZE,.54*sin(i*2.2)),300+sign_*17+i)
		if height>.54:
			_hewn("grain",Vector3(cx-.06*sin(i),y+height+.026,-29.71),Vector3(w*1.17,.155,.73),
				Vector3(.015,.095*sin(i),-.019*cos(i)),_shade(RIM,.25*cos(i*2.1)),320+i)
	# Four wide sloped buttresses stagger; the far untouched wall remains on
	# either side as a practical continuation rather than a new perimeter.
	for k in [-19.70,-12.76,13.50,20.31]:
		if k<start or k>end:
			continue
		var lift:float=4.14+.26*sin(k)
		var ground:=_earth(Vector2(k,-30.42))-.28
		var base:float=1.01+.23*cos(k)
		for row in 7:
			var t:=row/7.
			var u:float=(row+1)/7.
			var ya:=lerpf(ground,lift,t)
			var yb:=lerpf(ground,lift,u)
			var front:=lerpf(-30.70,-29.87,t)
			var w:float=lerpf(base,.62,t)
			_hewn("grain",Vector3(k+.08*sin(row+k),(ya+yb)*.5,front),Vector3(w,yb-ya+.029,.72),
				Vector3(-.13+.021*cos(row),-.09*sin(k)*t,.064*cos(row*1.4)),_shade(FRIEZE,.44*sin(k+row*2.4)),int(absf(k)*7)+row)

func _gate_throat()->void:
	# Keep an actual tall walk/cart aperture. Kept central void at the
	# original width, deep closed soffit and two handcrafted open gate leafs.
	var spring:=2.04
	var face:float=-30.87
	var back:float=-26.34
	for side: int in [-1,1]:
		var foot:=_earth(Vector2(side*3.18,face))-.47
		var courses:=5
		for row in courses:
			var ay:=lerpf(foot,spring,row/float(courses))
			var by:=lerpf(foot,spring,(row+1)/float(courses))
			var joint:=.05*sin(row*2.9+side*.7)
			var x:=side*3.20+joint
			_hewn("grain",Vector3(x,(ay+by)*.5,face+.21-.06*cos(row*1.74)),
				Vector3(.90+ .16*cos(row*.8+side),by-ay+.14,.99),Vector3(.017*sin(row*3.2),.011*side,.025*cos(row*1.9)),
				_shade(RIM,.35*cos(row+side)),53+row*3+side)
			var z:float=back-.06*sin(row*2.6)
			_hewn("grain",Vector3(side*3.14,(ay+by)*.5,z),Vector3(.89,by-ay+.11,.63),
				Vector3(.014*cos(row),.09*cos(row+side),.021*side),_shade(FRIEZE,.29*sin(row*2.18)),53+row*3+side)
			var inside:=side*(MOUTH+.041)
			_quad("face",Vector3(inside,ay,face),Vector3(inside,ay,back),Vector3(inside,by,back),Vector3(inside,by,face),
				Vector3.LEFT*side,Color("#80796c"),Vector2(.34,.32))
		_gate_leaf(side,foot+.49)
		var torch_plate:=Vector3(side*3.89,2.77 if side<0 else 2.98,face-.36)
		_hewn("grain",torch_plate+Vector3(0.,-.25,.14),Vector3(.56,.71,.37),Vector3(.03,0.,.06*side),FRIEZE,18+side)
		_rod("iron",torch_plate+Vector3(0.,-.33,.04),torch_plate+Vector3(0.,.05,-.28),.125,.144,FERRIC)
		_rod("iron",torch_plate+Vector3(0.,-.34,.058),torch_plate+Vector3(0.,.04,-.26),.086,.096,FERRIC.lightened(.11))
	var count:=15
	for i in count:
		var lo:=PI*i/count
		var hi:=PI*(i+1)/count
		var tint:=_shade(RIM,.38*sin(i*2.83)+.18*cos(i*4.77))
		# The small seams between hand-carved stones reveal true masonry,
		# never sky. Both fronts are backed by a continuous mortar ring.
		for end in [0,1]:
			var mortar:float=face+.179 if end==0 else back-.179
			var inner_a:=_arch(lo,spring,2.658,2.317,mortar)
			var inner_b:=_arch(hi,spring,2.658,2.317,mortar)
			var outer_a:=_arch(lo,spring,3.586,3.151,mortar+.18)
			var outer_b:=_arch(hi,spring,3.586,3.151,mortar+.18)
			_quad("face",inner_a,inner_b,outer_b,outer_a,Vector3.FORWARD if end==0 else Vector3.BACK,
				Color("#6d675b"),Vector2(.33,.31))
		_arch_key(lo,hi,spring,face, i==count/2, tint, i)
		_arch_key(lo,hi,spring,back, i==count/2, tint.darkened(.11), i, true)
		var a:=_arch(lo,spring,2.67,2.33,face+.021)
		var b:=_arch(hi,spring,2.67,2.33,face+.021)
		var c:=_arch(hi,spring,2.67,2.33,back-.032)
		var d:=_arch(lo,spring,2.67,2.33,back-.032)
		var va:=Vector3(-cos((lo+hi)*.5),-sin((lo+hi)*.5),0.)
		_quad("face",a,b,c,d,va,Color("#77776f").lightened(.047*cos(i*2.3)),Vector2(.33,.31))
	# Spandrel arcs close the original beam space without leaving see-through
	# roof holes. Above it a roofed lookout breaks the main curtain line.
	for i in count:
		var a:=_arch(PI*i/count,spring,3.55,3.11,face+.25)
		var b:=_arch(PI*(i+1)/count,spring,3.55,3.11,face+.25)
		_quad("face",a,b,Vector3(b.x,5.82,face+.48),Vector3(a.x,5.82,face+.48),
			Vector3.FORWARD,Color("#97988f").lightened(.049*sin(i*2.8)),Vector2(.315,.30))
		a.z=back-.24
		b.z=back-.24
		_quad("face",a,b,Vector3(b.x,5.71,back-.42),Vector3(a.x,5.71,back-.42),
			Vector3.BACK,Color("#959389"),Vector2(.312,.30))
	var top:=Vector3(0.,5.665,face-.044)
	for i in 6:
		var x:float=(i-2.5)*1.13
		_hewn("grain",top+Vector3(x,.045*sin(i*2.8),.048*cos(i*.9)),Vector3(1.17,.255,.47),
			Vector3(.012*cos(i),0.,.022*sin(i*3.31)),_shade(RIM,.32*sin(i*2.7)),64+i)
	# A decorative masonry ward above the keystone, not a Skyrim symbol.
	var mark:=Vector3(.05,5.51,face-.22)
	var stone:Color=Color("#77786b")
	_hewn("grain",mark,Vector3(.59,.43,.20),Vector3(.01,.08,-.075),stone,16)
	for side: float in [-1.,1.]:
		_rod("iron",mark+Vector3(.00,.09,-.116),mark+Vector3(.13*side,-.04,-.123),.038,.014,Color("#aaaa89"))
	_rod("iron",mark+Vector3(.0,-.116,-.126),mark+Vector3(.0,.13,-.126),.038,.014,Color("#b2b18c"))

func _arch(a:float, spring:float, radius:float,rise:float,z:float)->Vector3:
	var y:=sin(a)*rise
	return Vector3(cos(a)*radius,spring+y,z+.078*y)

func _arch_key(low:float,high:float,spring:float,z:float,key:bool,tone:Color,idx:int,reverse:=false)->void:
	var span:float=3.36+ .14*sin(idx*2.65)+(0.18 if key else 0.)
	var height:float=3.01+.072*cos(idx*3.)+(0.105 if key else 0.)
	var cut:float=.009+.005*absf(sin(idx*3.4))
	var outside:=1. if reverse else -1.
	var old: Array[Vector3] = [_arch(low+cut,spring,2.67,2.33,z+.34*-outside),
		_arch(low+cut,spring,span,height,z+.34*-outside),_arch(high-cut,spring,span,height,z+.34*-outside),
		_arch(high-cut,spring,2.67,2.33,z+.34*-outside)]
	var chamfered: Array[Vector3] = [_arch(low+cut+.026,spring,2.715,2.369,z+.123*outside),
		_arch(low+cut+.021,spring,span-.076,height-.061,z+.118*outside),
		_arch(high-cut-.024,spring,span-.064,height-.074,z+.122*outside),
		_arch(high-cut-.025,spring,2.725,2.369,z+.145*outside)]
	if key:
		for i in chamfered.size():
			chamfered[i].z+=outside*.132
	var centered: Vector3=(old[0]+old[1]+old[2]+old[3])*.25
	var outward:=Vector3.BACK*outside
	for j in 4:
		var k:=(j+1)%4
		var n:=((old[j]+old[k])*.5-centered).normalized()+outward*.45
		_quad("grain",old[j],old[k],chamfered[k],chamfered[j],n,tone.darkened(.115),Vector2(.67,.59))
	_quad("grain",chamfered[0],chamfered[1],chamfered[2],chamfered[3],outward,tone,Vector2(.92,.77))

func _gate_leaf(side:float,ground:float)->void:
	var x:=side*2.829
	var z0:=-29.47
	for i in 8:
		var z:=z0+i*.365+.047*sin(i*1.70+side)
		var w:=.366+.049*cos(i*2.8-side)
		var high:=4.17+.075*sin(i*1.64+side)
		_hewn("wood",Vector3(x,(ground+high)*.5,z),Vector3(.311,high-ground+.035,w),
			Vector3(.008*sin(i*2.9),.012*cos(i*1.17),-.01*side),_shade(Color("#aaa18b"),.41*sin(i*2.3+side)),94+i)
	for y in [.49,1.80,3.71]:
		_rod("iron",Vector3(x-side*.18,ground+y,z0-.14),Vector3(x-side*.17,ground+y+.015,z0+2.79),.131,.062,FERRIC)
		for j in [0,2,4,7]:
			var q:=Vector3(x-side*.219,ground+y+.008*sin(j*3.85),z0+.12+j*.362)
			_hewn("iron",q,Vector3(.061,.098,.079),Vector3(0.,.08*sin(j*2.),.10*side),Color("#787061"),43+j)
	_rod("wood",Vector3(x-side*.21,ground+.60,z0+2.45),Vector3(x-side*.21,ground+3.72,z0+.20),.164,.137,FRIEZE.darkened(.11))

func _gable_roof()->void:
	var z0:=-30.71
	var z1:=-25.68
	var e:=7.18
	var cap_x:=-.58
	var p:=8.95
	# Offset ridge and narrower eaves closed underneath; overlapping plank
	# faces present no straight rectangular slab profile from below.
	for side: int in [-1,1]:
		for i in 8:
			var xp:=lerpf(cap_x,side*3.98,i/8.)
			var xq:=lerpf(cap_x,side*3.98,(i+1)/8.)
			var yp:=lerpf(p,e,i/8.)+.079*sin(i*PI/8.)
			var yq:=lerpf(p,e,(i+1)/8.)+.079*sin((i+1)*PI/8.)
			var front:=z0+.046*sin(i*2.14)
			var rear:=z1+.066*cos(i*2.3)
			var a:=Vector3(xp,yp,front)
			var b:=Vector3(xq,yq,front)
			var c:=Vector3(xq,yq+.045*sin(i),rear)
			var d:=Vector3(xp,yp+.045*sin(i-1),rear)
			var tone:=_shade(Color("#756b58"),.28*sin(i*2.7+side))
			_quad("wood",a,b,c,d,Vector3.UP,tone,Vector2(.57,.53))
			_quad("wood",a-Vector3.UP*.135,b-Vector3.UP*.135,c-Vector3.UP*.135,d-Vector3.UP*.135,Vector3.DOWN,
				Color("#6b6259"),Vector2(.57,.53))
			_rod("wood",a-Vector3.UP*.102,b-Vector3.UP*.102,.148,.190,CHARCOAL)
			_rod("wood",c-Vector3.UP*.102,d-Vector3.UP*.102,.145,.182,CHARCOAL)
		for z in [z0+.30,z1-.28]:
			var facing:=Vector3.FORWARD if z<-28. else Vector3.BACK
			var side_x:=side*3.79
			var a:=Vector3(cap_x,e-.11,z)
			var b:=Vector3(side_x,e-.11,z)
			var c:=Vector3(cap_x,p-.12,z)
			_tri("wood",a,b,c,facing,Color("#8b806d"),_uv(a,facing),_uv(b,facing),_uv(c,facing))
		var left_edge:=Vector3(side*3.98,e,z0+.031)
		var right_edge:=Vector3(side*3.98,e-.031,z1+.05)
		_quad("wood",left_edge,right_edge,right_edge-Vector3.UP*.154,left_edge-Vector3.UP*.154,
			Vector3.RIGHT*side,CHARCOAL,Vector2(.59,.62))
		_rod("wood",left_edge-Vector3.UP*.127,right_edge-Vector3.UP*.127,.163,.189,CHARCOAL)
	for z in [z0+.34,z1-.34]:
		var face:=Vector3.FORWARD if z<-28. else Vector3.BACK
		_quad("wood",Vector3(-3.52,5.69,z),Vector3(3.52,5.69,z),Vector3(3.52,e-.08,z),Vector3(-3.52,e-.08,z),
			face,Color("#a39c84"),Vector2(.53,.48))
		for x in [-3.46,-2.14,-.69,.67,2.04,3.41]:
			var vz:float=z+face.z*.10
			_rod("wood",Vector3(x,5.72,vz),Vector3(x+.035*cos(x*2.8),e-.08,vz),.132,.193,CHARCOAL)
			if absf(x)<2.7 and absf(x)>.64:
				var sign_:=signf(x)
				var hot:float=x+sign_*.34
				_hewn("iron",Vector3(hot,6.58,vz+face.z*.035),Vector3(.47,.67,.092),Vector3(0.,0.,-.029*sin(x)),Color("#353431"),37)
				_rod("wood",Vector3(hot-.29,6.23,vz+face.z*.074),Vector3(hot+.28,6.23,vz+face.z*.074),.132,.135,Color("#7f725c"))
		_rod("wood",Vector3(-3.71,e-.13,z+face.z*.08),Vector3(3.68,e-.13,z+face.z*.08),.19,.25,CHARCOAL)
		_rod("wood",Vector3(-3.74,5.89,z+face.z*.10),Vector3(3.76,5.89,z+face.z*.10),.229,.26,CHARCOAL)
	# Closed gallery deck and actual wooden side cheeks. The outer facade,
	# inner gallery and arch meet without gaps when viewed from the yard.
	for side: int in [-1,1]:
		var x:=side*3.56
		var tone:=Color("#887e70")
		_quad("wood",Vector3(x,5.63,z0+.24),Vector3(x,5.63,z1-.22),
			Vector3(x,7.23,z1-.22),Vector3(x,7.24,z0+.24),Vector3.RIGHT*side,tone,Vector2(.63,.55))
		var y:=5.54
		_rod("wood",Vector3(x,y,z0-.006),Vector3(x,y,z1+.052),.236,.253,CHARCOAL)
	for i in 12:
		var a:=lerpf(-3.56,3.54,i/12.)+.032*cos(i*2.7)
		var b:=lerpf(-3.56,3.54,(i+1)/12.)+.032*cos((i+1)*2.7)
		var c:=_shade(Color("#7d7160"),.29*sin(i*2.71))
		var y:=5.591+.011*sin(i*1.98)
		_quad("wood",Vector3(a,y,z0+.009),Vector3(b,y,z0+.009),Vector3(b,y,z1+.015),Vector3(a,y,z1+.015),
			Vector3.DOWN,c,Vector2(.56,.54))
	for z in [z0+.14,-29.,-27.9,z1-.09]:
		_rod("wood",Vector3(-3.59,5.55,z),Vector3(3.59,5.56,z),.182,.203,CHARCOAL)
	_rod("wood",Vector3(cap_x,p+.011,z0-.21),Vector3(cap_x,p+.012,z1+.18),.154,.193,CHARCOAL)

func _shoulder()->void:
	# One battered watch turret at the east shoulder. Stonework creeps left
	# as it rises; surviving high merlons are uneven and lie behind two gaps.
	var floor:=_earth(TOWER)-.42
	var stages:PackedFloat32Array=[floor,.02,.28,.61,1.08,1.91,2.77,3.54,4.36,5.08,5.81,6.42,7.23,7.78,8.05,8.36,8.54]
	var radius:PackedFloat32Array=[2.52,2.54,2.58,2.49,2.41,2.37,2.32,2.29,2.24,2.21,2.21,2.18,2.12,2.09,2.28,2.21,2.17]
	var n:=30
	for course in range(stages.size()-1):
		for k in n:
			var a:=TAU*k/n
			var b:=TAU*(k+1)/n
			var q:=_drum(a,stages[course],radius[course])
			var r:=_drum(b,stages[course],radius[course])
			var s:=_drum(b,stages[course+1],radius[course+1])
			var t:=_drum(a,stages[course+1],radius[course+1])
			var mid:=(a+b)*.5
			var facing:=Vector3(cos(mid),0.,sin(mid))
			# True slit volume, recessed at the front rather than a black decal.
			if (k==19 and course in [6,7]) or (k==24 and course in [9,10]):
				_slit(q,r,s,t,facing,stages[course],stages[course+1],k+course)
				continue
			var shade:=Color("#a6a296").lerp(Color("#5f6550"),.34*(1.-smoothstep(.0,2.12,stages[course])))
			shade=_shade(shade,.21*sin(mid*3.+course*.63)+.11*cos(mid*11.))
			var u:=a*radius[6]*.31
			var uv:=b*radius[6]*.31
			var low:float=stages[course]*.32
			var high:float=stages[course+1]*.32
			_tri("face",q,r,s,facing,shade,Vector2(u,low),Vector2(uv,low),Vector2(uv,high))
			_tri("face",q,s,t,facing,shade,Vector2(u,low),Vector2(uv,high),Vector2(u,high))
	# Interrupted horizontal repair courses, coarsely tooled arrow loops and
	# a sawed-off crown instead of repeating cone/turret modules.
	for angle: float in [2.83,3.18,3.49,3.83,4.34,4.56,4.99,5.23,5.66,6.06]:
		for y in [1.01,2.12,3.02,6.44]:
			if sin(angle*6.66+y*9.1)<-.44:
				continue
			var sum:float=angle+.061*sin(y*2.7)
			var pt:=_drum(sum,y,lerpf(2.42,2.21,(y-1.)/6.)+.034)
			_hewn("grain",pt,Vector3(.52+.166*cos(angle*8.+y),.28+.07*sin(y*2.9),.244),
				Vector3(.03,PI*.5-sum,.058*cos(angle*11.2+y)),_shade(RIM,.49*sin(angle*14.+y)),int(sum*33+y*7.))
	var crest:PackedFloat32Array=[.12,.34,.86,1.23,.54,.04,.14,.53,.98,1.37,.82,.16,.0,.58,.97,1.19,.44]
	for i in crest.size():
		var a:=TAU*(i+.22)/crest.size()
		var height:=crest[i]
		var z:float=8.54+.062*sin(i*1.6)
		var q:=_drum(a,z,1.97)
		var yaw:float=-(a-PI*.5)
		_hewn("grain",q,Vector3(.73,.315,.478),Vector3(-.053*sin(i),yaw,.075*sin(i*2.1)),
			_shade(RIM,.38*cos(i*2.7)),587+i)
		if height < .27:
			continue
		var w:=.53+.22*sin(i*1.71)
		_hewn("grain",q+Vector3.UP*(height*.49+.17),Vector3(w,height+.08,.51),Vector3(.042,yaw+.039*cos(i),.094*sin(i*2.31)),
			_shade(FRIEZE,.22*cos(i*3.4)),602+i)
		if height>.54 and i not in [3,9]:
			_hewn("grain",q+Vector3.UP*(height+.20),Vector3(w+.137,.19,.59),Vector3(.089*sin(i),yaw,-.116*cos(i*2.6)),
				_shade(RIM,.18*cos(i*3.7)),605+i)
	var center:=_drum(0.,8.42,0.)
	for k in n:
		var a:=_drum(TAU*k/n,8.42,2.09)
		var b:=_drum(TAU*(k+1)/n,8.42,2.09)
		_tri("face",center,a,b,Vector3.UP,Color("#969188"),Vector2.ZERO,Vector2(a.x,a.z)*.32,Vector2(b.x,b.z)*.32)

func _drum(a:float, y:float, r:float)->Vector3:
	var wobble:=1.+.017*sin(a*7.+y*.67)+.023*cos(a*3.+y*.38)
	return Vector3(TOWER.x+cos(a)*r*wobble-.0145*y,y,TOWER.y+sin(a)*r*wobble+.029*y)

func _slit(a:Vector3,b:Vector3,c:Vector3,d:Vector3,out:Vector3,low:float,high:float,salt:int)->void:
	var aa:=a.lerp(b,.23)
	var bb:=a.lerp(b,.74)
	var cc:=d.lerp(c,.70)
	var dd:=d.lerp(c,.25)
	var inner:=out*-.345
	_quad("face",a,aa,dd,d,out,RIM,Vector2(.33,.31))
	_quad("face",bb,b,c,cc,out,RIM,Vector2(.33,.31))
	for i in 4:
		var rim: Array[Vector3]=[aa,bb,cc,dd]
		var x:=rim[i]
		var y:=rim[(i+1)%4]
		# The two adjacent courses form one continuous hollow without an
		# artificial horizontal border halfway up the opening.
		if (i==0 and low in [3.54,5.81]) or (i==2 and high in [3.54,5.81]):
			continue
		var side:=((x+y)*.5-(aa+bb+cc+dd)*.25)*-1.
		_quad("grain",x,y,y+inner,x+inner,side+out*.013,FRIEZE.darkened(.16),Vector2(.44,.40))
	_quad("iron",aa+inner,bb+inner,cc+inner,dd+inner,out,Color("#2b2b26"),Vector2(.48,.43))
	if salt%2==0:
		_rod("iron",aa.lerp(bb,.54)+inner*.41,dd.lerp(cc,.54)+inner*.41,.036,.035,FERRIC.darkened(.12))

func _round_shoulder_collision()->void:
	# Only the part added outside the old curtain needs a matching collision.
	# The innermost face remains well beyond the 5.34m-wide old aperture.
	var column:=StaticBody3D.new()
	column.name="GreywatchOuterTurretStone"
	add_child(column)
	var col:=CollisionShape3D.new()
	var shape:=CylinderShape3D.new()
	shape.radius=2.41
	var bottom:=_earth(TOWER)-.40
	shape.height=7.6-bottom
	col.shape=shape
	column.add_child(col)
	col.position=Vector3(TOWER.x-.022,bottom+shape.height*.5,TOWER.y+.03)

func _sunken_left_buttress()->void:
	# Instead of a second tower, a compact, battered support merges into
	# the curtain wall. Between the wide footing and slender top the same
	# courses continue along angled wings, with a handful of lost stones.
	var center:=Vector2(-6.10,-30.42)
	var low:=_earth(center)-.36
	for row in 9:
		var t:=row/9.
		var u:float=(row+1)/9.
		var y0:=lerpf(low,5.87,t)
		var y1:=lerpf(low,5.87,u)
		var a:=_buttress_edge(center,y0,t,-1.)
		var b:=_buttress_edge(center,y0,t,1.)
		var c:=_buttress_edge(center,y1,u,1.)
		var d:=_buttress_edge(center,y1,u,-1.)
		var col:=_shade(Color("#a4a092").lerp(Color("#747765"),.28*(1.-t)),.14*sin(row*2.7))
		_quad("face",a,b,c,d,Vector3.FORWARD,col,Vector2(.33,.33))
		_quad("face",a,a+Vector3.BACK*1.17,d+Vector3.BACK*1.17,d,Vector3.LEFT,col.darkened(.13),Vector2(.29,.33))
		_quad("face",b,b+Vector3.BACK*1.17,c+Vector3.BACK*1.17,c,Vector3.RIGHT,col.darkened(.06),Vector2(.31,.33))
		if row in [0,1,3,7]:
			var q:Vector3=a.lerp(b,.25+ .41*absf(sin(row*2.68))).lerp(d.lerp(c,.34),.38)
			_hewn("grain",q,Vector3(.88+.25*cos(row*2.73),.31+.075*sin(row*2.18),.21),
				Vector3(-.08+.029*cos(row*3.12),.05*cos(row*.48),.034*sin(row*2.4)),_shade(FRIEZE,.25*sin(row*3.19)),474+row)
	var edge_a:=_buttress_edge(center,5.86,1.,-1.)
	var edge_b:=_buttress_edge(center,5.86,1.,1.)
	_quad("face",edge_a,edge_b,edge_b+Vector3.BACK*1.16,edge_a+Vector3.BACK*1.16,Vector3.UP,RIM,Vector2(.32,.33))
	_hewn("grain",Vector3(center.x+.023,5.92,center.y+.57),Vector3(1.63,.29,1.03),Vector3(.04,.11,-.034),RIM,457)
	var core:=StaticBody3D.new()
	core.name="GreywatchAbuttingStone"
	add_child(core)
	var col:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(1.84,2.01,.92)
	col.shape=shape
	core.add_child(col)
	col.position=Vector3(center.x,low+shape.size.y*.5,center.y+.29)

func _buttress_edge(center:Vector2,y:float,t:float,sign_:float)->Vector3:
	var w:=lerpf(1.24,.70,t)+.025*sin(t*21.71+sign_)
	return Vector3(center.x+sign_*w+.063*sin(t*4.77),y,center.y+lerpf(-.22,.44,t)+.034*sin(t*15.8+sign_))

func _worn_forecourt()->void:
	# Terrain-following translucent dressing over the real road mesh:
	# continuous cobbles near the gate, then broken edges, dirt and snow.
	var start:=-42.12
	var last:=-24.62
	var cols:=14
	var rows:=47
	for i in rows:
		for j in cols:
			var a:=_path_point(start,last,i,j,rows,cols)
			var b:=_path_point(start,last,i,j+1,rows,cols)
			var c:=_path_point(start,last,i+1,j+1,rows,cols)
			var d:=_path_point(start,last,i+1,j,rows,cols)
			var at:=_tool("path")
			for q:Vector3 in [a,b,c,a,c,d]:
				var front:=smoothstep(start,start+6.53,q.z)*(1.-smoothstep(last-2.78,last,q.z))
				var side:=1.-smoothstep(1.15+.23*sin(q.z*.84),2.52,absf(q.x))
				at.set_uv(Vector2(q.x,q.z)*.482)
				at.set_uv2(Vector2(q.x,q.z))
				at.set_normal(Vector3.UP)
				at.set_color(Color(1.,1.,1.,front*side))
				at.add_vertex(q)
			_triangles+=2
			_ground_paths+=1
	# Only a few real ridges at the ragged outer edge of the inlay.
	for j in 35:
		var z:=rng.randf_range(-39.52,-27.88)
		var x:=rng.randf_range(1.49,2.68)*(-1. if j%2==0 else 1.)
		var p:=Vector2(x+.09*sin(z),z)
		var s:=Vector2(rng.randf_range(.08,.33),rng.randf_range(.16,.39))
		_paver(p,s,rng.randf()*TAU,_shade(Color("#9b907e"),rng.randf_range(-.32,.37)))

func _path_point(start:float,last:float,i:int,j:int,rows:int,cols:int)->Vector3:
	var z:=lerpf(start,last,i/float(rows))
	var width:=2.71+.133*sin(z*.49)+.106*cos(z*.31)
	var x:=lerpf(-width,width,j/float(cols))+.16*cos(z*.36+.3)
	var y:=_earth(Vector2(x,z))
	return Vector3(x,y+.028,z)

func _paver(p:Vector2,s:Vector2,az:float,col:Color)->void:
	var pieces:=5+int(absf(sin(p.x*7.6+p.y*6.1))>.45)
	var h:=.006+.011*absf(sin(p.x*10.4+p.y*1.66))
	var pw:=Vector3(p.x,_earth(p)+h,p.y)
	var points: Array[Vector3] = []
	for i in pieces:
		var a:=i*TAU/pieces
		var r:=.5+.09*sin(i*2.7+p.x*4.+p.y*7.1)
		var q:=p+(Vector2(cos(a),sin(a))*r*s).rotated(az)
		points.append(Vector3(q.x,_earth(q)+h*.66,q.y))
	for i in points.size():
		var a:=points[i]
		var b:=points[(i+1)%points.size()]
		_tri("grain",a,b,pw,Vector3.UP,col,Vector2(a.x,a.z)*1.9,Vector2(b.x,b.z)*1.9,p*1.9)
		var n:Vector3=(a+b)*.5-pw
		n.y=0.
		_quad("grain",a,b,b-Vector3.UP*.018,a-Vector3.UP*.018,n,col.darkened(.15),Vector2(1.1,1.2))

func _verge()->void:
	# Creeping plants huddle behind the gate's exposed stone and in its lee;
	# the snow-covered road isn't turned into a uniform green meadow.
	var beds:Array[Vector4]=[Vector4(-5.09,-32.58,.78,5),Vector4(-7.93,-32.90,.92,6),
		Vector4(-10.52,-34.54,1.02,5),Vector4(-4.37,-35.54,.79,4),Vector4(4.66,-34.62,.68,5),
		Vector4(8.16,-33.16,1.02,6),Vector4(10.47,-34.77,1.25,5),Vector4(13.13,-31.63,1.54,7)]
	var poses:Dictionary = {"fern":[],"stone":[],"branch":[]}
	var colors:Dictionary = {"fern":[],"stone":[],"branch":[]}
	var art:Dictionary = {"fern":LEAF,"stone":BOULDER_BANK.mossy_stone(2),"branch":BOULDER_BANK.dead_branch()}
	for id in beds.size():
		var bed:=beds[id]
		for i in int(bed.w):
			var a:=rng.randf()*TAU
			var radius:=rng.randf_range(.21,.98)*bed.z
			var spot:=Vector2(bed.x+cos(a)*radius,bed.y+sin(a)*radius)
			var key: String = "stone" if i==0 else ("branch" if i==2 and id in [2,6] else "fern")
			var size:=rng.randf_range(.45,.94)*(1.26 if i==0 else 1.)
			if key=="fern" and i!=1 and not (i==3 and id in [0,2,4,7]):
				continue
			var rig:=Basis(Vector3.UP,a).scaled_local(Vector3(size,size*.84,size))
			var mesh:Mesh=art[key]
			if not mesh:
				continue
			var bounds:=mesh.get_aabb()
			var spread:=maxf(bounds.size.x,bounds.size.z)*size*.56
			if absf(spot.x)<3.05+spread or spot.y>=-30.01:
				continue
			var y:=_earth(spot)+.011
			var p:=Vector3(spot.x,y,spot.y)
			var instance:=Transform3D(rig,p-rig*Vector3(bounds.get_center().x,bounds.position.y,bounds.get_center().z))
			verdict_points.append(Vector4(p.x,p.y,p.z,spread))
			poses[key].append(instance)
			colors[key].append(Color(.73+rng.randf()*.18,.77+rng.randf()*.16,.67+rng.randf()*.25) if key=="fern" else Color.WHITE)
	for key: String in poses:
		if poses[key].is_empty():
			continue
		var display:=MultiMeshInstance3D.new()
		display.name="NorthVerge"+key.capitalize()
		var batch:=MultiMesh.new()
		batch.transform_format=MultiMesh.TRANSFORM_3D
		batch.use_colors=true
		batch.mesh=art[key]
		batch.instance_count=poses[key].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i,poses[key][i])
			batch.set_instance_color(i,colors[key][i])
		display.multimesh=batch
		display.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		display.visibility_range_end=34. if key=="fern" else 62.
		add_child(display)
		_skin_count+=1

func _standard()->void:
	var banner:=ArrayMesh.new()
	var course:=SurfaceTool.new()
	course.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in CLOTH_ROOTS.size():
		var p:=CLOTH_ROOTS[n]
		var w:float=[1.43,.88][n]
		var h:float=[2.92,1.97][n]
		for j in 13:
			for i in 9:
				for q:Vector2i in [Vector2i(i,j),Vector2i(i+1,j+1),Vector2i(i+1,j),Vector2i(i,j),Vector2i(i,j+1),Vector2i(i+1,j+1)]:
					var u:=q.x/9.
					var v:=q.y/13.
					var tears:float=(.12+(1.-absf(u-.52)*2.)*.18+.09*sin(u*24.1+n*2.7))*pow(v,5.)
					var crease:=.068*cos(u*21.2+.49*n)*pow(v+.07,.75)
					course.set_color(Color(1.,.91,.73,1.) if n==0 else Color(.72,.80,.71,1.))
					course.set_uv(Vector2(u,v))
					course.set_normal(Vector3.FORWARD)
					course.add_vertex(p+Vector3((u-.5)*w+.078*v*v*sin(n*3.+1.2),-h*(v-tears),crease-.12*v))
	var cloth:=ShaderMaterial.new()
	cloth.shader=CREST
	cloth.set_shader_parameter("weave",preload("res://art/pass/bark_rough.jpg"))
	course.set_material(cloth)
	course.index()
	course.commit(banner)
	var node:=MeshInstance3D.new()
	node.name="RaggedGreywatchStandards"
	node.mesh=banner
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end=90.
	add_child(node)
	_skin_count+=1

func _brackets()->void:
	for n in CLOTH_ROOTS.size():
		var p:=CLOTH_ROOTS[n]
		var w:float=[1.43,.88][n]
		for i: float in [-1.,1.]:
			var q:=p+Vector3(i*w*.39,.052,.054)
			_rod("iron",q,q+Vector3(0.,-.23,.88),.083,.076,FERRIC)
			_rod("iron",q+Vector3(0.,-.20,.03),q+Vector3(0.,-.01,.79),.058,.064,FERRIC.darkened(.16))
		_rod("wood",p-Vector3(w*.62,-.016,-.025),p+Vector3(w*.61,.018,.025),.079,.089,Color("#6f5f4c"))

func _gate_shadows()->void:
	# Keep caster triangle count independent of the close-up masonry:
	# original curtain collisions already supplied coarse legacy shadows.
	# One small additional silhouette is enough for the tower/roof/arch.
	var cutter:=SurfaceTool.new()
	cutter.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box:=BoxMesh.new()
	box.size=Vector3.ONE
	for side: int in [-1,1]:
		var tilt:=atan2((7.18-8.95)*side,3.98)
		var xf:=Transform3D(Basis(Vector3(0.,0.,1.),tilt).scaled_local(Vector3(4.44,.22,4.92)),
			Vector3(1.71*side-.44,8.06,-28.06))
		cutter.append_from(box,0,xf)
		var jamb:=Transform3D(Basis.from_scale(Vector3(.58,2.01,2.21)),Vector3(3.14*side,1.0,-29.46))
		cutter.append_from(box,0,jamb)
	for i in 7:
		var t:float=((float(i)+.5)/7.)*PI
		var p:=Vector3(3.12*cos(t),2.02+2.52*sin(t),-28.78)
		var scale_t:=Vector3(.66,.65,2.17)
		var xform:=Transform3D(Basis(Vector3.BACK,t).scaled_local(scale_t),p)
		cutter.append_from(box,0,xform)
	var drum:=CylinderMesh.new()
	drum.radial_segments=12
	drum.rings=0
	drum.bottom_radius=2.44
	drum.top_radius=2.14
	var foot:=_earth(TOWER)-.42
	drum.height=8.48-foot
	cutter.append_from(drum,0,Transform3D(Basis.IDENTITY,Vector3(TOWER.x-.066,foot+drum.height*.5,TOWER.y+.10)))
	var model:=MeshInstance3D.new()
	model.name="GreywatchCoarseShadowSilhouette"
	model.mesh=cutter.commit()
	model.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	model.visibility_range_end=120.
	add_child(model)
	_skin_count+=1

func _hewn(id:String,center:Vector3,s:Vector3,rotation:Vector3,tint:Color,seed:int)->void:
	# Cross-section with individually chipped corners and a broken outline;
	# there is no square co-planar box face or one-size-fits-all joint.
	var rot:=Basis.from_euler(rotation)
	var rim: Array[Vector2] = [Vector2(-.49,-.29),Vector2(-.32,-.49),Vector2(.29,-.48),Vector2(.47,-.28),
		Vector2(.49,.29),Vector2(.31,.47),Vector2(-.32,.48),Vector2(-.49,.27)]
	var outline:Array[Vector3]=[]
	var face:Array[Vector3]=[]
	var back:Array[Vector3]=[]
	for i in rim.size():
		var a:=rim[i]
		var dx:=.039*sin(seed*2.61+i*7.7)
		var dy:=.054*cos(seed*1.41+i*3.1)
		var d:=.033*sin(seed*2.3+i*2.19)
		var b:=Vector3((a.x+dx)*s.x,(a.y+dy)*s.y,(-.27+d)*s.z)
		outline.append(center+rot*b)
		var q:=Vector3((a.x*.873+dx)*s.x,(a.y*.867+dy)*s.y,(-.50+d)*s.z)
		face.append(center+rot*q)
		back.append(center+rot*Vector3(b.x,b.y,.51*s.z))
	var view:=rot*Vector3.FORWARD
	var front:=center+rot*Vector3(.013*s.x,-.012*s.y,-.517*s.z)
	var far:=center+rot*Vector3(0.,0.,.51*s.z)
	for i in rim.size():
		var j:=(i+1)%rim.size()
		var outward:Vector3=(outline[i]+outline[j])*.5-center
		outward=outward-view*outward.dot(view)
		var col:=_shade(tint,.16*sin(i*1.77+seed))
		var scale:=Vector2(.90,.91) if id=="grain" else Vector2(.51,.56)
		_quad(id,outline[i],outline[j],face[j],face[i],outward+view*.38,col.darkened(.08),scale)
		_quad(id,back[i],back[j],outline[j],outline[i],outward,col.darkened(.12),scale)
		var u:=_uv(face[i],view)*scale
		var v:=_uv(face[j],view)*scale
		var r:=_uv(front,view)*scale
		_tri(id,front,face[i],face[j],view,col,r,u,v)
		_tri(id,far,back[i],back[j],-view,col.darkened(.12),_uv(far,-view),_uv(back[i],-view),_uv(back[j],-view))

func _rod(id:String,a:Vector3,b:Vector3,wide:float,deep:float,tone:Color)->void:
	var axis:=b-a
	if axis.length_squared()<.000017:
		return
	var rig:=Basis(Quaternion(Vector3.UP,axis.normalized()))
	var center:Vector3=(a+b)*.5
	var h:Vector3=Vector3(wide,axis.length()+.018,deep)*.5
	var points:Array[Vector3]=[
		center+rig*Vector3(-h.x,-h.y,-h.z),center+rig*Vector3(h.x,-h.y,-h.z),center+rig*Vector3(h.x,h.y,-h.z),center+rig*Vector3(-h.x,h.y,-h.z),
		center+rig*Vector3(-h.x,-h.y,h.z),center+rig*Vector3(h.x,-h.y,h.z),center+rig*Vector3(h.x,h.y,h.z),center+rig*Vector3(-h.x,h.y,h.z)]
	var faces:Array[Vector4i]=[Vector4i(0,1,2,3),Vector4i(4,5,6,7),Vector4i(0,4,7,3),Vector4i(1,5,6,2),Vector4i(3,2,6,7),Vector4i(0,1,5,4)]
	var dirs:Array[Vector3]=[Vector3.FORWARD,Vector3.BACK,Vector3.LEFT,Vector3.RIGHT,Vector3.UP,Vector3.DOWN]
	for i in faces.size():
		var q:=faces[i]
		_quad(id,points[q.x],points[q.y],points[q.z],points[q.w],rig*dirs[i],tone,Vector2(.58,.65))

func _material(id:String)->Material:
	if palette.has(id):return palette[id]
	if id=="face":return MASON
	if id=="wood":return PLANK
	if id=="path":
		var floor:=ShaderMaterial.new()
		floor.shader=ROAD
		floor.set_shader_parameter("worn_stone",PAVING.albedo_texture)
		floor.set_shader_parameter("worn_normal",PAVING.normal_texture)
		floor.set_shader_parameter("wear",PAVING.ao_texture)
		palette[id]=floor
		return floor
	var m:=StandardMaterial3D.new()
	m.vertex_color_use_as_albedo=true
	m.roughness=1.
	m.metallic_specular=.19
	if id=="grain":
		m.albedo_texture=ROCK_COLOR
		m.normal_enabled=true
		m.normal_texture=ROCK_NORMAL
		m.normal_scale=.59
		m.roughness_texture=ROCK_ROUGH
		m.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED
	elif id=="iron":
		m.metallic=.55
		m.roughness=.76
		m.metallic_specular=.23
	else:
		m.albedo_color=Color("#a6a4a0")
	palette[id]=m
	return m

func _tool(mat:String)->SurfaceTool:
	if not surf.has(mat):
		var tool:=SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(_material(mat))
		surf[mat]=tool
	return surf[mat]

func _uv(p:Vector3,n:Vector3)->Vector2:
	if absf(n.y)>.68:
		return Vector2(p.x,p.z)
	return Vector2(p.z,p.y) if absf(n.x)>.53 else Vector2(p.x,p.y)

func _quad(mat:String,a:Vector3,b:Vector3,c:Vector3,d:Vector3,out:Vector3,col:Color,scale:Vector2)->void:
	var u:=_uv(a,out)*scale
	var w:=_uv(c,out)*scale
	_tri(mat,a,b,c,out,col,u,_uv(b,out)*scale,w)
	_tri(mat,a,c,d,out,col,u,w,_uv(d,out)*scale)

func _tri(mat:String,a:Vector3,b:Vector3,c:Vector3,out:Vector3,col:Color,ua:Vector2,ub:Vector2,uc:Vector2)->void:
	var raw:=(b-a).cross(c-a)
	if raw.length_squared()<.00000000001:
		return
	var n:=raw.normalized()
	var points:=[a,c,b]
	var uv:=[ua,uc,ub]
	if n.dot(out)<0.:
		n=-n
		points=[a,b,c]
		uv=[ua,ub,uc]
	var section:=_tool(mat)
	for i in 3:
		section.set_normal(n)
		section.set_uv(uv[i])
		section.set_color(col)
		section.add_vertex(points[i])
	_triangles+=1

func _commit_world()->void:
	var merged:=ArrayMesh.new()
	for key: String in surf:
		var section:SurfaceTool=surf[key]
		section.index()
		if key in ["face","wood","grain","path"]:
			section.generate_tangents()
		if key=="path":
			var stones:=MeshInstance3D.new()
			stones.name="GreywatchCobbledApron"
			stones.mesh=section.commit()
			stones.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			stones.visibility_range_end=56.
			add_child(stones)
			_skin_count+=1
		else:
			section.commit(merged)
	var shell:=MeshInstance3D.new()
	shell.name="NorthCurtainWallAndGate"
	shell.mesh=merged
	shell.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.visibility_range_end=143.
	add_child(shell)
	_skin_count+=1
	surf.clear()
