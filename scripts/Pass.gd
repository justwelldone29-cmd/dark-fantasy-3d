extends Node3D
const Spruce = preload("res://scripts/Spruce.gd")
var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var earth := ShaderMaterial.new()
var block := preload("res://art/pass/boulder_01.gltf").instantiate()
var rock: Mesh
var lanterns := []

func _ready() -> void:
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
		"grit":"forrest_ground_01_diffuse_1k","grit_normal":"forrest_ground_01_nor_gl_1k"}
	for key in maps: earth.set_shader_parameter(key,load("res://art/"+maps[key]+".jpg"))
	rock = block.find_children("*","MeshInstance3D",true,false)[0].mesh
	block.free()
	_terrain(-64,-96,128,144,.5,true)
	_terrain(-96,-160,192,64,1,false)
	_terrain(-96,48,192,48,1,false)
	for x in [-96,64]: _terrain(x,-96,32,144,1,false)
	_terrain(-400,-400,800,240,3.2,false)
	_terrain(-400,96,800,304,4,false)
	for x in [-400,96]: _terrain(x,-160,304,256,2,false)
	_ridge()
	_forest()
	_meadow()
	_ruin()
	if DisplayServer.get_name() == "headless": return
	var music := AudioStreamPlayer.new()
	music.stream = preload("res://art/vale.ogg")
	music.volume_db = -18
	add_child(music)
	music.play()

func trail(z: float) -> float:
	return 2.3*sin(z*.135)-z*.18

func altitude(x: float,z: float) -> float:
	var d := absf(x-trail(z))
	var p := Vector2(x,z)
	var n := noise.get_noise_2d(x,z)
	var slope := smoothstep(2,26,d)
	var noise2 := noise.get_noise_2d(x*4.8,z*4.8)
	var near := (-z*.066+sin(z*.19)*.36)+n*(.25+slope*10)
	near += (.27+slope*1.35)*noise2+noise.get_noise_2d(24*x,24*z)*.064
	near += smoothstep(4,38,d)*(7+9*n)+smoothstep(15,76,d)*15
	var base := p.distance_to(Vector2(17,-67))
	near = lerpf(near,6.1,1.0-smoothstep(18,29,base))
	var high := smoothstep(57,147,p.length())
	var crags := 15.0+(.72-absf(n))*42+noise2*3
	for peak in [Vector3(-100,88,-169),Vector3(-35,105,-206),Vector3(24,68,-178),Vector3(137,105,-179),Vector3(-153,126,-30),Vector3(147,92,55),Vector3(25,107,185),Vector3(-99,90,138)]:
		var dist := p.distance_to(Vector2(peak.x,peak.z))
		crags = maxf(crags,peak.y-dist*.91+13*n+4*noise2)
	return lerpf(near,crags,high)

func _terrain(x0: int,z0: int,w: int,h: int,step: float,solid: bool) -> void:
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

func _ridge() -> void:
	var gravel: Array[Transform3D] = []
	for i in 160:
		var z := rng.randf_range(-43,30)
		var x := trail(z)+rng.randf_range(-7,7)
		var size := rng.randf_range(.04,.31)
		if absf(x-trail(z)) < 1.35: size *= .31
		var point := Vector3(x,altitude(x,z)-size*.39,z)
		gravel.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(size,size*.64,size)),point))
	_batch(rock,gravel,24)
	var rock_shape := rock.create_convex_shape(true,true)
	for i in 58:
		var z := rng.randf_range(-76,43)
		var offset := rng.randf_range(3.2,38)
		var x := trail(z)+offset*(-1 if i%2 else 1)
		var scale_value := minf(offset*.46,rng.randf_range(1.0,9))
		if absf(x-17)<22 and z < -47: continue
		var crag := MeshInstance3D.new()
		crag.mesh = rock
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
		if absf(x-trail(z))<6 or Vector2(x-17,z+67).length()<23: continue
		if absf(x)<6 and z>0 and z<6: continue
		positions.append(Vector3(x,rng.randf_range(.46,1.46),z))
	for variant in 3:
		var near: Array[Transform3D] = []
		var far: Array[Transform3D] = []
		for i in range(variant,positions.size(),3):
			var p := positions[i]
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
			var transforms: Array[Transform3D] = []
			var mesh: Mesh = meshes[j].mesh
			var mat := mesh.surface_get_material(0) as StandardMaterial3D
			mat.albedo_color = Color(.83,.64,.41)
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mat.alpha_scissor_threshold = .43
			for i in (260 if small else 70):
				var z := rng.randf_range(-34,19)
				var x := trail(z)+rng.randf_range(1.35,12)*(-1 if i%2 else 1)
				if noise.get_noise_2d(5*x,5*z)<-.26: continue
				var scale_value := rng.randf_range(1.3,2.7)
				var point := Vector3(x,altitude(x,z)-.045,z)
				var b := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale_value)
				var box := mesh.get_aabb()
				transforms.append(Transform3D(b,point-b*Vector3(box.get_center().x,box.position.y,box.get_center().z)))
			_batch(mesh,transforms,37,false)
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
	for mesh in keep.find_children("*","MeshInstance3D",true,false): mesh.create_trimesh_collision()
	for p in [Vector2(2.42,-.8),Vector2(-1.9,-12),Vector2(8,-29)]:
		var stump := preload("res://art/pass/tree_stump_01.gltf").instantiate()
		stump.position = Vector3(p.x,altitude(p.x,p.y),p.y)
		add_child(stump)
		var lamp := preload("res://art/pass/wooden_lantern_01.gltf").instantiate()
		lamp.position = stump.position+Vector3.UP*.34
		lamp.rotation.y = -.42
		add_child(lamp)
		var flame := OmniLight3D.new()
		flame.light_color=Color("ff993e")
		flame.omni_range = 4.2
		flame.position = lamp.position+Vector3.UP*.23
		add_child(flame)
		lanterns.append(flame)

func _process(_dt: float) -> void:
	var t := Time.get_ticks_msec()*.001
	for light in lanterns: light.light_energy = 1.55 + sin(t*7)*.14 + sin(t*18)*.08
