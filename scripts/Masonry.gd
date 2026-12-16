extends Node3D
# Static architecture is batched per material within each building or street.
var frame := Transform3D.IDENTITY
var batches := {}
var body := StaticBody3D.new()
var lamps: Array[OmniLight3D] = []
const STONE := 0
const WOOD := 1
const BEAM := 2
const ROOF := 3
const IRON := 4
const LIGHT := 5
const ROCK := 6
const LINEN := 7
const SNOW := 8
static var library := {}
static var materials := []

func _ready() -> void:
	add_child(body)
	if materials.is_empty():
		for i in 9:
			var mat := StandardMaterial3D.new()
			var tex: String = ["pass/modular_fort_01_wall_diff_1k.jpg","watch/bridge_wood_01.png","pass/bark_diffuse.jpg","watch/bridge_wood_01.png","Rock058_1K-JPG_Color.jpg","pass/bark_diffuse.jpg","Rock058_1K-JPG_Color.jpg","pass/snow_02_diff_1k.jpg","pass/snow_02_diff_1k.jpg"][i]
			mat.albedo_texture = load("res://art/"+tex)
			mat.uv1_triplanar = true
			mat.uv1_world_triplanar = true
			mat.uv1_scale = Vector3.ONE*[.19,.33,.63,.54,1.,1.,.28,1.,.32][i]
			mat.albedo_color = Color(["96999a","b59777","917859","544846","534c46","ffb758","888785","96624a","dddfe4"][i])
			if i in [STONE,WOOD,BEAM,ROCK,ROOF]:
				mat.normal_enabled = true
				mat.normal_texture = load("res://art/"+{STONE:"pass/modular_fort_01_wall_nor_gl_1k.jpg",BEAM:"pass/bark_nor_gl.jpg",ROCK:"Rock058_1K-JPG_NormalGL.jpg"}.get(i,"watch/bridge_wood_01_norm.png"))
			if i==LIGHT:
				mat.emission_enabled = true
				mat.emission = Color(1,.38,.07)
				mat.emission_energy_multiplier = 2.8
			if i==IRON:
				mat.metallic = .72
				mat.roughness = .49
			materials.append(mat)

func piece(p: Vector3,s: Vector3,m: int,solid := false,r := Vector3.ZERO,form := 0) -> void:
	var xf := frame*Transform3D(Basis.from_euler(r),p)
	var key := m+form*10
	if not batches.has(key): batches[key] = []
	batches[key].append(Transform3D(xf.basis.scaled_local(s),xf.origin))
	if solid:
		var col := CollisionShape3D.new()
		col.transform = xf
		var shape := BoxShape3D.new()
		shape.size = s
		col.shape = shape
		body.add_child(col)

func bake() -> void:
	for key in batches:
		if not library.has(key):
			var mesh: Mesh
			var form := int(key/10)
			if form==0: mesh = BoxMesh.new()
			elif form==3:
				var src := preload("res://art/pass/ridge.glb").instantiate()
				mesh = src.find_children("*","MeshInstance3D",true,false)[0].mesh
				src.free()
			else:
				var drum := CylinderMesh.new()
				drum.radial_segments = 16
				drum.rings = 1
				drum.height = 1.
				drum.top_radius = .02 if form==2 else .5
				mesh = drum
			library[key] = mesh
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = library[key]
		multi.instance_count = batches[key].size()
		for i in multi.instance_count: multi.set_instance_transform(i,batches[key][i])
		var display := MultiMeshInstance3D.new()
		display.multimesh = multi
		display.material_override = materials[key%10]
		if key==LIGHT+20:
			var flame := ShaderMaterial.new()
			flame.shader = preload("res://shaders/torch.gdshader")
			display.material_override = flame
			display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		display.visibility_range_end = 63 if key%10 in [LIGHT,IRON,LINEN] else 152
		add_child(display)
	batches.clear()

func occlude(p: Vector3,s: Vector3) -> void:
	var panel := OccluderInstance3D.new()
	var box := BoxOccluder3D.new()
	box.size = s
	panel.occluder = box
	panel.transform = frame*Transform3D(Basis.IDENTITY,p)
	add_child(panel)

func torch(p: Vector3,range_m := 6.) -> void:
	piece(p-Vector3.UP*.43,Vector3(.1,.82,.1),BEAM,false,Vector3.ZERO,1)
	piece(p-Vector3.UP*.12,Vector3(.24,.24,.24),IRON,false,Vector3.ZERO,1)
	piece(p+Vector3.UP*.13,Vector3(.2,.48,.2),LIGHT,false,Vector3.ZERO,2)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("ff9b50")
	lamp.position = frame*(p+Vector3.UP*.22)
	lamp.omni_range = range_m
	lamp.light_energy = 2.5
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 13
	lamp.distance_fade_length = 4
	add_child(lamp)
	lamps.append(lamp)

func barrel(p: Vector3) -> void:
	piece(p+Vector3.UP*.52,Vector3(.82,1.04,.82),WOOD,true,Vector3.ZERO,1)
	for y in [.12,.82,.99]: piece(p+Vector3.UP*y,Vector3(.86,.06,.86),IRON,false,Vector3.ZERO,1)

func bed(p: Vector3) -> void:
	piece(p+Vector3.UP*.26,Vector3(1.17,.52,2.1),WOOD,true)
	piece(p+Vector3.UP*.57,Vector3(1.08,.14,1.56),LINEN)
	piece(p+Vector3(0,.61,-.77),Vector3(.85,.21,.45),SNOW)

func table(p: Vector3) -> void:
	piece(p+Vector3.UP*.85,Vector3(2.46,.14,1.08),WOOD,true)
	for x in [-1,1]:
		for z in [-.4,.4]: piece(p+Vector3(x,.41,z),Vector3(.14,.83,.14),BEAM)
	for z in [-1.,1.]:
		piece(p+Vector3(0,.39,z),Vector3(2.2,.15,.39),WOOD)
		for x in [-.82,.82]: piece(p+Vector3(x,.17,z),Vector3(.22,.34,.28),BEAM)
	for x in [-.76,.04,.62]: piece(p+Vector3(x,1.04,.22),Vector3(.16,.23,.16),IRON,false,Vector3.ZERO,1)

func stairs(start: Vector3,width: float,length: float,rise: float) -> void:
	var angle := -atan2(rise,length)
	var center := start+Vector3(0,rise*.5,length*.5)
	piece(center-Vector3.UP*.09,Vector3(width,.19,Vector2(length,rise).length()),BEAM,true,Vector3(angle,0,0))
	var count := ceili(absf(rise)/.19)
	for i in count:
		piece(start+Vector3(0,rise,length)*(i+.5)/count,Vector3(width,.12,length/count+.03),WOOD)
	for side: int in [-1,1]:
		var edge := Vector3.RIGHT*side*(width*.5-.07)
		piece(center+edge+Vector3.UP*.86,Vector3(.11,.12,Vector2(length,rise).length()),BEAM,false,Vector3(angle,0,0))
		for i in 7: piece(start+edge+Vector3(0,rise,length)*i/6.+Vector3.UP*.39,Vector3(.12,1.,.12),BEAM)

func house(use: String) -> void:
	var wreck := use=="Развалины"
	piece(Vector3(0,-.24,0),Vector3(8.6,.58,9.),STONE,true)
	piece(Vector3(0,.06,0),Vector3(8.2,.07,8.52),WOOD)
	for side: int in [-1,1]:
		piece(Vector3(side*4,1.81,0),Vector3(.34,3.54,8.6),STONE if side<0 else WOOD,true)
		piece(Vector3(side*2.52,1.8,4.2),Vector3(3.12,3.54,.34),WOOD,true)
		piece(Vector3(side*1.04,1.5,4.45),Vector3(.22,3.,.24),BEAM)
		for z in [-4.25,0.,4.25]:
			piece(Vector3(side*4.07,1.95,z),Vector3(.4,4.,.42),BEAM)
		for y in [.38,3.47]:
			piece(Vector3(side*4.11,y,0),Vector3(.36,.34,9.3),BEAM)
		piece(Vector3(side*2.48,1.84,4.4),Vector3(1.07,1.12,.08),IRON)
		for ix in [-1,1]:
			for iy in [-1,1]:
				piece(Vector3(side*2.48+ix*.23,1.84+iy*.248,4.45),Vector3(.39,.42,.045),LIGHT if not wreck else WOOD)
		piece(Vector3(side*2.48,1.23,4.5),Vector3(1.4,.14,.35),BEAM)
		if not wreck or side<0:
			var r := Vector3(0,0,-side*.67)
			piece(Vector3(side*2.36,5.08,0),Vector3(6.26,.29,10.45),ROOF,true,r)
			piece(Vector3(side*2.46,5.29,0),Vector3(6.22,.14,10.28),SNOW,false,r)
			for z in [-5.17,5.17]:
				piece(Vector3(side*2.34,5.06,z),Vector3(6.93,.36,.25),BEAM,false,r)
		for z in [-4.29,4.29]:
			piece(Vector3(0,3.49,z),Vector3(9.6,.36,.47),BEAM)
			piece(Vector3(side*2,4.95,z+.14),Vector3(.22,4.46,.25),BEAM,false,Vector3(0,0,side*.95))
	piece(Vector3(0,1.8,-4.18),Vector3(8.2,3.6,.34),STONE,true)
	occlude(Vector3(0,1.8,-4.18),Vector3(7.7,3.25,.25))
	piece(Vector3(0,2.99,4.2),Vector3(2.,.84,.37),BEAM,true)
	for z in [4.23,-4.23]:
		for j in 13:
			piece(Vector3(0,3.72+j*.24,z),Vector3(8.-.61*j,.245,.21),WOOD)
		piece(Vector3(0,5.,z+.18),Vector3(.25,3.1,.22),BEAM)
	piece(Vector3(-2.39,4.98,-2.36),Vector3(.94,4.2,1.03),STONE)
	piece(Vector3(-2.39,7.13,-2.36),Vector3(1.2,.29,1.27),BEAM)
	if wreck: return
	if use in ["Казарма","Тюрьма","Трактир","Кузница"]:
		for x in [-3.61,3.61]:
			piece(Vector3(x,1.76,4.55),Vector3(.32,3.8,.33),BEAM,true)
		piece(Vector3(0,3.36,5.08),Vector3(8.7,.16,1.85),ROOF,false,Vector3(.31,0,0))
		for x in [-2.4,2.4]:
			piece(Vector3(x,2.98,5.75),Vector3(1.37,.7,.07),LINEN if use in ["Казарма","Тюрьма"] else WOOD)
		if use=="Тюрьма":
			for x in [-2.48,2.48]:
				for i in 5: piece(Vector3(x-.47+.236*i,1.85,4.54),Vector3(.04,1.2,.07),IRON)
	torch(Vector3(1.43,2.29,4.74))
	torch(Vector3(-2.32,1.82,-3.49),8.)
	barrel(Vector3(3.21,.1,3.11))
	if use=="Трактир":
		table(Vector3(1.9,.1,-1.7))
		table(Vector3(-2.1,.1,1.5))
	elif use=="Тюрьма":
		for j in 10: piece(Vector3(-3.64+j*.36,1.8,-1.),Vector3(.08,3.5,.08),IRON,false,Vector3.ZERO,1)
		barrier(Vector3(-2.,1.68,-1.),Vector3(3.4,3.4,.13))
	elif use=="Склад":
		for i in 8: barrel(Vector3(-2.85+i%4*1.34,.1,-3.1+(i/4)*1.24))
	elif use=="Кузница":
		piece(Vector3(-2,.53,-2),Vector3(2.4,.98,2.),STONE,true)
		piece(Vector3(-2,1.05,-2),Vector3(1.82,.12,1.52),LIGHT)
		table(Vector3(1.76,.1,-1.8))
	else:
		for i in (4 if use=="Казарма" else 2): bed(Vector3(-2.7+i*1.8,.1,-2.75))
		table(Vector3(-2.13,.1,1.))

func barrier(p: Vector3,s: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = s
	col.shape = shape
	col.transform = frame*Transform3D(Basis.IDENTITY,p)
	body.add_child(col)

func fort() -> void:
	for i in 4:
		frame = Transform3D(Basis(Vector3.UP,i*PI/2),Vector3.ZERO)
		var gap := 3. if i%2==0 else 0.
		for side: int in [-1,1]:
			var p := Vector3((28+gap)*side*.5,2.61,-28)
			var s := Vector3(28.-gap,6.18,2.85)
			piece(p,s,STONE,true)
			occlude(p,s-Vector3.ONE*.2)
			for k in [7,15,22]:
				piece(Vector3(k*side,2.27,-29.54),Vector3(1.06,5.74,.77),STONE,true)
				piece(Vector3(k*side,5.22,-29.55),Vector3(1.36,.27,.87),BEAM)
				piece(Vector3(k*side,5.42,-29.55),Vector3(1.41,.13,.92),SNOW)
			piece(p+Vector3(0,-1.91,-1.42),Vector3(28.-gap,1.5,.51),STONE,true)
			piece(p+Vector3(0,2.82,-.04),Vector3(28-gap,.5,3.39),STONE)
		for j in 23:
			var x := j*2.18-24.
			piece(Vector3(x,6.41,-29.22),Vector3(1.17,1.42,.45),STONE,true)
			piece(Vector3(x,7.15,-29.22),Vector3(1.33,.16,.63),SNOW)
		piece(Vector3(0,5.91,-29.23),Vector3(49,.56,.52),STONE,true)
		if gap>0:
			for post in [-1,1]:
				for z in [-29.36,-26.63]:
					piece(Vector3(post*3.48,7.36,z),Vector3(.36,3.49,.36),BEAM,true)
				piece(Vector3(0,9.21,-28+post*1.16),Vector3(8.79,.25,2.83),ROOF,false,Vector3(post*.48,0,0))
				piece(Vector3(0,9.37,-28+post*1.22),Vector3(8.72,.13,2.83),SNOW,false,Vector3(post*.48,0,0))
				piece(Vector3(0,8.52,-28+post*1.56),Vector3(8.1,.33,.32),BEAM)
			piece(Vector3(0,5.16,-28),Vector3(6.,1.08,3.),BEAM,true)
			for side: int in [-1,1]:
				for j in 7: piece(Vector3(side*2.84,2.17,-29.42+j*.42),Vector3(.32,4.35,.405),WOOD,true)
				for y in [.44,2.,3.84]: piece(Vector3(side*2.84,y,-28.14),Vector3(.4,.17,3.45),IRON)
				piece(Vector3(side*3.1,2.5,-29.55),Vector3(.45,5.3,.57),BEAM,true)
				torch(Vector3(side*3.22,3.26,-30.13),9.)
				piece(Vector3(side*4.52,4.1,-29.53),Vector3(1.48,3.65,.14),LINEN)
				piece(Vector3(side*4.52,4.47,-29.63),Vector3(.62,.62,.06),IRON,false,Vector3(0,0,.785))
			piece(Vector3(0,4.55,-29.55),Vector3(7.7,.53,.52),BEAM)
		# Each corner is a walk-through watch chamber above the curtain wall.
		var hub := Vector3(27.5,0,-27.5)
		piece(hub+Vector3.UP*2.59,Vector3(7.,6.22,7.),STONE,true)
		for side: int in [-1,1]:
			if side>0: piece(hub+Vector3(side*3.43,6.28,0),Vector3(.33,1.22,6.88),STONE,side>0)
			if side<0: piece(hub+Vector3(0,6.28,side*3.43),Vector3(6.88,1.22,.33),STONE,side<0)
			for back in [-1,1]:
				piece(hub+Vector3(side*3.25,7.49,back*3.25),Vector3(.48,3.82,.48),BEAM,true)
			piece(hub+Vector3(side*2.,10.59,0),Vector3(5.1,.35,8.35),ROOF,false,Vector3(0,0,-side*.57))
			piece(hub+Vector3(side*2.1,10.8,0),Vector3(5.1,.16,8.26),SNOW,false,Vector3(0,0,-side*.57))
		torch(hub+Vector3(1.84,7.59,-2.36))
		frame = Transform3D(Basis(Vector3.UP,PI+i*PI/2),frame*Vector3(25.12,.02,-12.1))
		stairs(Vector3.ZERO,2.32,11.86,5.70)
	frame = Transform3D.IDENTITY
	for j in 14:
		var r := TAU*j/14.
		piece(Vector3(1.34*sin(r),.49,1.34*cos(r)),Vector3(.61,1.,.38),STONE,true,Vector3(0,r,0))
	for x in [-1.52,1.52]:
		piece(Vector3(x,1.62,0),Vector3(.19,3.24,.19),BEAM,true)
		piece(Vector3(x*.55,3.31,0),Vector3(2.15,.22,3.3),ROOF,false,Vector3(0,0,-signf(x)*.47))
	piece(Vector3(0,2.25,0),Vector3(.18,3.46,.18),WOOD,false,Vector3(0,0,PI/2),1)
	piece(Vector3(0,1.52,0),Vector3(.04,1.48,.04),WOOD)
	piece(Vector3(0,.52,0),Vector3(2.47,.16,2.47),IRON,false,Vector3.ZERO,1)
	for x in [-8.,8.]:
		for z in [-6.,6.]:
			table(Vector3(x,0,z))
			barrel(Vector3(x+1.98,0,z))
			for dx in [-1.68,1.68]: piece(Vector3(x+dx,1.35,z),Vector3(.14,2.7,.14),BEAM,true)
			for i in 8: piece(Vector3(x-1.75+i*.5,2.64,z),Vector3(.5,.12,2.55),LINEN if i%2 else WOOD,false,Vector3(.17,0,0))
	bake()
