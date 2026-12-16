extends Node3D
const Spruce = preload("res://scripts/Spruce.gd")
const Magic = preload("res://scripts/PassMagic.gd")
var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var earth := ShaderMaterial.new()
var rock: Mesh
var lanterns := []
var magic: Node3D
var court := Marker3D.new()
var guardian: CharacterBody3D
var region
var tiles := {}
const TOWN := Vector2(-8,102)
const WATCH := preload("res://scripts/Watch.gd")

func _ready() -> void:
	if OS.has_feature("mobile"):
		var viewport := get_viewport()
		viewport.scaling_3d_scale = minf(1.0,720.0 / maxf(1,viewport.get_window().size.y))
		$Sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		$Sun.directional_shadow_max_distance = 36.0
	rng.seed = 78242
	noise.seed = 905
	noise.frequency = .028
	noise.fractal_octaves = 5
	noise.fractal_gain = .54
	earth.shader = preload("res://shaders/ground.gdshader")
	var maps := {
		"powder":"pass/snow_02_diff_1k","powder_normal":"pass/snow_02_nor_gl_1k",
		"powder_rough":"pass/snow_02_rough_1k","powder_height":"pass/snow_02_disp_1k",
		"granite":"Rock058_1K-JPG_Color","rock_normal":"Rock058_1K-JPG_NormalGL",
		"grit":"pass/scree_diffuse","grit_normal":"pass/scree_nor_gl","grit_rough":"pass/scree_rough"}
	for key in maps: earth.set_shader_parameter(key,load("res://art/"+maps[key]+".jpg"))
	var block := preload("res://art/pass/crag.glb").instantiate()
	rock = block.find_children("*","MeshInstance3D",true,false)[0].mesh
	block.free()
	_terrain(-64,-96,128,144,.5,true)
	_terrain(-400,-400,800,240,3.2,false)
	_terrain(-128,-160,256,64,1,false)
	_terrain(-400,192,800,208,3.2,false)
	for x in [-400,128]: _terrain(x,-160,272,352,2,false)
	for col in range(-2,2):
		for row in range(-2,4):
			if col in [-1,0] and row<1: continue
			var key := Vector2i(col,row)
			var part := _terrain(col*64,row*48,64,48,1,false)
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			tiles[key] = part
	_ridge()
	_forest()
	_meadow()
	_ruin()
	magic = Magic.new()
	magic.name = "Magic"
	add_child(magic)
	guardian = preload("res://scripts/Malenia.gd").new()
	guardian.name = "Malenia"
	magic.add_child(guardian)
	guardian.setup(court,magic)
	region = WATCH.new()
	region.name = "SouthRoad"
	add_child(region)
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("Dummy"): return
	var music := AudioStreamPlayer.new()
	music.stream = preload("res://art/vale.ogg")
	music.volume_db = -18
	add_child(music)
	music.play()

func trail(z: float) -> float:
	# Match the bend in ground.gdshader to the axis of the gatehouse.
	var approach := 13.08-(z+51.65)*.255
	var old := lerpf(2.3*sin(z*.135)-z*.18,approach,smoothstep(35,51,-z))
	return lerpf(old,-8.,smoothstep(42,65,z))

func river(z: float) -> float:
	return 52.+7.*sin(z*.055)

func lake(x: float,z: float) -> float:
	return minf(Vector2((x-62)*.78,z-149).length()-14.,Vector2((x+68)*.83,z-68).length()-14.)

func road(x: float,z: float) -> float:
	return minf(absf(x-trail(z)),minf(absf(z-52.),absf(z-130.)))

func _border(x: float,z: float,n: float,detail: float,old: float) -> float:
	var outside := maxf(z-42.,absf(x)-58.)
	var hills := 2.+n*9.+detail*1.35+smoothstep(87.,150.,absf(x))*42.+smoothstep(155.,208.,z)*36.
	if z<32.: hills += smoothstep(32.,-82.,z)*14.
	var level := -2.8+clampf((z-48.)*.068,0.,5.8)
	var h := lerpf(level+.16*detail,hills,smoothstep(2.,21.,road(x,z)))
	var wall := (Vector2(x,z)-TOWN).abs()
	h = lerpf(-.4,h,smoothstep(31.,41.,maxf(wall.x,wall.y)))
	var coast := minf(lake(x,z),absf(x-river(z))-3.)
	if z>32.:
		var bed := lerpf(-5.4,maxf(h,-3.3),smoothstep(-2.,6.,coast))
		h = lerpf(h,bed,smoothstep(32.,47.,z))
	return lerpf(old,h,smoothstep(0.,14.,outside))

func altitude(x: float,z: float) -> float:
	var d := absf(x-trail(z))
	var p := Vector2(x,z)
	var n := noise.get_noise_2d(x,z)
	var slope := smoothstep(2,26,d)
	var noise2 := noise.get_noise_2d(x*4.8,z*4.8)
	var near := (-z*.066+sin(z*.19)*.36)+n*(.25+slope*10)
	near += (.27+slope*1.35)*noise2+noise.get_noise_2d(24*x,24*z)*.064
	near += smoothstep(4,38,d)*(7+9*n)+smoothstep(15,76,d)*15
	var high := smoothstep(57,147,p.length())
	if high == 0.0 and z > -26 and z<=42: return near
	var crags := 15.0+(.72-absf(n))*42+noise2*3
	for peak in [Vector3(-100,88,-169),Vector3(-35,105,-206),Vector3(24,68,-178),Vector3(137,105,-179),Vector3(-153,126,-30),Vector3(147,92,55),Vector3(25,107,185),Vector3(-99,90,138)]:
		var dist := p.distance_to(Vector2(peak.x,peak.z))
		crags = maxf(crags,peak.y-dist*.91+13*n+4*noise2)
	if z > -26 or z < -108 or absf(x-17) > 40:
		var old := lerpf(near,crags,high)
		if (z>42 or absf(x)>58) and absf(x)<150 and z<209 and z>=-96:
			return _border(x,z,n,noise2,old)
		return old
	var fort := (p-Vector2(17,-67)).rotated(-.25).abs()
	var earthwork := maxf(fort.x,fort.y)
	var yard := 6.1+.08*noise2+.15*n
	return lerpf(yard,lerpf(near,crags,high),smoothstep(21.5,31,earthwork))

func _terrain(x0: int,z0: int,w: int,h: int,step: float,solid: bool) -> MeshInstance3D:
	var nx := roundi(w/step)
	var nz := roundi(h/step)
	var vertices := PackedVector3Array()
	var faces := PackedInt32Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var heights := PackedFloat32Array()
	heights.resize((nz+3)*(nx+3))
	for iz in range(-1,nz+2):
		for ix in range(-1,nx+2):
			heights[(iz+1)*(nx+3)+ix+1] = altitude(x0+float(ix)*w/nx,z0+float(iz)*h/nz)
	for iz in nz+1:
		for ix in nx+1:
			var x := x0+float(ix)*w/nx
			var z := z0+float(iz)*h/nz
			var k := (iz+1)*(nx+3)+ix+1
			var normal := Vector3(heights[k-1]-heights[k+1],2*step,heights[k-nx-3]-heights[k+nx+3]).normalized()
			var tangent := Vector3.RIGHT.slide(normal).normalized()
			normals.append(normal)
			tangents.append_array(PackedFloat32Array([tangent.x,tangent.y,tangent.z,1.]))
			vertices.append(Vector3(x,heights[k],z))
			if ix<nx and iz<nz:
				var a := iz*(nx+1)+ix
				faces.append_array(PackedInt32Array([a,a+1,a+nx+1,a+1,a+nx+2,a+nx+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_INDEX] = faces
	var part := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	part.mesh = mesh
	part.material_override = earth
	add_child(part)
	if solid: part.create_trimesh_collision()
	else: part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	return part

func _ridge() -> void:
	var lithic := StandardMaterial3D.new()
	lithic.albedo_texture = preload("res://art/Rock058_1K-JPG_Color.jpg")
	lithic.normal_enabled = true
	lithic.normal_texture = preload("res://art/Rock058_1K-JPG_NormalGL.jpg")
	lithic.roughness_texture = preload("res://art/Rock058_1K-JPG_Roughness.jpg")
	lithic.uv1_triplanar = true
	lithic.uv1_world_triplanar = true
	lithic.uv1_scale = Vector3.ONE*.43
	lithic.albedo_color = Color(.58,.58,.57)
	rock.surface_set_material(0,lithic)
	var lods: Array[Mesh] = []
	for packed in [preload("res://art/pass/stone.glb"),preload("res://art/pass/ridge.glb")]:
		var source: Node = packed.instantiate()
		var shape_mesh: Mesh = source.find_children("*","MeshInstance3D",true,false)[0].mesh
		shape_mesh.surface_set_material(0,lithic)
		lods.append(shape_mesh)
		source.free()
	var gravel: Array[Transform3D] = []
	for i in 160:
		var z := rng.randf_range(-43,30)
		var x := trail(z)+rng.randf_range(-7,7)
		var size := rng.randf_range(.04,.31)
		if absf(x-trail(z)) < 1.35: size *= .31
		var point := Vector3(x,altitude(x,z)-size*.39,z)
		gravel.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(size,size*.64,size)),point))
	_batch(lods[0],gravel,38)
	for j in 160:
		var z := rng.randf_range(-18,10)
		var x := trail(z)+rng.randf_range(-2.2,2.2)
		var s := rng.randf_range(.045,.23)
		gravel.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(s,s*.52,s)),Vector3(x,altitude(x,z)-.03,z)))
	_batch(lods[0],gravel.slice(160),32)
	var rock_shape := rock.create_convex_shape(true,true)
	for i in 92:
		var z := rng.randf_range(-76,43)
		var offset := rng.randf_range(3.2,38)
		var x := trail(z)+offset*(-1 if i%2 else 1)
		var scale_value := minf(offset*.46,rng.randf_range(1.0,9))
		if absf(x-17)<22 and z < -47: continue
		var crag := MeshInstance3D.new()
		crag.mesh = rock if Vector2(x,z).length() < 15 else lods[1]
		crag.rotation = Vector3(rng.randf_range(-.5,.4),rng.randf()*TAU,rng.randf_range(-.5,.4))
		crag.scale = Vector3(scale_value,scale_value*rng.randf_range(.7,1.64),scale_value)
		crag.position = Vector3(x,altitude(x,z)-scale_value*.27,z)
		crag.visibility_range_end = 118
		add_child(crag)
		if scale_value>.7:
			var body := StaticBody3D.new()
			var collision := CollisionShape3D.new()
			collision.shape = rock_shape
			body.add_child(collision)
			crag.add_child(body)

func _forest() -> void:
	var positions: Array[Vector3] = [Vector3(-5.4,1.05,-2.5),Vector3(7,.98,-6),Vector3(-5.4,.85,-9),Vector3(-3.1,.94,-13)]
	for i in 510:
		var z := rng.randf_range(-126,87)
		var x := rng.randf_range(-91,91)
		if absf(x-trail(z))<6 or Vector2(x-17,z+67).length()<28: continue
		if absf(x)<6 and z>0 and z<6: continue
		positions.append(Vector3(x,rng.randf_range(.46,1.46),z))
	for variant in 3:
		var near: Array[Transform3D] = []
		var far: Array[Transform3D] = []
		for i in range(variant,positions.size(),3):
			var p := positions[i]
			if absf(p.x)>=64 or p.z>=48: continue
			var pos := Vector3(p.x,altitude(p.x,p.z),p.z)
			var xf := Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*p.y),pos)
			if pos.length()<42: near.append(xf)
			else: far.append(xf)
			if absf(pos.x)<64 and pos.z>-92 and pos.z<47:
				var trunk := StaticBody3D.new()
				trunk.position = pos+Vector3.UP*2
				var shape := CollisionShape3D.new()
				shape.shape = CylinderShape3D.new()
				shape.shape.radius = p.y*.2
				shape.shape.height = 6
				trunk.add_child(shape)
				add_child(trunk)
		_batch(Spruce.generate(variant,false),near,118)
		_batch(Spruce.generate(variant,true),far,185,false)

func _meadow() -> void:
	for filename in ["grass_medium_01","shrub_03"]:
		var source := load("res://art/pass/"+filename+".gltf").instantiate() as Node3D
		var meshes := source.find_children("*","MeshInstance3D",true,false)
		var small: bool = filename=="grass_medium_01"
		for j in 3:
			var strips := {}
			var mesh: Mesh = meshes[j].mesh
			var mat := mesh.surface_get_material(0) as StandardMaterial3D
			mat.albedo_color = Color(.88,.77,.53)
			mat.backlight_enabled = true
			mat.backlight = Color(.23,.18,.12)
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mat.alpha_scissor_threshold = .26
			for i in (175 if small else 48):
				var z := rng.randf_range(-34,19)
				var x := trail(z)+rng.randf_range(1.35,12)*(-1 if i%2 else 1)
				if noise.get_noise_2d(5*x,5*z)<-.26: continue
				var scale_value := rng.randf_range(1.3,2.7) if small else rng.randf_range(.85,1.56)
				var point := Vector3(x,altitude(x,z)-.045,z)
				var b := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_value)
				var box := mesh.get_aabb()
				var strip := floori(z/9.0)
				if not strips.has(strip):
					var batch: Array[Transform3D] = []
					strips[strip] = batch
				strips[strip].append(Transform3D(b,point-b*Vector3(box.get_center().x,box.position.y,box.get_center().z)))
			for strip in strips:
				_batch(mesh,strips[strip],19 if small else 28,false)
		source.free()

func _batch(mesh: Mesh, transforms: Array[Transform3D], limit: float, shadow := true) -> void:
	var node := MultiMeshInstance3D.new()
	var batches := MultiMesh.new()
	batches.transform_format = MultiMesh.TRANSFORM_3D
	batches.mesh = mesh
	batches.instance_count = transforms.size()
	for i in transforms.size(): batches.set_instance_transform(i,transforms[i])
	node.multimesh = batches
	node.visibility_range_end = limit
	if not shadow: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func _ruin() -> void:
	var keep := preload("res://art/pass/castle.gltf").instantiate()
	keep.position = Vector3(17,5.88,-67)
	keep.rotation.y = -.25
	keep.scale *= .72
	add_child(keep)
	for mesh in keep.find_children("*","MeshInstance3D",true,false):
		if mesh.name=="modular_fort_01_tower_round_005":
			# Preserve the exact footprint as a spawn marker, not a blocking body.
			court.name = "WitchCourt"
			add_child(court)
			court.global_transform = mesh.global_transform.orthonormalized()
			court.position.y = altitude(court.position.x,court.position.z)
			mesh.free()
			continue
		mesh.create_trimesh_collision()
		for surface in mesh.mesh.get_surface_count():
			mesh.mesh.surface_get_material(surface).albedo_color = Color(.55,.53,.49)
	for p in [Vector2(2.42,-.8),Vector2(-1.9,-12),Vector2(8,-29),
			Vector2(10.2,-50.5),Vector2(15,-49.3),Vector2(21,-64)]:
		var stump := preload("res://art/pass/tree_stump_01.gltf").instantiate()
		stump.position = Vector3(p.x,altitude(p.x,p.y),p.y)
		add_child(stump)
		var post := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = CylinderShape3D.new()
		shape.shape.radius = .27
		shape.shape.height = .79
		shape.position.y = .36
		post.add_child(shape)
		stump.add_child(post)
		var lamp := preload("res://art/pass/wooden_lantern_01.gltf").instantiate()
		lamp.position = stump.position+Vector3.UP*.34
		lamp.rotation.y = -.42
		add_child(lamp)
		for glass in lamp.find_children("*","MeshInstance3D",true,false):
			for i in glass.mesh.get_surface_count():
				var pane: StandardMaterial3D = glass.mesh.surface_get_material(i)
				if "glass" in pane.resource_name.to_lower():
					pane.emission_enabled = true
					pane.emission = Color(1,.48,.12)
					pane.emission_energy_multiplier = 2.5
		var flame := OmniLight3D.new()
		flame.light_color=Color("ff993e")
		flame.omni_range = 4.2
		flame.position = lamp.position+Vector3.UP*.23
		add_child(flame)
		lanterns.append(flame)

func _process(_dt: float) -> void:
	var t := Time.get_ticks_msec()*.001
	for light in lanterns: light.light_energy = 1.55 + sin(t*7)*.14 + sin(t*18)*.08
