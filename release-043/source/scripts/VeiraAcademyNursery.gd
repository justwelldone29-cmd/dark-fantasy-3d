extends "res://scripts/VeiraAcademyGardenCraft.gd"
## «Сад под снегом»: a small Academy side story, no main quest or combat patch.

const Lens = preload("res://scripts/AstrolabeLens.gd")
const CisternTone = preload("res://art/nursery/nursery_rill.res")
const CisternIce = preload("res://art/nursery/cistern_ice.res")
const CisternPour = preload("res://shaders/nursery_pour.gdshader")
const HOME := "starveil"
const AREA_NAME := "WinterNursery"
const ANCHOR := Vector3(7.22,0.0,2.52)
const HINGE := Vector3(-.925,.035,FRONT_Z-.018)
const NOTE := Vector3(-2.20,0,-.52)
const TAP := Vector3(2.39,0,-.53)
const DOOR := Vector3(.0,0,.62)
const SEEDS := Vector3(.0,0,2.74)
const PLUG := Vector3(2.38,1.128,-.477)
enum Phase { FROZEN, THAWED, WATER, OPEN }
signal cue(value: String)
var stage := Phase.FROZEN
var frontier: Node3D
var ice: StaticBody3D
var ice_mesh: MeshInstance3D
var handle: Node3D
var door: StaticBody3D
var strikebox: CollisionShape3D
var falling_water: MeshInstance3D
var pour: ShaderMaterial
var trickle: AudioStreamPlayer3D
var melt := 0.0
var flow := 0.0
var opening := 0.0
var last_hint := -30000

func install(host: Node3D, complete: bool) -> void:
	name = AREA_NAME
	frontier = host
	var site := get_parent() as Node3D
	# East of the existing teacher's itinerary and outside the coffer and astrolabe lanes.
	position = ANCHOR + Vector3.UP*(site.surface_route[1].y-site.global_position.y+.014)
	rotation.y = PI*.5
	create_art()
	_lectern()
	_frozen_outlet()
	_tap_lever()
	_build_door()
	_drop_mesh()
	_rill_sound()
	if complete:
		stage = Phase.OPEN
		melt = 1.0
		flow = 1.0
		opening = 1.0
		ice.collision_layer = 0
		trickle.play()
	else:
		healthy.hide()
	_update_motion()
	set_process(false)

func append_points(at: Vector3, list: Array) -> void:
	if at.distance_squared_to(global_position)>15.0*15.0: return
	list.append([to_global(NOTE),"nursery_note","Прочитать записку садовницы",HOME])
	if stage<=Phase.THAWED:
		var label := "Осмотреть замёрзший кран" if stage==Phase.FROZEN else "Открыть кран"
		list.append([to_global(TAP),"nursery_tap",label,HOME])
	var here := to_local(at)
	if stage!=Phase.OPEN and absf(here.x)<1.50 and here.z<DOOR.z+.64:
		var label := "Открыть дверь зимнего сада" if stage==Phase.WATER and flow>=.83 else "Осмотреть дверь зимнего сада"
		list.append([to_global(DOOR),"nursery_door",label,HOME])
	elif stage==Phase.OPEN and opening>=.84 and absf(here.x)<.91 and here.z>1.46:
		list.append([to_global(SEEDS),"nursery_seeds","Осмотреть рассаду",HOME])

func action_point(key: String) -> Vector3:
	match key:
		"nursery_note": return to_global(NOTE)
		"nursery_tap": return to_global(TAP)
		"nursery_door": return to_global(DOOR)
		"nursery_seeds": return to_global(SEEDS)
	return Vector3.INF

func use(key: String, from: Vector3) -> String:
	var point := action_point(key)
	if not point.is_finite() or from.distance_to(point+Vector3.UP*.9)>=2.8: return ""
	match key:
		"nursery_note": return "note_done" if stage==Phase.OPEN else "note"
		"nursery_tap":
			if stage==Phase.FROZEN or melt<.90: return "still_frozen"
			if stage!=Phase.THAWED: return ""
			stage = Phase.WATER
			if not trickle.playing: trickle.play()
			set_process(true)
			frontier.world.magic.fx.sound("hit",to_global(TAP+Vector3.UP),.91,-8.6)
			return "water"
		"nursery_door":
			var here := to_local(from)
			if absf(here.x)>=1.50 or here.z>=DOOR.z+.64: return ""
			if stage<Phase.WATER: return "still_dry"
			if flow<.83: return "waiting"
			if stage==Phase.OPEN: return ""
			stage = Phase.OPEN
			set_process(true)
			frontier.world.magic.fx.sound("hit",to_global(DOOR+Vector3.UP),.68,-8.8)
			return "restored"
		"nursery_seeds":
			var here := to_local(from)
			if stage==Phase.OPEN and opening>=.84 and absf(here.x)<.91 and here.z>1.46: return "seeds"
	return ""

func _receive_magic(_index: int, element: String) -> void:
	if stage!=Phase.FROZEN or not is_instance_valid(ice) or not is_instance_valid(frontier): return
	var world: Node3D = frontier.world
	if world.magic.dead or world.magic.menu_open or world.arrival_active or world.region.below or not frontier.inside_id.is_empty() or get_tree().paused: return
	if is_instance_valid(frontier.map_ui) and frontier.map_ui.is_open(): return
	if is_instance_valid(frontier.waystones) and frontier.waystones.is_open(): return
	if frontier.hero.global_position.distance_squared_to(ice.global_position)>38.0*38.0: return
	if element!="fire":
		var t := Engine.get_physics_frames()
		if t-last_hint>Engine.physics_ticks_per_second*2:
			last_hint=t
			cue.emit("wrong_magic")
		return
	stage = Phase.THAWED
	ice.set_deferred("collision_layer",0)
	set_process(true)
	world.magic.fx.burst(ice.global_position,Color("#dbeef0"),.57,"frost")
	world.magic.fx.sound("frost",ice.global_position,1.31,-8.2)
	cue.emit("thawed")

func _process(dt: float) -> void:
	if stage>=Phase.THAWED and melt<1.0: melt=move_toward(melt,1.0,dt*1.63)
	if stage>=Phase.WATER and flow<1.0:
		var before := flow
		flow=move_toward(flow,1.0,dt*.72)
		if before<.83 and flow>=.83:
			frontier.detect_cooldown=0.0
			cue.emit("water_arrived")
	if stage==Phase.OPEN and opening<1.0: opening=move_toward(opening,1.0,dt*1.19)
	_update_motion()
	if (stage==Phase.THAWED and melt>=1.0) or (stage==Phase.WATER and flow>=1.0) or (stage==Phase.OPEN and opening>=1.0): set_process(false)

func _update_motion() -> void:
	if melt>=.98: ice_mesh.hide()
	else: ice_mesh.scale=Vector3(1.0,.95,1.0)*(1.0-smoothstep(0.0,.98,melt))
	handle.rotation.z=lerpf(0.0,-.97,smoothstep(0.0,.58,flow))
	garden_water.set_shader_parameter("wet_length",flow)
	pour.set_shader_parameter("wet_length",clampf(flow*5.0,0.0,1.0))
	creek_display.visible=flow>.012
	falling_water.visible=flow>.008
	door.rotation.y=-1.52*smoothstep(0.0,1.0,opening)
	var passable := opening>=.83
	if strikebox.disabled!=passable:
		strikebox.set_deferred("disabled",passable)
	if opening>.28:
		hide_cuttings()
		healthy.show()
	thaw_light.light_energy=lerpf(.39,.91,smoothstep(.22,.96,opening))

func hide_cuttings() -> void:
	if dry.visible: dry.hide()

func _lectern() -> void:
	var mat := _palette(BEAM)
	var s := Node3D.new()
	s.name = "GardenersLetter"
	s.position = NOTE+Vector3(0,0,.58)
	s.rotation.y = -.29
	add_child(s)
	var box := BoxMesh.new()
	var planks: Array = []
	var sides: Array = []
	for i in 5:
		planks.append(Transform3D(Basis(Vector3.RIGHT,-.21).scaled_local(Vector3(.203,.09,.51)),Vector3((i-2)*.207,.944,-.074)))
	for x: float in [-.42,.42]:
		for z: float in [-.25,.04]:
			sides.append(Transform3D(Basis(Vector3.RIGHT,.148).scaled_local(Vector3(.124,.92,.097)),Vector3(x,.46,z)))
		sides.append(Transform3D(Basis(Vector3.RIGHT,.43).scaled_local(Vector3(.127,.44,.10)),Vector3(x,.35,-.1)))
	_collection("ReadingSurface",box,planks,_palette(WOOD),33.0).reparent(s,false)
	_collection("ReadingTrestle",box,sides,mat,33.0).reparent(s,false)
	var leaf := Node3D.new()
	leaf.position = Vector3(.06,1.011,-.085)
	leaf.rotation = Vector3(-.215,.13,0)
	s.add_child(leaf)
	var vellum := BoxMesh.new()
	vellum.size = Vector3(.396,.017,.333)
	_display(leaf,"Vellum",vellum,material_for("paper"))
	var lines: Array = []
	for i in 7:
		lines.append(Transform3D(Basis(Vector3.UP,sin(i*3.1)*.059).scaled_local(Vector3(.292-(i%3)*.039,.006,.008)),Vector3(-.004,.012,-.101+i*.033)))
	_collection("HandwrittenLines",box,lines,material_for("ink"),17.0).reparent(leaf,false)
	var pebble := SphereMesh.new()
	pebble.rings = 4
	pebble.radial_segments = 8
	var weighted := _display(leaf,"StonePaperWeight",pebble,_palette(ROCK),Vector3(-.127,.039,.096))
	weighted.scale = Vector3(.076,.056,.054)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.02,1.01,.50)
	col.shape = shape
	col.position = s.position+Vector3.UP*.493
	col.rotation.y = s.rotation.y
	body.add_child(col)

func _frozen_outlet() -> void:
	# Reuse Veira's native spell receiver type, not the astrolabe quest or target mesh.
	# Its attack rays are unchanged; both hand streams and actual projectiles recognize this body.
	ice = Lens.new()
	ice.name = "IcePlug"
	ice.collision_layer = 4
	ice.collision_mask = 0
	ice.position = PLUG
	add_child(ice)
	ice.struck.connect(_receive_magic)
	var capture := CollisionShape3D.new()
	var shell := BoxShape3D.new()
	shell.size = Vector3(.485,.62,.462)
	capture.shape = shell
	capture.position = Vector3(.01,-.086,-.041)
	ice.add_child(capture)
	var frost := StandardMaterial3D.new()
	frost.vertex_color_use_as_albedo = true
	frost.cull_mode = BaseMaterial3D.CULL_DISABLED
	frost.albedo_texture = preload("res://art/pass/snow_02_diff_1k.jpg")
	frost.normal_enabled = true
	frost.normal_texture = preload("res://art/pass/snow_02_nor_gl_1k.jpg")
	frost.normal_scale = .29
	frost.uv1_triplanar = true
	frost.uv1_scale = Vector3.ONE * 3.28
	frost.metallic = .02
	frost.roughness = .316
	ice_mesh = _display(ice,"IceOnSpout",CisternIce,frost,Vector3.ZERO,31.0)

func _tap_lever() -> void:
	handle = Node3D.new()
	handle.name = "CisternHandle"
	handle.position = Vector3(2.57,1.14,-.497)
	add_child(handle)
	var rim := CylinderMesh.new()
	rim.radial_segments = 13
	rim.top_radius = .074
	rim.bottom_radius = .082
	rim.height = .105
	var thrust := _display(handle,"Spindle",rim,material_for("copper"))
	thrust.rotation.x = PI*.5
	var bar := BoxMesh.new()
	bar.size=Vector3(.069,.31,.06)
	var lever := _display(handle,"Handle",bar,material_for("copper"),Vector3(0,.157,.0))
	lever.rotation.z = .13
	var wood := BoxMesh.new()
	wood.size=Vector3(.125,.109,.115)
	_display(handle,"OakGrip",wood,_palette(BEAM),Vector3(-.019,.31,.002))

func _build_door() -> void:
	door = StaticBody3D.new()
	door.name = "HingedWindDoor"
	door.position = HINGE
	add_child(door)
	strikebox = CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.825,2.0,.138)
	strikebox.position = Vector3(.912,.995,0)
	strikebox.shape = shape
	door.add_child(strikebox)
	var models: Dictionary = {WOOD:[],BEAM:[],IRON:[]}
	for k in 7:
		var x := .129+k*.258
		var h := 1.25+(.026 if k==1 else sin(k*4.3)*.021)
		models[WOOD].append(Transform3D(Basis(Vector3.BACK,sin(k*4.1)*.015).scaled_local(Vector3(.244,h,.109)),Vector3(x,h*.5+.036,.002)))
	for x: float in [.058,1.775]:
		models[BEAM].append(Transform3D(Basis.from_scale(Vector3(.118,1.99,.148)),Vector3(x,1.006,0)))
	for y in [.18,.81,1.31,1.99]:
		models[BEAM].append(Transform3D(Basis.from_scale(Vector3(1.79,.084,.144)),Vector3(.912,y,-.012)))
	models[BEAM].append(Transform3D(Basis(Vector3.BACK,.80).scaled_local(Vector3(.115,1.781,.082)),Vector3(.883,.752,-.072)))
	for y in [.31,1.30]:
		models[IRON].append(Transform3D(Basis(Vector3.BACK,-.067).scaled_local(Vector3(.388,.07,.07)),Vector3(.14,y,-.085)))
	models[IRON].append(Transform3D(Basis.from_scale(Vector3(.082,.22,.102)),Vector3(1.56,1.03,-.084)))
	for x in [.424,.913,1.40]:
		models[WOOD].append(Transform3D(Basis(Vector3.BACK,sin(x*8.81)*.015).scaled_local(Vector3(.041,.648,.087)),Vector3(x,1.656,-.042)))
	models[WOOD].append(Transform3D(Basis(Vector3.BACK,.008).scaled_local(Vector3(1.67,.047,.096)),Vector3(.912,1.677,-.042)))
	for mat: int in models:
		_collection("DoorPlanks%d" % mat,BoxMesh.new(),models[mat],_palette(mat),43.0).reparent(door,false)
	var window := BoxMesh.new()
	window.size = Vector3(1.60,.63,.039)
	_display(door,"DoorGlass",window,material_for("pane"),Vector3(.912,1.647,0))
	var ring := TorusMesh.new()
	ring.inner_radius=.045
	ring.outer_radius=.068
	ring.rings=18
	ring.ring_segments=6
	var pull := _display(door,"HandForgedPull",ring,material_for("copper"),Vector3(1.585,1.013,-.118))
	pull.rotation.x=PI*.5

func _drop_mesh() -> void:
	# Continuous cross section: flow starts in the open throat and falls into the back of the channel.
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	const LENGTH_SEGMENTS := 14
	const RADIAL_SEGMENTS := 9
	var rings: Array[PackedVector3Array] = []
	for j in range(LENGTH_SEGMENTS+1):
		var t := float(j)/LENGTH_SEGMENTS
		var center := Vector3(2.38+sin(t*3.21)*.006,1.118-.361*pow(t,1.67),-.466-.186*t)
		var radius := lerpf(.034,.018,t)+.004*cos(t*TAU*1.63)
		var axis := Vector3(0,-.361*1.67*pow(t,.67),-.186).normalized()
		var flank := axis.cross(Vector3.RIGHT).normalized()
		var ring := PackedVector3Array()
		for i in RADIAL_SEGMENTS:
			var a := i*TAU/RADIAL_SEGMENTS
			ring.append(center+Vector3.RIGHT*cos(a)*radius+flank*sin(a)*radius*.84)
		rings.append(ring)
	for j in LENGTH_SEGMENTS:
		for i in RADIAL_SEGMENTS:
			var k := (i+1)%RADIAL_SEGMENTS
			var y := float(j)/LENGTH_SEGMENTS
			var y2 := float(j+1)/LENGTH_SEGMENTS
			var u := float(i)/RADIAL_SEGMENTS
			var u2 := float(i+1)/RADIAL_SEGMENTS
			_quad_uv(s,rings[j][i],rings[j][k],rings[j+1][k],rings[j+1][i],Vector2(u,y),Vector2(u2,y),Vector2(u2,y2),Vector2(u,y2))
	s.generate_normals()
	pour=ShaderMaterial.new()
	pour.shader=CisternPour
	falling_water=_display(self,"CisternPour",s.commit(),pour,Vector3.ZERO,29.0)
	falling_water.extra_cull_margin=.047

func _rill_sound() -> void:
	trickle=AudioStreamPlayer3D.new()
	trickle.name="NurseryIrrigationSound"
	trickle.stream=CisternTone
	trickle.position=Vector3(2.015,.71,.64)
	trickle.max_distance=12.0
	trickle.unit_size=1.19
	trickle.volume_db=-18.0
	trickle.max_polyphony=1
	add_child(trickle)

func _exit_tree() -> void:
	if is_instance_valid(trickle): trickle.stop()
