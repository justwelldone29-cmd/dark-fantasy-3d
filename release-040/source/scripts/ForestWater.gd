extends "res://scripts/ForestWaterBase.gd"
## Willow Cascade polish; the existing channel mesh, banks, collisions and routes
## are built by the unchanged base. Only the local render-only spray is added.

const SPRAY_SHADER: Shader = preload("res://shaders/willow_spray.gdshader")
const FERN_GROUPS := [
	[Vector2(-1.1,236.3), .85, 5], [Vector2(-10.2,245.4), 1.17, 5], [Vector2(-1.15,246.85), 1.16, 5],
	[Vector2(-11.1,253.4), .89, 4],
	[Vector2(10.65,233.85), .72, 5], [Vector2(13.75,234.39), .96, 5],
	[Vector2(12.,240.85), .92, 4], [Vector2(16.0,242.05), .81, 4],
	[Vector2(19.2,237.6), .70, 4], [Vector2(22.7,247.0), .71, 4],
]
const SPRAY_X: PackedFloat32Array = [15.84,16.91,18.42,19.1,20.18,20.97,22.26,23.38]
var spray_mat: ShaderMaterial
var spray_sun: DirectionalLight3D
var spray_tick: float = 0.0

func build(world: Node3D) -> void:
	if built:
		return
	super.build(world)
	spray_sun = world.get_node_or_null("Sun")
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = SPRAY_X.size() * 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 69291
	for i in batch.instance_count:
		var x := SPRAY_X[i / 3] + rng.randf_range(-.23,.16)
		var water := section(x)
		var q := Vector3(x, water.w+.12+rng.randf_range(.0,.25), water.y+water.z*rng.randf_range(-.68,.68)) - ANCHOR
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY,q))
		batch.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf_range(.71,1.68),rng.randf_range(.59,1.)))
	var spray := MultiMeshInstance3D.new()
	spray.name = "WillowSpray"
	spray.multimesh = batch
	spray.custom_aabb = AABB(Vector3(-10.,-1.,-7.),Vector3(25.,15.,17.))
	spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spray.visibility_range_end = 44.
	spray_mat = ShaderMaterial.new()
	spray_mat.shader = SPRAY_SHADER
	spray.material_override = spray_mat
	add_child(spray)
	_dress_willow_banks(world)

func _dress_willow_banks(world: Node3D) -> void:
	# Hand-authored patches let the water and worn path breathe. Small third
	# and fourth meshes fill clumps; larger scan variants are focal fronds.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7130345
	var placement: Array = [[],[],[],[]]
	var colors: Array = [[],[],[],[]]
	for i in FERN_GROUPS.size():
		var bed: Array = FERN_GROUPS[i]
		var center: Vector2 = bed[0]
		for j in range(int(bed[2])):
			var variant := posmod(i, 2) if j==0 else (2+(j+i)%2)
			var theta := rng.randf()*TAU
			var radius := 0.0 if j==0 else rng.randf_range(.60,1.31)
			var q := center + radius*Vector2(cos(theta),sin(theta))
			if world.highland.trail_gap(q.x,q.y)<3.05:
				continue
			if q.x>=9.72 and q.x<=24.02:
				var wetted: Vector4 = section(q.x)
				if absf(q.y-wetted.y)<wetted.z+.35:
					continue
			var local_y: float = world.surface_height(q.x,q.y)
			var ground_x: float = world.surface_height(q.x+.34,q.y)-world.surface_height(q.x-.34,q.y)
			var ground_z: float = world.surface_height(q.x,q.y+.34)-world.surface_height(q.x,q.y-.34)
			if Vector2(ground_x,ground_z).length()>.65:
				continue
			var s := float(bed[1]) * (rng.randf_range(1.40,1.77) if j==0 else rng.randf_range(1.05,1.63))
			var basis := Basis(Vector3.UP,theta).scaled(Vector3(s,s*rng.randf_range(.89,1.11),s))
			placement[variant].append(Transform3D(basis,Vector3(q.x,local_y+.015,q.y)-ANCHOR))
			var green := rng.randf_range(.76,1.0)
			colors[variant].append(Color(.45+green*.55,green,.57+green*.43,1.0))
	for k in placement.size():
		if placement[k].is_empty():
			continue
		var art := ResourceLoader.load("res://art/willow/fern_%d.res"%k) as Mesh
		if art==null:
			continue
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = true
		multi.mesh = art
		multi.instance_count = placement[k].size()
		for q in multi.instance_count:
			multi.set_instance_transform(q,placement[k][q])
			multi.set_instance_color(q,colors[k][q])
		var copse := MultiMeshInstance3D.new()
		copse.name = "WillowFernBank%d"%k
		copse.multimesh = multi
		copse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		copse.visibility_range_end = 43.0 if k<2 else 35.0
		add_child(copse)

func _process(delta: float) -> void:
	if not spray_mat or not is_visible_in_tree():
		return
	spray_tick -= delta
	if spray_tick > 0.0:
		return
	spray_tick = .18
	var lumen := 1.0 if not is_instance_valid(spray_sun) else clampf((spray_sun.light_energy-.12)/.65,0.,1.)
	var color := Color("#82959f").lerp(Color("#dbe5d5"),lumen)
	color.a = lerpf(.15,.55,lumen)
	spray_mat.set_shader_parameter("mist_tint",color)
