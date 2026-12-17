extends "res://scripts/Masonry.gd"
## A ruined road shrine in the green foothills.
const SHRINE_ID := "duskbeacon"
const FONT = preload("res://art/fonts/Alegreya.ttf")
const Coffer = preload("res://scripts/ExpeditionCoffer.gd")
const Debris = preload("res://scripts/ForestDebris.gd")
const BARK = preload("res://art/pass/bark_diffuse.jpg")
const TORCH_SHADER = preload("res://shaders/torch.gdshader")

var spawn_specs: Array = [] # Uses the native frontier encounter interface.
var warded := true
var rewarded := false
var moon_lit := false
var ready_site := false
var coffer: Node3D
var way: Node3D
var player: CharacterBody3D
var points: Dictionary = {}
var fires: Array[Node3D] = []
var glyphs: Array[MeshInstance3D] = []
var carved: StandardMaterial3D
var vivid: StandardMaterial3D
var bronze: StandardMaterial3D
var ash: StandardMaterial3D
var rng := RandomNumberGenerator.new()

func is_underground() -> bool:
	return false

func install(land: Node3D, hero: CharacterBody3D, spec: Dictionary, restored: bool, taken: bool) -> void:
	if ready_site:
		return
	ready_site = true
	way = land
	player = hero
	name = "DuskBeacon"
	rng.seed = 611724
	var location: Vector2 = spec.pos
	global_position = Vector3(location.x, way.altitude(location.x, location.y), location.y)
	rotation.y = float(spec.yaw)
	warded = not (restored or taken)
	rewarded = taken
	moon_lit = not warded
	_materials()
	_arch()
	_walls_and_floor()
	_breadcrumbs()
	_marker_plaque()
	_brazier(Vector2(-2.78, -0.55), 0)
	_brazier(Vector2(2.62, 0.18), 1)
	_reward()
	bake()
	_refresh()
	set_process(false)

func _materials() -> void:
	carved = StandardMaterial3D.new()
	carved.albedo_color = Color("#ad926d")
	carved.roughness = 0.81
	carved.metallic = 0.28
	vivid = carved.duplicate() as StandardMaterial3D
	vivid.albedo_color = Color("#ffe4ac")
	vivid.emission_enabled = true
	vivid.emission = Color("#d8813b")
	vivid.emission_energy_multiplier = 0.62
	bronze = StandardMaterial3D.new()
	bronze.albedo_texture = BARK
	bronze.uv1_triplanar = true
	bronze.uv1_scale = Vector3.ONE * 1.89
	bronze.albedo_color = Color("#776351")
	bronze.metallic = 0.50
	bronze.roughness = 0.66
	ash = StandardMaterial3D.new()
	ash.albedo_texture = BARK
	ash.uv1_triplanar = true
	ash.uv1_scale = Vector3.ONE * 3.4
	ash.albedo_color = Color("#332820")
	ash.roughness = 1.0

func _g(x: float, z: float) -> float:
	var p := to_global(Vector3(x, 0, z))
	return way.altitude(p.x, p.z) - global_position.y

func _mesh(form: Mesh, p: Vector3, mat: Material, scale_: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var display := MeshInstance3D.new()
	display.mesh = form
	display.material_override = mat
	display.position = p
	display.scale = scale_
	display.visibility_range_end = 72.0
	add_child(display)
	return display

func _arch() -> void:
	# Two courses of worn stone carry a ring of fitted voussoirs, with
	# widening joints and cracked shoulders instead of uniformly stacked cubes.
	for side: int in [-1, 1]:
		var x := 1.86 * side
		var z := -3.30 + float(side) * 0.05
		var foot := _g(x, z)
		piece(Vector3(x, foot + 0.10, z), Vector3(1.05, 0.24, 1.09), ROCK, true, Vector3.ZERO, 3)
		piece(Vector3(x, foot + 0.22, z), Vector3(0.94, 0.25, 0.79), STONE, true, Vector3(0, -0.07 * side, 0), 0)
		piece(Vector3(x, foot + 0.86, z), Vector3(0.63, 1.29, 0.70), STONE, true)
		piece(Vector3(x, foot + 1.49, z), Vector3(0.764, 0.20, 0.773), STONE, false, Vector3(0.04, 0.03 * side, 0.021))
		piece(Vector3(x, foot + 1.72, z), Vector3(0.78, 0.25, 0.80), STONE, true)
	var spring := 1.77 + _g(0.0, -3.3)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(materials[STONE])
	for i in 12:
		var theta := float(i) * PI / 12.0 + 0.008
		var next := float(i + 1) * PI / 12.0 - 0.007
		var inner := 1.51 + rng.randf_range(-0.027, 0.028)
		var outer := 2.18 + rng.randf_range(-0.079, 0.073)
		var face := -3.69 + rng.randf_range(-0.048, 0.048)
		var z_back := -2.95 + rng.randf_range(-0.09, 0.078)
		var a := Vector3(cos(theta) * inner, spring + sin(theta) * inner, face)
		var b := Vector3(cos(theta) * outer, spring + sin(theta) * outer, face)
		var c := Vector3(cos(next) * outer, spring + sin(next) * outer, face)
		var d := Vector3(cos(next) * inner, spring + sin(next) * inner, face)
		var dep := Vector3(0, 0, z_back - face)
		_face(st, a,b,c,d)
		_face(st,d+dep,c+dep,b+dep,a+dep)
		_face(st,b,b+dep,c+dep,c)
		_face(st,d,d+dep,a+dep,a)
		_face(st,a,a+dep,b+dep,b)
		_face(st,c,c+dep,d+dep,d)
	st.generate_normals()
	_mesh(st.commit(), Vector3.ZERO, null)

func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)

func _walls_and_floor() -> void:
	# Broken ring walls leave both a clear entrance and a lower detour outside.
	for side: int in [-1, 1]:
		for i in 5:
			var x := float(side) * (4.11 + 0.20 * sin(i * 1.19))
			var z := -2.9 + float(i) * 1.27
			var y := _g(x, z)
			var twist := Vector3(rng.randf_range(-0.08,0.07),rng.randf_range(-0.22,0.22),rng.randf_range(-0.12,0.12))
			piece(Vector3(x,y+0.32,z),Vector3(0.97,0.87,1.37),ROCK,true,twist,3)
			if i != (3 if side < 0 else 0):
				piece(Vector3(x + side * 0.09,y+0.84,z+0.08),Vector3(0.7,0.66,1.21),STONE,false,twist)
			if (side < 0 and i in [0,1]) or (side > 0 and i in [3,4]):
				piece(Vector3(x,y+1.23,z-0.09),Vector3(0.65,0.39,1.03),STONE,false,twist)
	for i in 7:
		var x := -3.74 + float(i)*1.25
		var z := 4.13 - sqrt(maxf(0.0,absf(x)-1.9)) * 0.54
		var y := _g(x, z)
		var h := 0.57 + 0.76 * absf(cos(i*1.58))
		var tilt := Vector3(0.05*cos(i), sin(i*1.1)*0.20, 0.02*sin(i*1.94))
		piece(Vector3(x,y+h*0.42,z),Vector3(1.21,h,0.82),STONE,true,tilt)
		if i in [1,2,4,5]:
			piece(Vector3(x+0.06,y+h*.89,z+0.03),Vector3(1.24,0.22,0.92),ROCK,false,tilt,3)
	for j in 8:
		for i in 3:
			var z := -5.2 + j * 1.06 + rng.randf_range(-0.21,0.2)
			var x := (i - 1) * 1.02 + rng.randf_range(-0.20,0.21)
			if rng.randf() < 0.22: continue
			piece(Vector3(x,_g(x,z)+0.01,z),Vector3(rng.randf_range(0.6,1.0),0.14,rng.randf_range(0.56,0.96)),ROCK,false,Vector3(0,rng.randf_range(-0.7,0.7),0),3)

func _set_rock(p: Vector3, variant: int, scalar: float) -> void:
	var form: Mesh = Debris.mossy_stone(variant)
	if not form: return
	var bounds := form.get_aabb()
	var factor := scalar / maxf(0.1, maxf(bounds.size.x, bounds.size.z))
	var rock := _mesh(form, p - Vector3.UP * bounds.position.y * factor, null, Vector3.ONE * factor)
	rock.rotate_y(rng.randf() * TAU)


func _breadcrumb(at: Vector2, nx: float) -> void:
	var p := Vector3(at.x, _g(at.x, at.y), at.y)
	for i in 3:
		piece(p + Vector3(0.09 * sin(i * 2.4),0.11 + i * 0.16,0),Vector3(0.74 - i * .16,0.18,0.53 - i *.095),ROCK,false,Vector3(0.04*sin(i),nx + i*0.2,0),3)

func _breadcrumbs() -> void:
	for mark: Vector2 in [Vector2(1.3,-13.6),Vector2(-1.45,-8.7),Vector2(1.45,-6.7)]:
		_breadcrumb(mark, rng.randf())
	for i in 10:
		var a := TAU * float(i) / 10.0 + rng.randf_range(-0.2,0.2)
		if i in [6,7,8]: continue
		var x := 5.2 * cos(a)
		var z := 5.3 * sin(a)
		var p := Vector3(x,_g(x,z)-0.02,z)
		_set_rock(p, i, 0.56 + rng.randf() * 0.73)
	for mark: Vector2 in [Vector2(-4.3,1.9), Vector2(4.5,-1.7), Vector2(-3.55,-4.2), Vector2(3.9,3.55)]:
		var fern := _mesh(Debris.fern(),Vector3(mark.x,_g(mark.x,mark.y),mark.y),null,Vector3.ONE*(0.78+rng.randf()*0.32))
		fern.rotate_y(rng.randf()*TAU)
		fern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _marker_plaque() -> void:
	var x := -1.32
	var z := -5.42
	var p := Vector3(x,_g(x,z),z)
	points["beacon_clue"] = p + Vector3(0.0, 0.0, -0.37)
	piece(p + Vector3.UP * 0.13, Vector3(1.24,0.27,0.81), ROCK,true, Vector3(0,-0.09,0),3)
	piece(p + Vector3.UP * 0.58, Vector3(0.98,1.09,0.52), STONE,true, Vector3(0,-0.04,0))
	piece(p + Vector3.UP * 1.12, Vector3(1.13,0.28,0.71), IRON,false, Vector3(0.15,-0.04,0))
	var inscribed := Label3D.new()
	inscribed.text = "ЛУНА · СОЛНЦЕ"
	inscribed.font = FONT
	inscribed.font_size = 34
	inscribed.pixel_size = 0.007
	inscribed.modulate = Color("#d5be9a")
	inscribed.outline_size = 1
	inscribed.position = p + Vector3(0,0.79,-0.265)
	inscribed.rotation.y = PI
	inscribed.visibility_range_end = 12.0
	add_child(inscribed)
	torch(Vector3(1.69,_g(1.69,-5.34)+0.70,-5.34), 4.9)

func _brazier(point: Vector2, index: int) -> void:
	var p := Vector3(point.x,_g(point.x,point.y),point.y)
	var id := "beacon_moon" if index == 0 else "beacon_sun"
	points[id] = p + Vector3(0,0,-0.31)
	piece(p + Vector3.UP * 0.075, Vector3(0.94,0.16,0.94), ROCK,true, Vector3.ZERO, 3)
	piece(p + Vector3.UP * 0.44, Vector3(0.36,0.75,0.35), STONE,true, Vector3.ZERO, 1)
	var dish := CylinderMesh.new()
	dish.top_radius = 0.45
	dish.bottom_radius = 0.235
	dish.height = 0.24
	dish.radial_segments = 24
	_mesh(dish,p+Vector3.UP*0.795, bronze)
	var rim := TorusMesh.new()
	rim.outer_radius = 0.46
	rim.inner_radius = 0.40
	rim.rings = 20
	rim.ring_segments = 6
	_mesh(rim,p+Vector3.UP*0.91, bronze)
	_mesh(dish, p+Vector3.UP*0.868, ash, Vector3(0.86,0.16,0.86))
	var panel := BoxMesh.new()
	panel.size = Vector3(0.41,0.43,0.054)
	_mesh(panel,p+Vector3(0.0,0.52,-0.191),bronze).rotation.z = -0.04 if index==0 else 0.036
	glyphs.append(_mesh(_symbol(index), p+Vector3(0,0.522,-0.223), carved))
	var holder := Node3D.new()
	add_child(holder)
	holder.position = p + Vector3.UP * 0.91
	var flame := CylinderMesh.new()
	flame.top_radius = 0.013
	flame.bottom_radius = 0.182
	flame.height = 0.56
	flame.radial_segments = 12
	flame.rings = 3
	var fx := MeshInstance3D.new()
	fx.mesh = flame
	fx.position = Vector3.UP * 0.22
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var heat := ShaderMaterial.new()
	heat.shader = TORCH_SHADER
	fx.material_override = heat
	fx.visibility_range_end = 42.0
	holder.add_child(fx)
	var glow := OmniLight3D.new()
	glow.position = Vector3.UP * 0.29
	glow.light_color = Color("#ffb56e")
	glow.light_energy = 1.72
	glow.omni_range = 4.4
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = 20.0
	glow.distance_fade_length = 8.0
	glow.light_bake_mode = Light3D.BAKE_DISABLED
	holder.add_child(glow)
	fires.append(holder)

func _symbol(index: int) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 24:
		var a := TAU * float(i) / 24.0
		var b := TAU * float(i+1) / 24.0
		var step_a := Vector2(cos(a),sin(a))
		var step_b := Vector2(cos(b),sin(b))
		var radius := 0.106 if index == 0 else 0.075
		if index == 0 and absf(wrapf((a+b)*0.5,-PI,PI)) < 0.76: continue
		var inset_a := radius - (0.017 + 0.029 * (1.0-cos(a))*0.5 if index==0 else 0.017)
		var inset_b := radius - (0.017 + 0.029 * (1.0-cos(b))*0.5 if index==0 else 0.017)
		var v0 := Vector3(step_a.x*radius,step_a.y*radius,0)
		var v1 := Vector3(step_b.x*radius,step_b.y*radius,0)
		var v2 := Vector3(step_b.x*inset_b,step_b.y*inset_b,0)
		var v3 := Vector3(step_a.x*inset_a,step_a.y*inset_a,0)
		_face(st,v0,v1,v2,v3)
	if index==1:
		for i in 8:
			var a := TAU*float(i)/8.0
			var d := Vector3(cos(a),sin(a),0)
			var n := Vector3(-d.y,d.x,0)*0.009
			_face(st,d*0.098-n,d*0.137-n,d*0.137+n,d*0.098+n)
	st.generate_normals()
	return st.commit()

func _reward() -> void:
	var p := Vector3(0.31,_g(0.31,2.38),2.38)
	points["beacon_reward"] = p + Vector3(0.0,0.0,-0.62)
	piece(p + Vector3.UP*0.084,Vector3(1.76,0.21,1.28),STONE,true,Vector3.ZERO)
	coffer = Coffer.new()
	add_child(coffer)
	coffer.position = p + Vector3.UP*0.203
	coffer.install(true)

func _refresh() -> void:
	for i in 2:
		var awake := moon_lit if i==0 else not warded
		fires[i].visible = awake
		glyphs[i].material_override = vivid if awake else carved
	if rewarded and not coffer.opened:
		coffer.unlock(true)

func beacon_point(action: String) -> Vector3:
	var p: Variant = points.get(action)
	return to_global(p) if p is Vector3 else Vector3.INF

func append_beacon_points(list: Array) -> void:
	list.append([beacon_point("beacon_clue"), "beacon_clue", "Прочитать плиту", SHRINE_ID])
	if warded:
		if not moon_lit: list.append([beacon_point("beacon_moon"), "beacon_moon", "Зажечь чашу Луны", SHRINE_ID])
		list.append([beacon_point("beacon_sun"), "beacon_sun", "Зажечь чашу Солнца", SHRINE_ID])
	if not rewarded:
		list.append([beacon_point("beacon_reward"), "beacon_reward", "Осмотреть печать" if warded else "Открыть сундук маяка", SHRINE_ID])

func use_beacon(action: String) -> String:
	match action:
		"beacon_clue":
			return "read"
		"beacon_moon":
			if not warded or moon_lit: return ""
			moon_lit = true
			_refresh()
			set_process(true)
			return "moon"
		"beacon_sun":
			if not warded: return ""
			if not moon_lit: return "wrong"
			warded = false
			_refresh()
			set_process(false)
			return "solved"
		"beacon_reward":
			if rewarded: return ""
			if warded: return "locked"
			rewarded = true
			coffer.unlock(false)
			return "reward"
	return ""

func _process(_delta: float) -> void:
	if way.magic.dead and warded:
		moon_lit = false
		_refresh()
		set_process(false)
