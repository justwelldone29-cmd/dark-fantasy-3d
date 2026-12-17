extends "res://scripts/FrontierCraft.gd"
## Local east-court art. Uses the existing masonry, stone and wood materials.

const NurseryWater = preload("res://shaders/nursery_rill.gdshader")
const SOIL_ID := 9
const WIDTH := 1.67
const BACK_Z := 3.92
const FRONT_Z := 0.70
const EAVE_Y := 2.28
const RIDGE_Y := 3.06
const RILL_RUN := [Vector3(2.37, 0.757, -0.665), Vector3(2.35, 0.725, 0.14),
	Vector3(2.13, 0.706, 0.61), Vector3(1.89, 0.675, 0.95), Vector3(1.62, 0.627, 1.14),
	Vector3(1.43, 0.595, 1.40), Vector3(1.30, 0.548, 1.73),
	Vector3(1.21, 0.515, 2.09), Vector3(1.12, 0.491, 2.37)]
const PocketFern: Array[Mesh] = [preload("res://art/willow/fern_0.res"), preload("res://art/willow/fern_1.res")]
const PocketFernMaterial = preload("res://art/willow/fern_mat.res")
# Original geometry pre-baked in 4.5.1 from the same deterministic authoring functions.
const BLOOM_MESH = preload("res://art/nursery/winter_hellebores.res")
const CUTTINGS_MESH = preload("res://art/nursery/dormant_cuttings.res")
const DRIED_HERBS_MESH = preload("res://art/nursery/tied_healing_herbs.res")
var garden_water: ShaderMaterial
var creek_display: MeshInstance3D
var thaw_light: OmniLight3D
var healthy: Node3D
var dry: Node3D
var paint := {}
var art_rng := RandomNumberGenerator.new()

func _lighting_region() -> Node:
	var p := get_parent()
	return p.world.region if p and p.get("world") else null

func material_for(kind: String) -> StandardMaterial3D:
	if paint.has(kind): return paint[kind]
	var m := StandardMaterial3D.new()
	m.roughness = 0.9
	match kind:
		"copper":
			m.albedo_color = Color("#9f7753")
			m.albedo_texture = preload("res://art/forest_debris/mossy_stones_rock_moss_set_01_rough_1k.jpg")
			m.metallic = 0.45
			m.roughness = 0.56
			m.uv1_scale = Vector3(1.4,1.4,1.0)
		"soil":
			m = (super._palette(ROCK) as StandardMaterial3D).duplicate()
			m.albedo_color = Color("#48382e")
			m.uv1_scale = Vector3.ONE * 1.21
			m.roughness = 0.96
		"clay":
			m = (super._palette(STONE) as StandardMaterial3D).duplicate()
			m.albedo_color = Color("#a55b3a")
			m.uv1_scale = Vector3.ONE * 1.33
			m.normal_scale = 0.37
			m.roughness = 0.87
		"pane":
			m.albedo_texture = preload("res://art/pass/wooden_lantern_01_glass_diff_1k.png")
			# Frosted but not opaque. Side timber mullions articulate individual small panes.
			m.albedo_color = Color(0.49, 0.64, 0.68, 0.33)
			m.uv1_triplanar = true
			m.uv1_scale = Vector3.ONE * 0.48
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.48
			m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		"paper":
			m = (super._palette(SNOW) as StandardMaterial3D).duplicate()
			m.albedo_color = Color("#ded0a7")
			m.uv1_scale = Vector3.ONE * 1.71
		"ink":
			m.albedo_color = Color("#574137")
		"foliage":
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.roughness = 0.79
			m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	paint[kind] = m
	return m

func _palette(key: int) -> Material:
	return material_for("soil") if key % 10 == SOIL_ID else super._palette(key)

func create_art() -> void:
	style = "snow"
	art_rng.seed = 713229
	_frame_roof()
	_earth_and_plants()
	_herbs_on_the_rafters()
	_tank_and_rill()
	_shelter_light()
	bake()
	_furnish()

func _joiner(a: Vector3, b: Vector3, w: float, d: float, material: int, solid := false) -> void:
	var length := a.distance_to(b)
	var orient := Quaternion(Vector3.UP, (b-a).normalized()).get_euler()
	piece((a+b)*0.5, Vector3(w,length,d), material,solid,orient)

func _display(n: Node3D, id: String, mesh: Mesh, m: Material, at := Vector3.ZERO, distance := 44.0, shadows := false) -> MeshInstance3D:
	var mesh_node := MeshInstance3D.new()
	mesh_node.name = id
	mesh_node.position = at
	mesh_node.mesh = mesh
	mesh_node.material_override = m
	mesh_node.visibility_range_end = distance
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mesh_node)
	return mesh_node

func _quad_uv(s: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv_a := Vector2.ZERO, uv_b := Vector2.RIGHT, uv_c := Vector2.ONE, uv_d := Vector2.DOWN) -> void:
	var positions := [a,b,c,a,c,d]
	var uv := [uv_a,uv_b,uv_c,uv_a,uv_c,uv_d]
	for i in 6:
		s.set_uv(uv[i])
		s.add_vertex(positions[i])

func _strip(s: SurfaceTool, highs: Array[Vector3], lows: Array[Vector3]) -> void:
	for i in range(highs.size()-1):
		_quad_uv(s, lows[i], highs[i], highs[i+1], lows[i+1])

func _frame_roof() -> void:
	# Old cold-frame: uneven stone skirting, low shingled gable, cloudy panes above the windbreak.
	for side: float in [-1.0,1.0]:
		var x := side * WIDTH
		for k in 6:
			var z := FRONT_Z + (BACK_Z-FRONT_Z) * (k + .5) / 6.0
			var y := .24+art_rng.randf_range(-.044,.05)
			piece(Vector3(x,y,z),Vector3(.34,y*2.08,.56),STONE,true,Vector3(0,art_rng.randf_range(-.09,.09),0))
		for i in 4:
			var z := lerpf(FRONT_Z,BACK_Z,float(i)/3.0)
			_joiner(Vector3(x,.34,z),Vector3(x+side*.045,EAVE_Y,z),.17,.155,BEAM,i in [0,3])
		for y in [.49,.88,1.62,EAVE_Y]:
			piece(Vector3(x,y,(BACK_Z+FRONT_Z)*.5),Vector3(.196,.14,BACK_Z-FRONT_Z+.19),BEAM,y==.88)
		for i in 5:
			var z := lerpf(FRONT_Z+.10,BACK_Z-.10,i/4.0)
			_joiner(Vector3(x,.87,z),Vector3(x,2.24,z),.076,.071,WOOD)
		for z in [FRONT_Z,BACK_Z]:
			_joiner(Vector3(0,RIDGE_Y,z),Vector3(side*(WIDTH+.19),EAVE_Y-.04,z),.148,.165,BEAM)
		# Part of each roof slope is purposeful opaque shingles. Glass below the ridge makes a lit interior.
		for layer in 5:
			var x0 := lerpf(0.14,WIDTH+.16, (layer+.5)/5.0) * side
			var y := RIDGE_Y - absf(x0) * .46
			piece(Vector3(x0,y,3.37),Vector3(.431,.113,1.66),ROOF,false,Vector3(0,0,-side*.418))
			piece(Vector3(x0,y-.025,.76),Vector3(.427,.076,.57),ROOF,false,Vector3(0,0,-side*.418))
		for z in [1.32,1.96,2.52,3.02]:
			_joiner(Vector3(0,RIDGE_Y-.036,z),Vector3(side*(WIDTH+.02),EAVE_Y,z),.092,.108,WOOD)
		for t: float in [.36,.72,1.09,1.42]:
			var y := RIDGE_Y-t*.464
			_joiner(Vector3(side*t,y,1.03),Vector3(side*t,y,2.56),.083,.076,WOOD)
		for k in 5:
			var y := .58+float(k)*.29
			var x0 := side*(.94+.37)
			piece(Vector3(x0,y,FRONT_Z),Vector3(.68,.283,.13),WOOD,k<3,Vector3(0,0,art_rng.randf_range(-.035,.035)))
			piece(Vector3(side*.826,y,BACK_Z),Vector3(1.74,.277,.15),WOOD,true,Vector3(0,0,art_rng.randf_range(-.026,.026)))
		for k in 3:
			var sz := .14 + k*.054
			var z := 3.73-k*.76
			piece(Vector3(side*(WIDTH+.14),.12,z),Vector3(.35+sz,.23+sz,.36+sz),ROCK,false,Vector3(.12,k*.57,side*.13),3)
	_joiner(Vector3(0,RIDGE_Y,FRONT_Z-.27),Vector3(0,RIDGE_Y,BACK_Z+.17),.16,.19,BEAM)
	for x in [-.98,.98]:
		_joiner(Vector3(x,.04,FRONT_Z),Vector3(x,2.09,FRONT_Z),.145,.21,BEAM,true)
	_joiner(Vector3(-.99,2.11,FRONT_Z),Vector3(.99,2.11,FRONT_Z),.158,.213,BEAM,true)
	# Low, walkable threshold and a reasonably irregular approach rather than a second ground plane.
	for j in 10:
		var zz := FRONT_Z-.24-float(j/3)*.51
		var xx := (j%3-1)*.49+art_rng.randf_range(-.05,.05)
		piece(Vector3(xx,.023,zz),Vector3(.43,art_rng.randf_range(.04,.081),.41),STONE,false,Vector3(.018,art_rng.randf_range(-.18,.18),.02))
	_hand_cut_glass()
	_side_window_collisions()
	_roof_rime()
	_board_for_sign()

func _side_window_collisions() -> void:
	# Above the stone footings, the visible shutters and cloudy glass are physical.
	# Keep these panes out of the opaque shadow proxy used for the structural stone.
	var braces := StaticBody3D.new()
	braces.name = "GardenWindowFrames"
	braces.collision_mask = 0
	add_child(braces)
	for side: float in [-1,1]:
		var shape := BoxShape3D.new()
		shape.size = Vector3(.133,1.80,BACK_Z-FRONT_Z)
		var col := CollisionShape3D.new()
		col.shape=shape
		col.position=Vector3(side*WIDTH,1.34,(BACK_Z+FRONT_Z)*.50)
		braces.add_child(col)

func _hand_cut_glass() -> void:
	var geo := SurfaceTool.new()
	geo.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0,1.0]:
		var x := side*(WIDTH+.014)
		_quad_uv(geo,Vector3(x,.875,FRONT_Z),Vector3(x,2.23,FRONT_Z),Vector3(x,2.23,BACK_Z),Vector3(x,.875,BACK_Z))
		var a := Vector3(.068*side,RIDGE_Y-.045,1.04)
		var b := Vector3(side*(WIDTH+.035),EAVE_Y+.011,1.04)
		_quad_uv(geo,a,b,b+Vector3.BACK*1.50,a+Vector3.BACK*1.50)
	geo.generate_normals()
	_display(self,"RimedGlass",geo.commit(),material_for("pane"),Vector3.ZERO,47.0)

func _roof_rime() -> void:
	var geo := SurfaceTool.new()
	geo.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0,1.0]:
		for strip in 2:
			var z_base := 2.6 if strip==0 else .315
			var z_end := 4.07 if strip==0 else 1.07
			var hi: Array[Vector3] = []
			var lo: Array[Vector3] = []
			for i in 13:
				var x := i / 12.0 * (WIDTH+.14) + art_rng.randf_range(-.025,.025)
				var y := RIDGE_Y - maxf(x,0.0)*.47 + sin(x*8.6+side)*.016
				var u := Vector3(side*x,y+.128,z_base+art_rng.randf_range(-.065,.19))
				var v := Vector3(side*x,y+.114,z_end+art_rng.randf_range(-.063,.077))
				if side>0.0:
					hi.append(u)
					lo.append(v)
				else:
					hi.append(v)
					lo.append(u)
			_strip(geo,hi,lo)
	geo.generate_normals()
	var snow := (super._palette(SNOW) as StandardMaterial3D).duplicate() as StandardMaterial3D
	snow.cull_mode = BaseMaterial3D.CULL_DISABLED
	snow.albedo_color = Color("#d9e3e3")
	_display(self,"HandShapedRoofSnow",geo.commit(),snow,Vector3.ZERO,52.0)

func _board_for_sign() -> void:
	var sign_center := Vector3(0.0,2.345,FRONT_Z-.184)
	for k in 3:
		piece(sign_center+ Vector3(0,(k-1)*.097,.018),Vector3(1.79-(k-1)*.054,.103,.057),BEAM,false,Vector3(0,.01,k*.014))
	for side: float in [-1,1]:
		_joiner(sign_center+Vector3(side*.70,.15,.02),sign_center+Vector3(side*.78,.39,.042),.047,.044,IRON)
	var label := Label3D.new()
	label.text = "ЗИМНИЙ САД"
	label.font = preload("res://scripts/TravelMarks.gd").RUS
	label.font_size = 40
	label.pixel_size = .00365
	label.outline_size = 3
	label.modulate = Color("#e9d8ae")
	label.outline_modulate = Color("#36293d")
	label.no_depth_test = false
	label.position = sign_center+Vector3(0,.012,-.043)
	label.rotation.y = PI
	label.visibility_range_end = 17.0
	add_child(label)

func _lathed(profile: Array[Vector2], sections := 15) -> ArrayMesh:
	var s := SurfaceTool.new()
	s.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(profile.size()-1):
		for i in sections:
			var a := TAU*i/sections
			var b := TAU*(i+1)/sections
			var p := profile[k]
			var q := profile[k+1]
			var at := Vector3(cos(a),0,sin(a))
			var next := Vector3(cos(b),0,sin(b))
			_quad_uv(s, at*p.x+Vector3.UP*p.y, next*p.x+Vector3.UP*p.y, next*q.x+Vector3.UP*q.y, at*q.x+Vector3.UP*q.y)
	s.generate_normals()
	return s.commit()

func _earth_and_plants() -> void:
	# Two raised beds frame a genuinely traversable central aisle.
	for side: float in [-1.0,1.0]:
		var x := side*1.235
		for side_board in [-.354,.354]:
			piece(Vector3(x+side_board,.263,2.68),Vector3(.13,.5,2.05),WOOD,true,Vector3(0,side*.021,0))
			for z in [1.75,2.44,3.63]:
				piece(Vector3(x+side_board,.30,z),Vector3(.127,.63,.142),BEAM)
		for z in [1.69,3.68]:
			piece(Vector3(x,.27,z),Vector3(.66,.5,.122),WOOD,true)
		piece(Vector3(x,.38,2.69),Vector3(.69,.175,1.94),SOIL_ID)
		for i in 8:
			var z := 1.79+i*.262
			piece(Vector3(x+art_rng.randf_range(-.2,.19),.466,z),Vector3(.16,.057,.12),ROCK,false,Vector3(.04,i*.35,.05),3)
	# Distinct lip and wall thickness; open pots aren't solid cylinders.
	var urn := _lathed([Vector2(.147,.01),Vector2(.17,.032),Vector2(.206,.303),Vector2(.228,.322),Vector2(.222,.354),
		Vector2(.193,.351),Vector2(.172,.307),Vector2(.127,.041),Vector2(.02,.041)])
	var transforms: Array = []
	for i in 9:
		var x := -1.32 if i<5 else 1.23
		var z := 1.93+(i%5)*.352
		var rise := art_rng.randf_range(.33,.86)
		var p := Vector3(x+art_rng.randf_range(-.11,.16),.469,z)
		transforms.append(Transform3D(Basis.from_scale(Vector3.ONE*rise),p))
		piece(p+ Vector3.UP*rise*.274,Vector3(.32*rise,.032,.32*rise),SOIL_ID,false,Vector3.ZERO,1)
	_collection("WheelThrownPots",urn,transforms,material_for("clay"),32.0)
	# Veira's shipped fern cluster for morphology, plus original small cold-weather blossoms.
	healthy = Node3D.new()
	healthy.name = "RestoredSeedlings"
	add_child(healthy)
	dry = Node3D.new()
	dry.name = "WinterCuttings"
	add_child(dry)
	for variant in PocketFern.size():
		var plants: Array = []
		for i in 5:
			var pos := Vector3((1.25 if i%2==0 else -1.25)+art_rng.randf_range(-.11,.13),.454,1.81+variant*.14+i*.361)
			plants.append(Transform3D(Basis(Vector3.UP,art_rng.randf_range(0,TAU)).scaled_local(Vector3.ONE * art_rng.randf_range(.45,.65)),pos))
		var replants := _collection("LivingFerns%d" % variant,PocketFern[variant],plants,PocketFernMaterial,31.0)
		replants.reparent(healthy,false)
	_display(healthy,"SnowHellebores",BLOOM_MESH,material_for("foliage"),Vector3.ZERO,25.0)
	_display(dry,"DormantCuttings",CUTTINGS_MESH,material_for("foliage"),Vector3.ZERO,25.0)
	# Disused pots and weathered tool rack outside.
	var stored: Array = []
	for i in 3:
		stored.append(Transform3D(Basis(Vector3(0.12,0,1).normalized(),.17*i).scaled_local(Vector3.ONE*(.60+.13*i)),Vector3(-1.73-.215*i,.04,i*.42+.16)))
	_collection("DiscardedPots",urn,stored,material_for("clay"),32.0)
	for i in 3:
		var a := Vector3(-1.59-i*.12,.16,2.36+i*.31)
		var b := Vector3(-1.71,1.38,2.61+i*.25)
		_joiner(a,b,.042,.043,BEAM)
		_joiner(a+Vector3(0,.09,-.045),a+Vector3(0,.245,.031),.14,.03,IRON)

func _herbs_on_the_rafters() -> void:
	# Tied original stems in one already-baked mesh; ropes and coarse collars use the shared timber batch.
	for i in 6:
		var side := 1.0 if i%2==0 else -1.0
		var pivot := Vector3(side*lerpf(1.17,1.34,sin(i*3.4)*.5+.5),2.059,1.80+float(i/2)*.75)
		_joiner(pivot+Vector3.UP*.21,pivot-Vector3.UP*.035,.024,.021,LINEN)
		piece(pivot+Vector3.DOWN*.039,Vector3(.107,.084,.085),LINEN,false,Vector3(.15,i*.32,.24),1)
	_display(self,"TiedHealingHerbs",DRIED_HERBS_MESH,material_for("foliage"),Vector3.ZERO,28.0)

func _tank_and_rill() -> void:
	var at := Vector3(2.38,0,.26)
	for x: float in [-.39,.39]:
		for z: float in [-.32,.37]:
			_joiner(at+Vector3(x,.04,z),at+Vector3(x*.92,.63,z*.92),.165,.156,BEAM,true)
		_joiner(at+Vector3(x,.17,-.41),at+Vector3(x,.55,.44),.129,.09,BEAM)
	piece(at+Vector3.UP*.62,Vector3(1.03,.15,.99),WOOD,true)
	var profile: Array[Vector2] = [Vector2(.383,.64),Vector2(.444,.754),Vector2(.484,.91),
		Vector2(.489,1.10),Vector2(.481,1.25),Vector2(.446,1.439),Vector2(.425,1.585)]
	var barrel := _lathed(profile,18)
	_display(self,"CisternOakenStaves",barrel,super._palette(WOOD),at,52.0,false)
	var hoop := _lathed([Vector2(.978,0),Vector2(1.015,.008),Vector2(1.015,.048),Vector2(.979,.052)],18)
	var bands: Array = []
	for pair: Vector2 in [Vector2(.456,.786),Vector2(.488,1.077),Vector2(.446,1.424)]:
		bands.append(Transform3D(Basis.from_scale(Vector3(pair.x,1,pair.x)),at+Vector3.UP*pair.y))
	_collection("CisternHammeredBands",hoop,bands,material_for("copper"),42.0)
	piece(at+Vector3(0,1.589,0),Vector3(.874,.07,.874),WOOD,false,Vector3.ZERO,1)
	piece(at+Vector3(.04,1.643,.02),Vector3(.57,.076,.67),SNOW,false,Vector3(.03,0,.03),3)
	for i in 18:
		var angle := TAU*i/18.0
		var side := Vector3(cos(angle),0,sin(angle))
		for k in range(profile.size()-1):
			var a := at+side*(profile[k].x+.002)+Vector3.UP*profile[k].y
			var b := at+side*(profile[k+1].x+.002)+Vector3.UP*profile[k+1].y
			_joiner(a,b,.011,.010,BEAM)
	# Hollow forged neck, with visible wall thickness and an open throat, instead of a capped cylinder.
	var pipe := _lathed([Vector2(.109,-.145),Vector2(.115,-.09),Vector2(.091,-.058),Vector2(.09,.112),
		Vector2(.116,.157),Vector2(.121,.185),Vector2(.107,.197),Vector2(.077,.197),
		Vector2(.064,.154),Vector2(.060,-.092),Vector2(.026,-.148)],20)
	var spout := _display(self,"HollowCisternSpout",pipe,material_for("copper"),Vector3(2.38,1.145,-.321),38.0)
	spout.rotation.x=-PI*.5
	var trough := SurfaceTool.new()
	trough.begin(Mesh.PRIMITIVE_TRIANGLES)
	var water := SurfaceTool.new()
	water.begin(Mesh.PRIMITIVE_TRIANGLES)
	var left: Array[Vector3] = []
	var right: Array[Vector3] = []
	var dist: Array[float] = [0.0]
	var total := 0.0
	for i in RILL_RUN.size():
		var a: Vector3 = RILL_RUN[i]
		var s: Vector3 = RILL_RUN[mini(i+1,RILL_RUN.size()-1)] - RILL_RUN[maxi(i-1,0)]
		var normal := s.normalized().cross(Vector3.UP).normalized()
		left.append(a + normal*(.145+.015*sin(i*1.3)))
		right.append(a - normal*(.143+.016*cos(i*.9)))
		if i>0:
			total += a.distance_to(RILL_RUN[i-1])
			dist.append(total)
		if i%2==0:
			piece(a * Vector3(1,0,1)+Vector3.UP*(a.y*.5),Vector3(.18,a.y,.20),STONE,false,Vector3(0,i*.37,0))
	for i in range(RILL_RUN.size()-1):
		var a: Vector3 = RILL_RUN[i]
		var b: Vector3 = RILL_RUN[i+1]
		var delta := b-a
		var depth := Vector3.UP*.075
		var ia := float(dist[i])/total
		var ib := float(dist[i+1])/total
		_quad_uv(trough,left[i],right[i],right[i+1],left[i+1])
		var wet_y := Vector3.UP*.029
		_quad_uv(water,left[i].lerp(a,.15)+wet_y,right[i].lerp(a,.15)+wet_y,right[i+1].lerp(b,.15)+wet_y,left[i+1].lerp(b,.15)+wet_y,
			Vector2(0,ia),Vector2(1,ia),Vector2(1,ib),Vector2(0,ib))
		for bank in [left,right]:
			var p: Vector3 = bank[i]
			var q: Vector3 = bank[i+1]
			_joiner(p+depth*.64,q+depth*.64,.075,.105,WOOD)
		if i==0 or i==6:
			var bridge_start: Vector3 = a-delta.normalized()*.07
			_joiner(bridge_start+Vector3(0,-.055,-.32),bridge_start+Vector3(0,-.055,.33),.13,.205,BEAM)
	trough.generate_normals()
	water.generate_normals()
	_display(self,"SeamedRainChannel",trough.commit(),super._palette(WOOD),Vector3.ZERO,48.0)
	garden_water=ShaderMaterial.new()
	garden_water.shader=NurseryWater
	creek_display=_display(self,"IrrigationWater",water.commit(),garden_water,Vector3.ZERO,35.0)
	creek_display.hide()

func _shelter_light() -> void:
	_lamp(Vector3(-1.24,2.04,3.41),.72,false)
	thaw_light = OmniLight3D.new()
	thaw_light.name = "WinterGardenLantern"
	thaw_light.position = Vector3(-1.14,1.88,2.96)
	thaw_light.light_color = Color("#e9b38a")
	thaw_light.light_energy = .41
	thaw_light.omni_range = 4.66
	thaw_light.distance_fade_enabled = true
	thaw_light.distance_fade_begin = 9.0
	thaw_light.distance_fade_length = 4.0
	thaw_light.shadow_enabled = false
	thaw_light.light_bake_mode = Light3D.BAKE_DISABLED
	add_child(thaw_light)
