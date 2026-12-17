extends "res://scripts/Masonry.gd"
## The bell and its forest shelter are dressed as one walkable side path.
## All materials reuse existing Veira textures. No second map pin or coin source.
const STUMP = preload("res://art/pass/tree_stump_01.gltf")
const DEBRIS = preload("res://scripts/ForestDebris.gd")
const LIGHT_MESH = preload("res://art/pass/wooden_lantern_01.gltf")
const RING_CLIP: AudioStreamWAV = preload("res://art/beacon/keeper_chime.res")
const SHRINE_ID := "duskbeacon"
const BELL_LOCAL := Vector2(5.85,-0.65)
const SHED_LOCAL := Vector2(12.2,27.0)
const CAIRNS := [
	Vector2(7.5,4.0), Vector2(9.2,9.0), Vector2(10.3,14.4), Vector2(11.9,19.5),
]
const BELL_PROFILE := [
	Vector2(0.08,0.358), Vector2(0.18,0.350), Vector2(0.215,0.305),
	Vector2(0.175,0.245), Vector2(0.260,0.205), Vector2(0.335,0.122),
	Vector2(0.382,0.014), Vector2(0.418,-0.128), Vector2(0.459,-0.235),
	Vector2(0.538,-0.313), Vector2(0.548,-0.351), Vector2(0.530,-0.368),
	Vector2(0.492,-0.362), Vector2(0.466,-0.322), Vector2(0.411,-0.231),
	Vector2(0.385,-0.126), Vector2(0.345,-0.010), Vector2(0.305,0.087),
	Vector2(0.226,0.165), Vector2(0.054,0.175),
]
var land: Node3D
var clapper_found := false
var restored := false
var bell_yoke: Node3D
var bell_clapper: Node3D
var loose_tongue: Node3D
var lit_lanterns: Array[OmniLight3D] = []
var pendulum_audio: AudioStreamPlayer3D
var signal_age := 0.0
var ring_count := 0
var voice_sent := false
var points: Dictionary = {}
var tarnished: StandardMaterial3D
var burnished: StandardMaterial3D
var rope_mat: StandardMaterial3D
var etched: StandardMaterial3D
var lens_material: StandardMaterial3D
var dark_glass: StandardMaterial3D
var lit_glass: StandardMaterial3D
var glass_parts: Array = []
var rng := RandomNumberGenerator.new()

func install(world: Node3D, found: bool, completed: bool) -> void:
	land = world
	name = "BellTrail"
	clapper_found = found or completed
	restored = completed
	rng.seed = 733508
	_make_materials()
	_bell_station()
	_trail()
	_keeper_shelter()
	bake()
	_set_flags()
	set_process(false)

func _make_materials() -> void:
	tarnished = StandardMaterial3D.new()
	tarnished.albedo_texture = preload("res://art/Rock058_1K-JPG_Color.jpg")
	tarnished.uv1_scale = Vector3(1.16,1.52,1.0)
	tarnished.albedo_color = Color("#a38967")
	tarnished.roughness = 0.63
	tarnished.metallic = 0.61
	tarnished.vertex_color_use_as_albedo = true
	burnished = tarnished.duplicate() as StandardMaterial3D
	burnished.albedo_color = Color("#c2a073")
	burnished.metallic = 0.51
	burnished.roughness = 0.45
	rope_mat = StandardMaterial3D.new()
	rope_mat.albedo_texture = preload("res://art/pass/bark_diffuse.jpg")
	rope_mat.albedo_color = Color("#b09976")
	rope_mat.roughness = 1.0
	rope_mat.uv1_scale = Vector3(1.0,5.0,1.0)
	etched = StandardMaterial3D.new()
	etched.albedo_color = Color("#cdb187")
	etched.roughness = 0.68
	etched.metallic = 0.18
	lens_material = StandardMaterial3D.new()
	lens_material.albedo_color = Color("#bda474")
	lens_material.roughness = 0.8
	lens_material.emission_enabled = true
	lens_material.emission = Color("#ffb76a")
	lens_material.emission_energy_multiplier = 0.42

func _ground(p: Vector2) -> float:
	var point := to_global(Vector3(p.x,0.0,p.y))
	return land.altitude(point.x,point.z) - global_position.y

func _base(p: Vector2) -> Vector3:
	return Vector3(p.x,_ground(p),p.y)

func _mesh(parent: Node3D, form: Mesh, point: Vector3, mat: Material = null, far: float = 43.0) -> MeshInstance3D:
	var display := MeshInstance3D.new()
	display.mesh = form
	display.material_override = mat
	display.position = point
	display.visibility_range_end = far
	parent.add_child(display)
	return display

func _plank(end_a: Vector3, end_b: Vector3, cross_size: Vector2, kind: int, solid: bool = false) -> void:
	var direction := end_b - end_a
	var basis := Basis.looking_at(direction.normalized(), Vector3.RIGHT if absf(direction.normalized().y) > 0.98 else Vector3.UP)
	piece((end_a+end_b)*0.5,Vector3(cross_size.x,cross_size.y,direction.length()),kind,solid,basis.get_euler())

func _solid_rocks(at: Vector3, width: float, length: float) -> void:
	for i in 4:
		var x := at.x + rng.randf_range(-width,width)
		var z := at.z + rng.randf_range(-length,length)
		var p := _base(Vector2(x,z))
		piece(p + Vector3.UP * 0.09,Vector3(0.43 + rng.randf()*0.32,0.32,0.64),ROCK,false,
			Vector3(rng.randf_range(-0.2,0.2),rng.randf()*TAU,rng.randf_range(-0.2,0.2)),3)

func _bell_station() -> void:
	var p := _base(BELL_LOCAL)
	points["beacon_bell"] = _base(BELL_LOCAL + Vector2(0,-0.95))
	_solid_rocks(p,1.45,0.61)
	for i in [-1,1]:
		var foot := _base(BELL_LOCAL + Vector2(i*1.07,0.0))
		var top := p + Vector3(i*1.12,2.88,-0.02)
		piece(foot + Vector3.UP*.13,Vector3(.61,.33,.62),ROCK,true,Vector3(0,0.11*i,0),3)
		_plank(foot+Vector3.UP*.11,top,Vector2(.23,.24),BEAM,true)
		piece(top-Vector3.UP*.33,Vector3(.285,.11,.286),IRON,false,Vector3(.01,0,-0.02*i))
		piece(top-Vector3.UP*.37,Vector3(.106,.09,.306),IRON)
		_plank(p+Vector3(i*1.05,1.91,.02),p+Vector3(i*.66,2.59,.01),Vector2(.131,.166),WOOD)
		_plank(foot+Vector3(i*.21,0.68,.37),foot+Vector3(i*.22,.15,1.01),Vector2(.143,.15),BEAM)
	_plank(p+Vector3(-1.43,2.64,.015),p+Vector3(1.45,2.60,-.03),Vector2(.31,.28),BEAM,true)
	_plank(p+Vector3(-1.36,2.83,-.22),p+Vector3(1.38,2.80,-.22),Vector2(.36,.15),WOOD)
	_plank(p+Vector3(-1.37,2.83,.24),p+Vector3(1.38,2.80,.24),Vector2(.36,.15),WOOD)
	_plank(p+Vector3(-.84,2.70,-.38),p+Vector3(.79,2.68,-.38),Vector2(.081,.24),WOOD)
	# Pendant under the main spanning beam, independent from its fixed frame.
	bell_yoke = Node3D.new()
	bell_yoke.name = "KeeperBellPivot"
	bell_yoke.position = p + Vector3(0.01,2.477,-.034)
	add_child(bell_yoke)
	var bell := _revolve(BELL_PROFILE, 32, tarnished)
	_mesh(bell_yoke,bell,Vector3(0,-.377,0))
	for data in [Vector2(-.293,.526),Vector2(-.221,.471),Vector2(.113,.342)]:
		var band := TorusMesh.new()
		band.inner_radius = data.y-.04
		band.outer_radius = data.y
		band.rings = 27
		band.ring_segments = 5
		_mesh(bell_yoke,band,Vector3(0,data.x-.377,0),burnished)
	bell_clapper = _tongue(bell_yoke,Vector3(0,-.40,0))
	_rope(bell_yoke,Vector3(.445,-.236,.05),Vector3(.64,-1.85,.31))
	pendulum_audio = AudioStreamPlayer3D.new()
	pendulum_audio.name = "KeeperBellChime"
	pendulum_audio.position = Vector3(0,-.39,0)
	pendulum_audio.unit_size = 4.0
	pendulum_audio.max_distance = 56.0
	pendulum_audio.volume_db = -8.0
	pendulum_audio.max_polyphony = 1
	pendulum_audio.stream = RING_CLIP
	pendulum_audio.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	bell_yoke.add_child(pendulum_audio)
	_lantern(p + Vector3(-1.05,1.38,-.20),113)
	_lantern(p + Vector3(1.07,1.38,.21),290)

func _revolve(profile: Array, count: int, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for j in range(profile.size()-1):
		var a: Vector2 = profile[j]
		var b: Vector2 = profile[j+1]
		for i in count:
			for ii: Vector2i in [Vector2i(i,j), Vector2i(i+1,j+1), Vector2i(i+1,j),
				Vector2i(i,j), Vector2i(i,j+1), Vector2i(i+1,j+1)]:
				var line: Vector2 = a if ii.y==j else b
				var angle := float(ii.x)*TAU/count
				var variation := 0.95+0.052*sin(angle*5.0+ii.y*.72) + 0.023*cos(angle*9.0+ii.y*.5)
				var color := Color(variation,variation,variation)
				if ii.y >= 11: color = color.darkened(0.16)
				if ii.y in [5,6,9,10]: color = color.lightened(0.12)
				st.set_color(color)
				st.set_uv(Vector2(float(ii.x)/count,float(ii.y)/(profile.size()-1)))
				st.add_vertex(Vector3(line.x*cos(angle),line.y,line.x*sin(angle)))
	st.index()
	st.generate_normals()
	st.generate_tangents()
	return st.commit()

func _tongue(parent: Node3D, at: Vector3) -> Node3D:
	var holder := Node3D.new()
	holder.position = at
	parent.add_child(holder)
	var form := _revolve([Vector2(.017,.30),Vector2(.058,.271),Vector2(.064,.217),Vector2(.03,.171),
		Vector2(.034,-.175),Vector2(.067,-.207),Vector2(.083,-.284),Vector2(.054,-.346),Vector2(.006,-.364)],20,burnished)
	_mesh(holder,form,Vector3.ZERO)
	return holder

func _rope(parent: Node3D, from: Vector3, to: Vector3) -> void:
	var forms := SurfaceTool.new()
	forms.begin(Mesh.PRIMITIVE_TRIANGLES)
	forms.set_material(rope_mat)
	# Fixed bell pull with a slight belly and hand-wrapped end.
	for ring in 14:
		for side in 8:
			for key: Vector2i in [Vector2i(ring,side),Vector2i(ring+1,side),Vector2i(ring,side+1),
					Vector2i(ring,side+1),Vector2i(ring+1,side),Vector2i(ring+1,side+1)]:
				var t := float(key.x)/14.0
				var angle := float(key.y)*TAU/8
				var center := from.lerp(to,t)+Vector3(.14*sin(t*PI),0,.072*sin(t*PI*1.2))
				var thick := 0.015+0.026*smoothstep(.71,.93,t)*smoothstep(1.05,.94,t)
				forms.set_uv(Vector2(float(key.y)/8.0,t))
				forms.add_vertex(center+Vector3(cos(angle)*thick,0,sin(angle)*thick))
	forms.generate_normals()
	_mesh(parent,forms.commit(),Vector3.ZERO,null,31.0)

func _lantern(p: Vector3, facing: int) -> void:
	var prop := LIGHT_MESH.instantiate() as Node3D
	add_child(prop)
	prop.scale = Vector3.ONE * 1.28
	prop.position = p-Vector3.UP*.48
	prop.rotation.y = deg_to_rad(facing)
	for raw in prop.find_children("*","MeshInstance3D",true,false):
		var mesh := raw as MeshInstance3D
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.visibility_range_end = 42.0
		for surface in mesh.mesh.get_surface_count():
			var glass := mesh.get_active_material(surface) as StandardMaterial3D
			if not glass or not glass.resource_name.to_lower().contains("glass"):
				continue
			if not dark_glass:
				dark_glass = glass.duplicate() as StandardMaterial3D
				dark_glass.albedo_color = Color("#5d4631d7")
				dark_glass.emission_enabled = false
				dark_glass.roughness = 0.84
				lit_glass = glass.duplicate() as StandardMaterial3D
				lit_glass.albedo_color = Color("#e0c099ee")
				lit_glass.emission_enabled = true
				lit_glass.emission = Color("#c36e2f")
				lit_glass.emission_energy_multiplier = 0.65
			glass_parts.append([mesh,surface])
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("#ffc183")
	lamp.position = p - Vector3.UP*.07
	lamp.light_energy = .84
	lamp.omni_range = 5.3
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 20.0
	lamp.distance_fade_length = 7.0
	lamp.light_bake_mode = Light3D.BAKE_DISABLED
	add_child(lamp)
	lit_lanterns.append(lamp)
	var spark := SphereMesh.new()
	spark.radius = .036
	spark.height = .082
	spark.radial_segments = 10
	spark.rings = 4
	var wick := _mesh(lamp,spark,Vector3.ZERO,lens_material,29.0)
	wick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _trail() -> void:
	var start := BELL_LOCAL + Vector2(0.96,2.26)
	var end := SHED_LOCAL + Vector2(0,-1.53)
	var stones := [start]
	stones.append_array(CAIRNS)
	stones.append(end)
	for i in range(1,stones.size()):
		var a: Vector2 = stones[i-1]
		var b: Vector2 = stones[i]
		var axis := a.direction_to(b).orthogonal()
		for j in 4:
			var p := a.lerp(b,float(j)/4.0)
			var q: Vector2 = p + axis* rng.randf_range(-.62,.63)
			var at := _base(q)
			if rng.randf() > .36:
				piece(at + Vector3.UP*.005,Vector3(.42+rng.randf()*.29,.12,.43+rng.randf()*.15),ROCK,false,Vector3(0,rng.randf()*TAU,0),3)
		if i >= stones.size()-1: continue
		var point := _base(b + axis * (1.14 if i%2 else -1.02))
		_cairn(point,axis,i)
		if i != 2:
			var foliage := _mesh(self,DEBRIS.fern(),point+Vector3(.23,0,.37),null,24.0)
			foliage.scale = Vector3.ONE*(.64+rng.randf()*.58)
			foliage.rotation.y = rng.randf()*TAU
			foliage.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _cairn(at: Vector3, direction: Vector2, index: int) -> void:
	# Hand-built low cairns with brass chits, not oversized glowing game arrows.
	for i in 4:
		var gain := float(i)
		var mesh: Mesh = DEBRIS.mossy_stone(index+i)
		var bounds := mesh.get_aabb()
		var target := .75 - .155*gain
		var scale_ := target/maxf(.08,maxf(bounds.size.x,bounds.size.z))
		var rock := _mesh(self,mesh,at+Vector3(.047*sin(i*1.7),.125*gain-bounds.position.y*scale_,.021*cos(i*1.3)),null,38.0)
		rock.scale = Vector3.ONE*scale_
		rock.rotation.y = index*1.1 + i*.713
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plaque := BoxMesh.new()
	plaque.size = Vector3(.18,.15,.046)
	var copper_tag := _mesh(self,plaque,at+Vector3(direction.x*.10,.33,direction.y*.10),etched,31.0)
	copper_tag.rotation = Vector3(0,float(index)*.49,.129*index)

func _keeper_shelter() -> void:
	var p := _base(SHED_LOCAL)
	points["beacon_tongue"] = _base(SHED_LOCAL+Vector2(-.12,-.75))
	_solid_rocks(p,2.81,1.82)
	# An open pack shed tucked uphill. Torqued posts, missing shingles and
	# a stacked stone windbreak distinguish it from the standing shrine.
	for j in 6:
		var x := -1.57 + j*.59
		var at := _base(SHED_LOCAL+Vector2(x,1.48 + .09*cos(j)))
		piece(at+Vector3.UP*.29,Vector3(.67,.69,.66),ROCK,true,Vector3(0.18*sin(j),j*1.34,.08*cos(j)),3)
		if j != 2:
			piece(at+Vector3(.044,.69,.04),Vector3(.61,.31,.53),STONE,false,Vector3(.037*j,.1*cos(j),-.045*sin(j)))
	for i in [-1,1]:
		var front := _base(SHED_LOCAL+Vector2(i*1.54,-1.19))
		var back := _base(SHED_LOCAL+Vector2(i*1.61,1.24))
		_plank(front-Vector3.UP*.10, p+Vector3(i*1.56,2.48,-1.16),Vector2(.145,.185),BEAM,true)
		_plank(back-Vector3.UP*.05, p+Vector3(i*1.64,1.96,1.19),Vector2(.188,.175),BEAM,true)
		_plank(p+Vector3(i*1.55,2.43,-1.57),p+Vector3(i*1.64,1.99,1.60),Vector2(.17,.18),BEAM)
		_plank(front+Vector3.UP*1.37, p+Vector3(i*.91,2.41,-1.12),Vector2(.112,.129),WOOD)
		_plank(back+Vector3.UP*.32, front+Vector3.UP*1.01,Vector2(.11,.119),WOOD)
	_plank(p+Vector3(-1.78,2.43,-1.19),p+Vector3(1.82,2.40,-1.28),Vector2(.19,.178),BEAM)
	_plank(p+Vector3(-1.79,1.96,1.22),p+Vector3(1.83,1.92,1.24),Vector2(.155,.171),BEAM)
	for i in 12:
		var x := -1.69 + i*.31
		var a := p + Vector3(x,2.58+.041*sin(i),-1.54+.062*sin(i*1.8))
		var b := p + Vector3(x+.057*sin(i*2.7),2.02+.047*cos(i*2.6),1.63)
		if i in [3,6,10]:
			b = a.lerp(b,.40+.09*cos(i))
		_plank(a,b,Vector2(.30+.034*rng.randf(),.084),ROOF)
	for i in 5:
		var x := p.x-1.58+i*.245
		var z := p.z+.17+.104*sin(i)
		var b0 := _base(Vector2(x,z))
		piece(b0 + Vector3.UP*.16,Vector3(.18,.21,1.52),WOOD,false,Vector3(.18,.31+i*.107,.075),1)
	piece(p + Vector3(0,0.56,.54),Vector3(1.68,.15,.63),WOOD,true,Vector3(.06,.018,-.015))
	for i in [-1,1]:
		piece(p+Vector3(i*.67,.23,.55),Vector3(.145,.52,.52),BEAM,true)
	piece(p + Vector3(-.09,.681,.49),Vector3(.81,.057,.54),LINEN,false,Vector3(.07,.1,.036))
	piece(p+Vector3(-.14,.718,.58),Vector3(.59,.032,.40),LINEN,false,Vector3(.028,-.08,-.021))
	loose_tongue = _tongue(self,p+Vector3(-.14,.80,.52))
	loose_tongue.rotation = Vector3(0.26,-0.11,1.53)
	var stump := STUMP.instantiate() as Node3D
	add_child(stump)
	stump.position = _base(SHED_LOCAL+Vector2(-2.34,-.68))
	stump.scale = Vector3.ONE*.69
	stump.rotation = Vector3(.05,1.82,0.17)
	for stamp: Vector2 in [Vector2(2.07,-1.19), Vector2(-1.83,1.65), Vector2(1.32,1.84)]:
		var woodland := _mesh(self,DEBRIS.mushrooms(),_base(SHED_LOCAL+stamp),null,22.0)
		woodland.rotation.y = rng.randf()*TAU
		woodland.scale *= .94 + .38 * rng.randf()
		woodland.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lantern(p+Vector3(1.56,1.59,-1.22),0)

func _set_flags() -> void:
	bell_clapper.visible = restored
	loose_tongue.visible = not clapper_found
	for light in lit_lanterns:
		light.visible = restored
	for entry in glass_parts:
		entry[0].set_surface_override_material(entry[1],lit_glass if restored else dark_glass)

func action_point(action: String) -> Vector3:
	var raw: Variant = points.get(action)
	return to_global(raw) if raw is Vector3 else Vector3.INF

func append_points(list: Array) -> void:
	var bell_text := "Потянуть за верёвку" if restored else ("Вернуть язык колокола" if clapper_found else "Осмотреть колокол")
	list.append([action_point("beacon_bell"),"beacon_bell",bell_text,SHRINE_ID])
	if not clapper_found:
		list.append([action_point("beacon_tongue"),"beacon_tongue","Взять язык колокола",SHRINE_ID])

func use(action: String) -> String:
	if action == "beacon_tongue" and not clapper_found:
		clapper_found = true
		_set_flags()
		return "bell_find"
	if action != "beacon_bell":
		return ""
	if not clapper_found:
		return "bell_hint"
	if not restored:
		restored = true
		_set_flags()
		ring()
		return "bell_restore"
	return "bell_ring" if ring() else ""

func ring() -> bool:
	if not restored or is_processing(): return false
	signal_age = 0.0
	voice_sent = false
	ring_count += 1
	set_process(true)
	return true

func _process(delta: float) -> void:
	signal_age += delta
	var t := signal_age
	bell_yoke.rotation.x = sin(t*TAU*1.16)*exp(-1.70*t)*.46
	bell_clapper.rotation.x = sin(t*TAU*1.29-.82)*exp(-1.88*t)*.19
	if not voice_sent and t >= 0.16:
		voice_sent = true
		pendulum_audio.play()
	if t >= 2.45:
		bell_yoke.rotation.x = 0.0
		bell_clapper.rotation.x = 0.0
		set_process(false)

