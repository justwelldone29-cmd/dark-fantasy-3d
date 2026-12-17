extends RefCounted
## Willow Ford: an authored timber saw shed. This is purely rendered geometry.
## The existing hamlet owns all colliders, water channels, lamps and game state.

const STONE := 0
const OAK := 1
const BOARD := 2
const THATCH := 3
const IRON := 4
const CUT := 5
const ROPE := 6
const BARK := 7
const RES := "res://art/willow_mill/"
const WARM := Color("#d2b998")
const GRAY := Color("#b5aa98")
const DARK := Color("#91836c")
const FLOOR := Color("#e8ccb0")
const Z0 := -3.30
const Z1 := 3.32
const RIDGE := .22
const M_END := 54.0

var batches: Dictionary = {}
var mats: Dictionary = {}
var root: Node3D
var carriage: Node3D
var drive: Node3D
var rotor: Node3D
var shaft_link: Node3D
var wheel_rest_basis := Basis.IDENTITY

func make_shed(host: Node3D, at: Transform3D) -> Node3D:
	root = Node3D.new()
	root.name = "WillowHewnSawmill"
	root.transform = at
	host.add_child(root)
	_foundation()
	_deck()
	_frame()
	_roof()
	_walls()
	_workshop()
	_flush(root, "Architecture", M_END)
	_shed_proxy()
	_moving_joinery()
	var bucket := load(RES + "wooden_bucket.res") as PackedScene
	if bucket != null:
		var dropped := bucket.instantiate() as Node3D
		dropped.name = "CooperedWaterPail"
		dropped.position = Vector3(1.59, .259, 1.57)
		dropped.rotation_degrees.y = 31.0
		dropped.scale = Vector3.ONE * .83
		root.add_child(dropped)
		for pail_mesh: Node in dropped.find_children("*", "MeshInstance3D", true, false):
			(pail_mesh as MeshInstance3D).visibility_range_end = 24.0
			(pail_mesh as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

func _material(kind: int) -> Material:
	if mats.has(kind):
		return mats[kind]
	var tex_name := {STONE:"fieldstone",OAK:"hewn_oak",BOARD:"sawn_wood",THATCH:"thatch",BARK:"log_bark"} as Dictionary
	var mat: StandardMaterial3D
	if kind == CUT:
		mat = load(RES + "endgrain.res") as StandardMaterial3D
	elif tex_name.has(kind):
		mat = load(RES + String(tex_name[kind]) + ".res") as StandardMaterial3D
	else:
		mat = StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.metallic = .48 if kind == IRON else .0
		mat.roughness = .72 if kind == IRON else .91
		mat.metallic_specular = .32
	mats[kind] = mat
	return mat

func _tool(kind: int) -> SurfaceTool:
	if not batches.has(kind):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		batches[kind] = s
	return batches[kind]

func _flush(target: Node3D, prefix: String, end: float, shadow: bool = false, begin: float = 0.0) -> void:
	for kind: int in batches:
		var s: SurfaceTool = batches[kind]
		s.generate_tangents()
		s.index()
		var mesh := s.commit()
		var node := MeshInstance3D.new()
		node.name = "%s_%d" % [prefix, kind]
		node.mesh = mesh
		node.material_override = _material(kind)
		node.visibility_range_end = end
		node.visibility_range_begin = begin
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		target.add_child(node)
	batches.clear()

static func _j(a: float) -> float:
	return .6 * sin(a * 2.71 + .42) + .4 * cos(a * 5.43 - .68)

func _tri(kind: int, a: Vector3,b: Vector3,c: Vector3,n: Vector3, color: Color, u: Vector2,v: Vector2,w: Vector2) -> void:
	var cross := (b-a).cross(c-a)
	if cross.length_squared() < .00000000001:
		return
	var normal := cross.normalized()
	var s := _tool(kind)
	var pts: Array[Vector3] = [a,b,c]
	var coords: Array[Vector2] = [u,v,w]
	if normal.dot(n)>0.0:
		normal = -normal
		pts = [a,c,b]
		coords = [u,w,v]
	normal = -normal # Godot front faces use clockwise winding.
	for i in 3:
		s.set_normal(normal)
		s.set_color(color)
		s.set_uv(Vector2(coords[i].y,coords[i].x) if kind==BOARD else coords[i])
		s.add_vertex(pts[i])

func _quad(kind: int, a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3, color: Color, uv0: Vector2, uv1: Vector2) -> void:
	_tri(kind,a,b,c,n,color,uv0,Vector2(uv1.x,uv0.y),uv1)
	_tri(kind,a,c,d,n,color,uv0,uv1,Vector2(uv0.x,uv1.y))

func _bar(a: Vector3,b: Vector3,wide: float,deep: float, kind: int,color: Color,seed: float, reference: Vector3 = Vector3.FORWARD) -> void:
	# Two relieved arrises, a changing section, and end grain distinct from the sides.
	var dir := (b-a).normalized()
	var ortho := reference
	if absf(dir.dot(ortho))>.96: ortho=Vector3.RIGHT
	var u := dir.cross(ortho).normalized()
	var v := dir.cross(u).normalized()
	var rings: Array[PackedVector3Array] = []
	var ts: Array[float] = [0.0,1.0]
	if a.distance_to(b)>1.35: ts.insert(1,.42)
	var oct: Array[Vector2] = [Vector2(-.39,-.5),Vector2(.38,-.5),Vector2(.5,-.35),Vector2(.5,.36),Vector2(.4,.5),Vector2(-.36,.5),Vector2(-.5,.4),Vector2(-.5,-.38)]
	for k in ts.size():
		var t: float = ts[k]
		var row := PackedVector3Array()
		for q in 8:
			var p := oct[q] * (1.0 + .075*_j(seed+q*1.12+k*2.7))
			var sway := .08*_j(seed+k*3.47) if k==1 else 0.0
			row.append(a.lerp(b,t)+u*(p.x+sway)*wide+v*p.y*deep+dir*(.035*minf(wide,deep)*_j(q*2.67+seed+k)))
		rings.append(row)
	var start_uv := Vector2(fposmod(seed*.173,.89),fposmod(seed*.193,.99))
	for k in ts.size()-1:
		for q in 8:
			var next := (q+1)%8
			var aa:=rings[k][q]; var bb:=rings[k][next]
			var cc:=rings[k+1][next]; var dd:=rings[k+1][q]
			var out := ((aa+bb)*.5-a.lerp(b,ts[k]))
			var coord := start_uv+Vector2(float(q)*.23,ts[k]*a.distance_to(b)*.74)
			var ext := Vector2(maxf(.031,aa.distance_to(bb)*.73), (ts[k+1]-ts[k])*a.distance_to(b)*.74)
			_quad(kind,aa,bb,cc,dd,out,color.lightened(.041*_j(seed+q)),coord,coord+ext)
	for k in [0,ts.size()-1]:
		var cap_n := -dir if k==0 else dir
		var ck := CUT if kind in [OAK,BOARD,BARK] else kind
		var cap_base := color.lerp(Color("#ddbc82"),.20) if ck==CUT else color
		var ctr := a if k==0 else b
		for i in 8:
			var q: int = (i+1)%8
			var uvi := oct[i]+Vector2(.5,.5)
			var uvq := oct[q]+Vector2(.5,.5)
			_tri(ck,ctr,rings[k][i],rings[k][q],cap_n,cap_base,Vector2(.5,.5),uvi,uvq)

func _round(a: Vector3,b: Vector3,r: float, end: float, kind: int, color: Color, seed: float, sides: int = 12, cap: bool = true) -> void:
	var dir := (b-a).normalized()
	var u := dir.cross(Vector3.UP).normalized() if absf(dir.y)<.9 else dir.cross(Vector3.FORWARD).normalized()
	var v := dir.cross(u).normalized()
	var thick := 1. + .139 * _j(seed)
	var grain := fposmod(seed*.43,1.0)
	for i in sides:
		var t0 := float(i)/sides
		var t1 := float(i+1)/sides
		var a0 := t0*TAU
		var a1 := t1*TAU
		var d0 := u*cos(a0)+v*sin(a0)
		var d1 := u*cos(a1)+v*sin(a1)
		var p := d0*(1.+.087*_j(seed+i*1.42))
		var q := d1*(1.+.087*_j(seed+((i+1)%sides)*1.42))
		var shade := color.lightened(.049*_j(seed+i))
		_quad(kind,a+p*r,a+q*r,b+q*end*thick,b+p*end*thick,d0+d1,shade,Vector2(grain+t0,0.),Vector2(grain+t1,a.distance_to(b)))
		if cap:
			var edge := CUT if kind in [OAK,BOARD,BARK] else kind
			_tri(edge,a,a+p*r,a+q*r,-dir,shade,Vector2(.5,.5),Vector2(cos(a0),sin(a0))*.5+Vector2(.5,.5),Vector2(cos(a1),sin(a1))*.5+Vector2(.5,.5))
			_tri(edge,b,b+p*end*thick,b+q*end*thick,dir,shade,Vector2(.5,.5),Vector2(cos(a0),sin(a0))*.5+Vector2(.5,.5),Vector2(cos(a1),sin(a1))*.5+Vector2(.5,.5))

func _rubble(p: Vector3,sizes: Vector3, index: float, color: Color) -> void:
	var rot := Basis.from_euler(Vector3(_j(index)*.12,_j(index+12.)*.35,_j(index-22.)*.09))
	var layers: Array[PackedVector3Array] = []
	for row in 3:
		var r := PackedVector3Array()
		for col in 6:
			var t := TAU*float(col)/6.
			var ring := Vector3(cos(t),0.,sin(t))
			var inset: float = [.75,1.00,.77][row]
			var local := ring*inset*(.5+.13*_j(col*1.4+row*.27+index))
			local.y = [-.49,-.10,.47][row]+.11*_j(index+row*2.8+col*.57)
			r.append(p+rot*(local*sizes))
		layers.append(r)
	for row in 2:
		for col in 6:
			var n := (col+1)%6
			var a := layers[row][col]; var b := layers[row][n]
			var c := layers[row+1][n]; var d := layers[row+1][col]
			var coord := Vector2(.135*col+fposmod(index*.24,.51),.21*row+fposmod(index*.19,.61))
			_quad(STONE,a,b,c,d,((a+b)*.5-p),color.lightened(.08*_j(col+index)),coord,coord+Vector2(.19,.26))
	for row in [0,2]:
		var center := p+Vector3.UP*((-.52 if row==0 else .49)*sizes.y)
		for i in 6:
			var q := (i+1)%6
			_tri(STONE,center,layers[row][i],layers[row][q],Vector3.DOWN if row==0 else Vector3.UP,color,Vector2(.47,.52),Vector2(.48+cos(i*.9)*.3,.51+sin(i*.9)*.31),Vector2(.48+cos((i+1)*.9)*.31,.51+sin((i+1)*.9)*.31))

func _foundation() -> void:
	for z: float in [-2.64,2.64]:
		_quad(STONE,Vector3(-2.51,-.55,z),Vector3(2.51,-.55,z),Vector3(2.51,.19,z),Vector3(-2.51,.19,z),Vector3(0,0,signf(z)),Color("#766e61"),Vector2.ZERO,Vector2(2.3,.28))
	for x: float in [-2.49,2.49]:
		_quad(STONE,Vector3(x,-.55,-2.62),Vector3(x,-.55,2.62),Vector3(x,.19,2.62),Vector3(x,.19,-2.62),Vector3(signf(x),0,0),Color("#766e61"),Vector2.ZERO,Vector2(2.4,.28))
	for face in 4:
		for layer in 2:
			for i in 9:
				var seed := face*53.47+layer*11.01+i*1.47
				var a := -2.47 + (i+.24*(layer%2)+.34)*.57+.058*_j(seed)
				var high := -.305+layer*.232+.059*_j(seed+8.0)
				var width := .54+.14*_j(seed+7.13)
				var s := Vector3(width,.313+.092*_j(seed-6.),.32+.14*_j(seed+17.))
				var p := Vector3(a,high,-2.67 if face==0 else 2.67)
				if face>=2:
					p = Vector3(-2.47 if face==2 else 2.47,high,a)
					s = Vector3(s.z,s.y,s.x)
				_rubble(p,s,seed,GRAY.lerp(Color("#9a907a"),.43+.4*_j(seed)))
	# Expose the inset stone footings beneath the timber ends.
	for x: float in [-2.26,2.26]:
		for z: float in [-2.50,2.50]:
			_rubble(Vector3(x,.141,z),Vector3(.46,.20,.43),x*6.+z,GRAY)

func _deck() -> void:
	# Continuous subdeck behind individually crooked worn boards; old surface stays at .26.
	_quad(BOARD,Vector3(-2.52,.244,-2.73),Vector3(2.52,.244,-2.73),Vector3(2.52,.244,2.73),Vector3(-2.52,.244,2.73),Vector3.UP,Color("#8c7260"),Vector2.ZERO,Vector2(2.4,2.4))
	for i in 21:
		var x := -2.42+i*.241
		var d := .19*_j(i*3.67)
		var shade := FLOOR.lightened(.12*_j(i*2.61))
		_bar(Vector3(x,.185,-2.74+.044*_j(i+17.)),Vector3(x+.019*_j(i),.185,d-.008),.136,.235,BOARD,shade,i*1.83)
		_bar(Vector3(x,.185,d+.008),Vector3(x+.031*_j(i),.185,2.74+.043*_j(i+9.)),.136,.234,BOARD,shade.lightened(.035*_j(i+12.)),i*1.95+32.)
	for z: float in [-2.674,2.674]:
		_bar(Vector3(-2.57,.14,z),Vector3(2.57,.14,z),.181,.239,OAK,WARM,z+19.2)
	for x: float in [-2.54,2.54]:
		_bar(Vector3(x,.12,-2.724),Vector3(x,.12,2.724),.178,.18,OAK,WARM,27.*x)

func _roof_y(x: float,z: float) -> float:
	# Uneven hand-set ridge; coordinates are tied to the same truss beneath.
	var u := clampf(absf(x-RIDGE)/ (3.40 if x<RIDGE else 2.92),0.,1.15)
	var sway := -.115*(1.-pow(clampf(absf(z)/3.3,0.,1.),1.8)) + .019*_j(z*2.8)
	return 5.045-(2.02 if x<RIDGE else 1.92)*u+sway

func _frame() -> void:
	for z: float in [-2.5,-.22,2.50]:
		for x: float in [-2.26,2.26]:
			# Preserve the old open corner positions and tuck mid-bay uprights inside wall cladding.
			var xx := x + (.043 if z>0. else -.019)
			var base := Vector3(x,.235,z)
			var top := Vector3(xx,3.10 if x<0. else 3.21,z-.028*signf(x))
			_bar(base,top,.34,.31,OAK,WARM,15.2+x*12.7+z*2.2)
			_bar(top,Vector3(x,_roof_y(x,z)-.23,z),.23,.25,OAK,WARM.lightened(.04),22.5+x+z)
			if absf(z)>2.0:
				_bar(Vector3(x,2.21,z),Vector3(x-signf(x)*.79,3.22,z+.036),.142,.177,OAK,WARM.lightened(.07),z*1.17+x)
				_bar(Vector3(x,2.31,z),Vector3(x,3.18,z-signf(z)*.86),.128,.175,OAK,WARM,z*1.763+x)
				for k in 2:
					for side: float in [-1.,1.]:
						var yy := 2.51+k*.47
						_round(Vector3(x,yy,z+side*.142),Vector3(x,yy,z+side*.192),.028,.027,ROPE,Color("#af9776"),yy+side+x,7)
		_bar(Vector3(-2.365,3.185,z),Vector3(2.365,3.235,z),.293,.195,OAK,WARM,39.2+z)
		for x: float in [-2.93,2.885]:
			_bar(Vector3(x,_roof_y(x,z)-.115,z),Vector3(RIDGE,_roof_y(RIDGE,z)-.115,z),.177,.20,OAK,WARM.lightened(.08),x*1.7+z*2.3)
			_bar(Vector3(x*.65,3.245,z),Vector3(x*.37,_roof_y(x*.37,z)-.25,z),.141,.135,OAK,WARM,z+x)
		_bar(Vector3(RIDGE,3.26,z),Vector3(RIDGE,_roof_y(RIDGE,z)-.157,z),.202,.157,OAK,WARM,z+21.0)
	for x: float in [-2.31,-.85,RIDGE,1.31,2.29]:
		_bar(Vector3(x,_roof_y(x,Z0)-.16,Z0),Vector3(x,_roof_y(x,Z1)-.16,Z1),.177,.185,OAK,WARM.lightened(.05),x*2.42)
	# Hand-tapered verge boards follow the slightly curved roof edge.
	for z: float in [Z0,Z1]:
		for side: float in [-1.0,1.0]:
			var edge := -3.18 if side<0.0 else 3.14
			for i in 3:
				var a := lerpf(RIDGE,edge,i/3.)
				var b := lerpf(RIDGE,edge,(i+1.)/3.)
				_bar(Vector3(a,_roof_y(a,z)+.025,z),Vector3(b,_roof_y(b,z)+.025,z+.018*_j(i+z)),.217,.129,OAK,WARM.lightened(.09),side*8.2+i+z)

func _roof_v(x: float,z: float,yoff: float) -> Vector3:
	return Vector3(x,_roof_y(x,z)+yoff,z)

func _roof() -> void:
	# Closed underfelt, overlapping asymmetrical bundles + scalloped reed-like edges.
	for side: float in [-1.,1.]:
		var edge := -3.15 if side<0.0 else 3.14
		for j in 11:
			var za := lerpf(Z0,Z1,j/11.)
			var zb := lerpf(Z0,Z1,(j+1.)/11.)
			_quad(BOARD,_roof_v(RIDGE,za,-.059),_roof_v(edge,za,-.085),_roof_v(edge,zb,-.085),_roof_v(RIDGE,zb,-.059),Vector3.DOWN,DARK,Vector2(0,za*.49),Vector2(2.13,zb*.49))
			_quad(THATCH,_roof_v(RIDGE,za,-.022),_roof_v(edge,za,-.036),_roof_v(edge,zb,-.036),_roof_v(RIDGE,zb,-.022),Vector3.UP,Color("#b09e7b"),Vector2(za*.66,0),Vector2(zb*.66,2.4))
		for row in 8:
			var tf := row/8.
			var xa := lerpf(RIDGE,edge,tf-.008)
			var xb := lerpf(RIDGE,edge,(row+1.12)/8.)
			for j in 18:
				var seed := row*31.7+j*3.8+side*9.2
				var z0 := lerpf(Z0-.055,Z1+.052,j/18.)+.062*_j(seed+4.41)
				var z1 := lerpf(Z0-.055,Z1+.052,(j+1.)/18.)+.055*_j(seed+8.)
				if j==0: z0=Z0-.049+.035*_j(row+side)
				if j==17: z1=Z1+.044+.047*_j(row+side)
				var toe := xb+.043*_j(seed+14.2)*side
				var lift := .087+.026*_j(seed)
				var shade := Color("#e2cd9e").lightened(.115*_j(seed)).lerp(Color("#b2ad87"), .31 if j<3 and row>4 else .06)
				# Texture grain goes ridge -> fall, never across the fall.
				var u0 := fposmod(j*.241+row*.17,.98)
				var v0 := fposmod(row*.23+_j(j)*.08,.97)
				_quad(THATCH,_roof_v(xa,z0,lift),_roof_v(xa,z1,lift+.018),_roof_v(toe,z1,lift+.012),_roof_v(toe,z0,lift),Vector3.UP,shade,Vector2(u0,v0),Vector2(u0+.31,v0+.46))
				_quad(THATCH,_roof_v(toe,z0,lift),_roof_v(toe,z1,lift+.012),_roof_v(toe+side*.012,z1,lift-.054),_roof_v(toe+side*.012,z0,lift-.054),Vector3(signf(toe-RIDGE),-.33,0),shade.darkened(.18),Vector2(u0,v0+.37),Vector2(u0+.31,v0+.48))
				if row==7 and (j+int(side))%2==0:
					for k in 4:
						var zz:=lerpf(z0+.014,z1-.018,(k+.37)/4.)
						var x2:=toe+side*(.056+.054*_j(seed+k))
						var lft:=lift-.032+.028*_j(k+seed)
						_tri(THATCH,_roof_v(toe-.019*side,zz-.025,lft),_roof_v(toe-.020*side,zz+.027,lft+.009),_roof_v(x2,zz+.01,lft-.023),Vector3.UP,shade,Vector2(.26,.26),Vector2(.32,.23),Vector2(.29,.41))
	for k in 13:
		var za:=lerpf(Z0-.09,Z1+.08,k/13.)
		var zb:=lerpf(Z0-.09,Z1+.08,(k+1.18)/13.)
		var col:=Color("#e0c99a").lightened(.095*_j(k+9.))
		_quad(THATCH,_roof_v(RIDGE-.245,za,.13),_roof_v(RIDGE-.25,zb,.14),_roof_v(RIDGE,zb,.235),_roof_v(RIDGE,za,.229),Vector3.UP,col,Vector2(.12,k*.35),Vector2(.6,k*.35+.46))
		_quad(THATCH,_roof_v(RIDGE+.235,za,.125),_roof_v(RIDGE+.24,zb,.129),_roof_v(RIDGE,zb,.235),_roof_v(RIDGE,za,.229),Vector3.UP,col.darkened(.09),Vector2(.62,k*.31),Vector2(.19,k*.31+.49))

func _shed_proxy() -> void:
	# Mobile: one 78-ish triangle roof/wall shadow instead of redrawing the detailed
	# joints, faceted rocks and moving wheel in every cascaded shadow pass.
	for z: float in [-2.49,2.49]:
		var inward := -signf(z)*.04
		_quad(OAK,Vector3(-2.27,.20,z+inward),Vector3(-2.05,.20,z+inward),Vector3(-2.05,3.10,z+inward),Vector3(-2.27,3.10,z+inward),Vector3(0,0,signf(z)),WARM,Vector2.ZERO,Vector2.ONE)
		_quad(OAK,Vector3(2.07,.20,z+inward),Vector3(2.27,.20,z+inward),Vector3(2.27,3.10,z+inward),Vector3(2.07,3.10,z+inward),Vector3(0,0,signf(z)),WARM,Vector2.ZERO,Vector2.ONE)
	for x: float in [-3.15,3.14]:
		for j in 4:
			var za:=lerpf(Z0,Z1,j/4.)
			var zb:=lerpf(Z0,Z1,(j+1.)/4.)
			_quad(OAK,_roof_v(RIDGE,za,.049),_roof_v(x,za,.064),_roof_v(x,zb,.064),_roof_v(RIDGE,zb,.049),Vector3.UP,WARM,Vector2.ZERO,Vector2.ONE)
	var shadow_tool: SurfaceTool = batches[OAK]
	var shade := MeshInstance3D.new()
	shade.name = "MillShadowEnvelope"
	shade.mesh=shadow_tool.commit()
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	shade.visibility_range_end = 80.
	root.add_child(shade)
	batches.clear()
	# Original visibility carried at distance without running near detail or animations.
	for x: float in [-3.15,3.14]:
		for j in 8:
			var za:=lerpf(Z0,Z1,j/8.)
			var zb:=lerpf(Z0,Z1,(j+1.)/8.)
			_quad(THATCH,_roof_v(RIDGE,za,.053),_roof_v(RIDGE,zb,.053),_roof_v(x,zb,.055),_roof_v(x,za,.055),Vector3.UP,Color("#dfca9d"),Vector2(za*.62,0),Vector2(zb*.62,2.4))
			_quad(BOARD,_roof_v(RIDGE,za,-.059),_roof_v(x,za,-.085),_roof_v(x,zb,-.085),_roof_v(RIDGE,zb,-.059),Vector3.DOWN,DARK,Vector2(0,za*.49),Vector2(2.13,zb*.49))
	for x: float in [-2.26,2.26]:
		for z: float in [-2.5,2.5]:
			_bar(Vector3(x,.22,z),Vector3(x,3.13,z),.32,.30,OAK,WARM,x*1.65+z)
	_quad(BOARD,Vector3(-2.25,.25,2.47),Vector3(2.25,.25,2.47),Vector3(2.25,3.15,2.47),Vector3(-2.25,3.15,2.47),Vector3(0,0,-1),WARM,Vector2.ZERO,Vector2(2.61,1.6))
	_quad(BOARD,Vector3(-2.51,.255,-2.71),Vector3(2.51,.255,-2.71),Vector3(2.51,.255,2.71),Vector3(-2.51,.255,2.71),Vector3.UP,DARK,Vector2.ZERO,Vector2(2.4,2.4))
	_flush(root,"MillDistant",132.,false,M_END)

func _walls() -> void:
	# Rear closes the wind; front stays open and original rear blocking stays intact.
	for i in 17:
		var x := -2.18+i*.270
		var shade := FLOOR.lightened(.09*_j(i*3.85)).darkened(.14)
		var z := 2.442+.013*_j(i+3.)
		_bar(Vector3(x,.268,z),Vector3(x+.022*_j(i),3.161+.054*_j(i+14.),z+.028*_j(i)),.174,.269,BOARD,shade,16.3+i*1.66,Vector3.RIGHT)
	for s: float in [-1.,1.]:
		for i in 8:
			var z:=.239+i*.30
			var x:=s*(2.23+.01*_j(i+s))
			var bottom:=.29+.056*_j(i+s*12.)
			var top:=3.244+.057*_j(i+s*5.2)
			var shade := FLOOR.darkened(.19).lightened(.145*_j(i*1.1+s))
			_bar(Vector3(x,bottom,z),Vector3(x+.031*_j(i+s),top,z+.023*_j(i+s*4.)),.180,.296,BOARD,shade,i*1.71+s*5.,Vector3.FORWARD)
		for y: float in [.47,1.97,2.97]:
			var outx := 2.336*s
			_bar(Vector3(outx,y,.27),Vector3(outx+.030*s,y+.06*_j(y+s),2.56),.168,.15,OAK,WARM,y*15.+s)
		_bar(Vector3(s*2.353,.46,2.22),Vector3(s*2.353,2.87,.32),.157,.112,OAK,WARM,s*15.25,Vector3.RIGHT)
	# Gable remains ventilated with asymmetric slats, rather than a solid flat cap.
	for z: float in [2.59,-2.61]:
		for i in (15 if z>0. else 8):
			var x := (-2.32+i*.331) if z>0. else (-.92+i*.297)
			var y := 3.20 + .07*_j(i+z) if z>0. else 3.91+.045*_j(i+z)
			var top := _roof_y(x,z)-.125
			if top-y < .11: continue
			_bar(Vector3(x,y,z),Vector3(x+.035*_j(i),top,z+.025*_j(i+z)),.093,.272 if z>0. else .163,BOARD,FLOOR.darkened(.17).lightened(.102*_j(i+z)),z*17.+i,Vector3.RIGHT)
	# Back wall rails visibly transfer the braces into the corner joint.
	for yy: float in [.43,1.45,2.89]:
		var tint := WARM.lightened(.092*_j(yy))
		for z: float in [2.328,2.59]:
			_bar(Vector3(-2.28,yy,z),Vector3(2.265,yy+.045*_j(yy+z),z),.189,.127,OAK,tint,yy*17.+z)
	# Copied locator for the game's old physical nameplate, not the label texture.
	for n in 3:
		var y := 2.646+.133*n
		_bar(Vector3(-1.032+.046*_j(n),y,-2.644),Vector3(1.072-.051*_j(n+7.),y+.031*_j(n),-2.644),.125,.134,BOARD,Color("#c1ab84"),n+7.53,Vector3.FORWARD)
	for x: float in [-.84,.85]:
		_bar(Vector3(x,2.61,-2.731),Vector3(x+.029,2.964,-2.724),.053,.032,IRON,Color("#665342"),x+8.)
		_bar(Vector3(x,2.967,-2.634),Vector3(x,3.18,-2.551),.036,.025,IRON,Color("#756655"),x+15.)

func _workshop() -> void:
	# Existing saw bench collider is 2.94x1.16 at (0,.63,-.44).
	for x: float in [-1.17,1.17]:
		for z: float in [-.82,-.046]:
			_bar(Vector3(x,.223,z),Vector3(x+.022,.641,z+.015),.242,.234,OAK,WARM,x*1.43+z)
		_bar(Vector3(x,.422,-.836),Vector3(x,.426,-.039),.134,.136,OAK,WARM,x+11.)
	for z: float in [-.906,-.035]:
		_bar(Vector3(-1.453,.638,z),Vector3(1.453,.642,z),.188,.177,OAK,WARM,z+29.2)
	for z: float in [-.906,-.704,-.499,-.295,-.091]:
		_bar(Vector3(-1.443,.736,z),Vector3(1.432,.735,z+.011*_j(z)),.05,.188,BOARD,FLOOR,z+8.)
	# Vertical frame guide & ratchet carriage; attached moving parts below.
	for x: float in [-.62,.62]:
		_bar(Vector3(x,.734,-.07),Vector3(x,2.58,-.07),.148,.137,OAK,WARM,x*15.+7.)
		_bar(Vector3(x-.039,.771,-.144),Vector3(x-.039,2.53,-.144),.064,.053,IRON,Color("#827665"),x+8.)
		_bar(Vector3(x,.98,-.079),Vector3(x+signf(x)*.58,.746,.055),.098,.114,OAK,WARM,x+4.)
	_bar(Vector3(-.72,2.55,-.075),Vector3(.73,2.54,-.075),.14,.152,OAK,WARM,90.)
	for z: float in [-.84,-.58]:
		_bar(Vector3(-1.431,.813,z),Vector3(.91,.814,z),.082,.071,IRON,Color("#8a7c68"),13.+z)
	var y := .952
	_round(Vector3(-1.34,y,-.55),Vector3(-.045,y-.015,-.532),.201,.164,BARK,WARM,12.,11)
	# An actual lumber stack; a split board and diagonal log offcuts break the front silhouette.
	for z: float in [-2.39,-2.08,-1.80]:
		for n in (2 if z< -2.10 else 1):
			var yy:=.407+n*.264+.028*_j(z*12.+n)
			_round(Vector3(-2.05+.17*_j(n*1.7+z),yy,z),Vector3(-.58+.18*_j(z+n*4.),yy+.016,z+.051*_j(n+z)),.146,.146,BARK,WARM,z*12.3+n,10)
	_bar(Vector3(-1.82,.848,-2.34),Vector3(-.827,.771,-1.741),.073,.208,BOARD,FLOOR,27.7)
	_round(Vector3(-1.8,.257,1.13),Vector3(-1.78,.601,1.16),.243,.205,BARK,WARM,22.72,10)
	_bar(Vector3(-1.86,.601,1.12),Vector3(-1.59,.732,.841),.055,.052,OAK,WARM,10.19)
	_bar(Vector3(-1.663,.74,.853),Vector3(-1.573,.728,1.025),.092,.039,IRON,Color("#776658"),22.8)
	# Timber sorted by working stage under the back lean-to: slab table, split ends, dowels.
	for n in 4:
		var z:=1.52+n*.191
		_bar(Vector3(-1.306,.303+n*.058,z),Vector3(-.149+.11*_j(n),.307+n*.058,z+.022*_j(n+1.)),.061,.171,BOARD,FLOOR,n*4.+13.)
	for x: float in [-1.511,-.21]:
		_bar(Vector3(x,.279,1.39),Vector3(x,.303,2.22),.09,.176,OAK,WARM,x+9.)
	# Grounded chips only where the saw meets the workpiece.
	for i in 33:
		var x := .47+1.19*_j(i*1.25)
		var z := -.47+1.23*_j(i*1.95+14.)
		if z < -.95 and absf(x)<.31: continue
		var h := .267+.004*_j(i)
		var s := .035+.038*absf(_j(i+12.3))
		_tri(CUT,Vector3(x-s,h,z),Vector3(x+s,h+.009,z-s*.4),Vector3(x+.031,h+.015,z+s*.39),Vector3.UP,Color("#d0b782").lightened(.14*_j(i)),Vector2.ZERO,Vector2.RIGHT,Vector2.ONE)

func _moving_joinery() -> void:
	carriage=Node3D.new()
	carriage.name="ReciprocatingSaw"
	root.add_child(carriage)
	for x: float in [-.48,.48]:
		_bar(Vector3(x,1.04,-.231),Vector3(x,2.265,-.231),.077,.072,OAK,WARM,x+7.)
	for y: float in [1.046,2.269]:
		_bar(Vector3(-.488,y,-.232),Vector3(.489,y,-.232),.090,.078,OAK,WARM,y+13.)
	var metal := Color("#8f8b82")
	_bar(Vector3(0.,1.024,-.23),Vector3(0.,2.263,-.23),.019,.091,IRON,metal,13.2,Vector3.RIGHT)
	for i in 16:
		var y:=1.07+i*.068
		var z:=-.273
		_tri(IRON,Vector3(-.013,y,z),Vector3(-.014,y+.048,z),Vector3(.007,y+.019,z-.052),Vector3.LEFT,metal,Vector2.ZERO,Vector2.DOWN,Vector2.ONE)
		_tri(IRON,Vector3(.014,y,z),Vector3(.014,y+.048,z),Vector3(.008,y+.019,z-.052),Vector3.RIGHT,metal,Vector2.ZERO,Vector2.DOWN,Vector2.ONE)
	_flush(carriage,"Saw",31.)
	drive=Node3D.new()
	drive.name="AxleCrank"
	drive.position=Vector3(1.706,1.30,-.60)
	root.add_child(drive)
	_round(Vector3(-.09,0.,0.),Vector3(.31,0.,0.),.138,.137,IRON,Color("#746657"),12.9,11)
	_bar(Vector3(-.15,0.,0.),Vector3(-.15,.168,0.),.091,.095,IRON,Color("#997d5c"),18.)
	_round(Vector3(-.221,.16,0.),Vector3(-.064,.16,0.),.048,.051,IRON,metal,16.,8)
	_flush(drive,"Crank",34.)
	shaft_link=Node3D.new()
	shaft_link.name="SawmillPushRod"
	root.add_child(shaft_link)
	_bar(Vector3(0,0,0),Vector3(0,1,0),.056,.059,IRON,Color("#756e61"),6.08)
	_flush(shaft_link,"Pushrod",34.,false)

func link_wheel(wheel: Node3D) -> void:
	rotor=wheel
	wheel_rest_basis=wheel.basis

func sync_to_wheel() -> void:
	if not is_instance_valid(rotor) or not is_instance_valid(carriage):
		return
	var relative := rotor.basis*wheel_rest_basis.inverse()
	var spin := atan2(relative.y.z,relative.y.y)
	carriage.position.y=sin(spin)*.119
	drive.rotation.x=spin
	var start := drive.position+Vector3(-.166,cos(spin)*.162,sin(spin)*.162)
	var stop := Vector3(.479,1.123+carriage.position.y,-.224)
	var dir := stop-start
	var h := dir.normalized()
	var u := h.cross(Vector3.FORWARD).normalized()
	shaft_link.transform=Transform3D(Basis(u,dir,u.cross(h).normalized()),start)

func make_wheel(target: Node3D) -> void:
	# Fits the original outer water drop and unchanged axle/intersection footprint.
	var metal := Color("#807461")
	for side: float in [-1.,1.]:
		for i in 12:
			var start := TAU*(i+.017)/12.
			var stop := TAU*(i+1.013)/12.
			var x := side*(.328+.009*_j(i))
			var col := WARM.lightened(.11*_j(i+side*7.))
			var cross_section: Array[Vector2] = [Vector2(.936,x-.05),Vector2(1.081,x-.065),Vector2(1.11,x-.032),Vector2(1.108,x+.041),Vector2(1.081,x+.056),Vector2(.937,x+.057)]
			for sub in 2:
				var a:=lerpf(start,stop,sub/2.)
				var b:=lerpf(start,stop,(sub+1.)/2.)
				var u:=Vector3(0,cos(a),sin(a))
				var v:=Vector3(0,cos(b),sin(b))
				for k in cross_section.size():
					var lo := cross_section[k]
					var hi := cross_section[(k+1)%cross_section.size()]
					var out := Vector3((lo.y+hi.y-2*x)*5,0,0)+(u+v)*(lo.x+hi.x-2.041)*2
					var p:=u*lo.x+Vector3.RIGHT*lo.y
					var q:=v*lo.x+Vector3.RIGHT*lo.y
					var r:=v*hi.x+Vector3.RIGHT*hi.y
					var s:=u*hi.x+Vector3.RIGHT*hi.y
					_quad(OAK,p,s,r,q,out,col,Vector2(.23+k*.11,i*.22+sub*.13),Vector2(.38+k*.11,i*.22+(sub+1)*.13))
			var dr := Vector3(0,cos(start+.06),sin(start+.06))
			for rad: float in [.984,1.055]:
				var end := dr*rad+Vector3(x+side*.071,0,0)
				_round(end,end+Vector3.RIGHT*(.034*side),.024,.022,IRON,metal,i*1.67+side,7)
		# Offset spokes read as separate let-in wood members rather than a single disk.
		for i in 8:
			var t:=TAU*(i+.17)/8.
			var axis:=Vector3(0,cos(t),sin(t))
			var edge:=axis*.98+Vector3.RIGHT*(side*.315)
			var inner:=axis*.116+Vector3.RIGHT*(side*.191)
			_bar(inner,edge,.127,.148,OAK,WARM.lightened(.09*_j(i)),i*1.71+side)
			_round(axis*.84+Vector3.RIGHT*(side*.375),axis*.84+Vector3.RIGHT*(side*.411),.027,.023,IRON,metal,i+side,8)
		_round(Vector3(side*.164,0,0),Vector3(side*.239,0,0),.267,.26,OAK,WARM,27.*side,14)
		_round(Vector3(side*.203,0,0),Vector3(side*.247,0,0),.263,.262,IRON,metal,11.*side,14,false)
		_round(Vector3(side*.244,0,0),Vector3(side*.449,0,0),.145,.125,OAK,WARM,9.*side,12)
		_round(Vector3(side*.402,0,0),Vector3(side*.446,0,0),.152,.152,IRON,metal,44.*side,12,false)
	for i in 20:
		var t:=TAU*i/20.
		var dir:=Vector3(0,cos(t),sin(t))
		var chord:=Vector3(0,-sin(t),cos(t))
		var mid:=dir*(1.042+.011*_j(i))
		var left := Vector3(-.368,0,0)
		var right := Vector3(.368,0,0)
		var shade:=WARM.lerp(Color("#bbad93"),.39+.31*_j(i*3.47))
		for k in 2:
			var start: float = [-.142,.022][k]
			var stop: float = [-.025,.146][k]
			var a := mid+chord*start-dir*.061
			var b := mid+chord*stop+dir*.025
			_quad(BOARD,a+left,a+right,b+right,b+left,dir+chord*.4,shade,Vector2(i*.271,.0),Vector2(i*.271+.54,.23))
			_quad(BOARD,a+left-dir*.039,a+right-dir*.039,b+right-dir*.039,b+left-dir*.039,-dir,shade.darkened(.10),Vector2(i*.271,.0),Vector2(i*.271+.54,.23))
			_quad(BOARD,b+left,b+right,b+right-dir*.039,b+left-dir*.039,chord,shade.darkened(.08),Vector2(i*.271,.13),Vector2(i*.271+.54,.21))
			_quad(BOARD,a+left,a+right,a+right-dir*.039,a+left-dir*.039,-chord,shade.darkened(.11),Vector2(i*.271,.13),Vector2(i*.271+.54,.21))
		for side: float in [-1.,1.]:
			var p:=mid+Vector3.RIGHT*(.372*side)-chord*.085
			var q:=mid+Vector3.RIGHT*(.372*side)+chord*.117
			_bar(p,q,.055,.063,OAK,shade,i*1.55)
	_flush(target,"MortisedWaterwheel",61.)
