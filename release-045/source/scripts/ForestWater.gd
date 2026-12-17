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

# Original pool geometry and render material are left alone. ForestWaterBase.build()
# calls these two hooks before baking: neither hook registers physics.
const BANK_ART := "res://art/willow_bank/"
const FOREST_DEBRIS := preload("res://scripts/ForestDebris.gd")
# [cross-section x, signed distance beyond the wet channel, yaw, width, relief, length, scan]
# A broad south shoal and a broken north rim, not mirroring stones on either shore.
const WILLOW_STONES := [
	[10.31,-.34, -1.02, .44,.41,.69, 2],
	[10.66, .72,  1.59, .66,.56,.58, 0],
	[11.15,-.79,  .28, .71,.57,.53, 1],
	[11.77,-.32,  1.26, .36,.27,.54, 2],
	[12.64,-.26, -.28, .64,.43,.98, 1],
	[13.01,-.36,  1.05, .29,.25,.49, 0],
	[13.62, .32, -.60, .40,.28,.54, 2],
	[14.03, .61,  1.62, .85,.66,.82, 0],
	[14.89, .80,  1.31, .62,.46,.91, 2],
	[15.88,-.36,  0.62, .87,.61,1.12,1],
	[16.48,-.52, -.29, .72,.48,.84, 0],
	[16.74, .41,  1.22, .39,.34,.65, 2],
	[17.61,-1.03, 1.28, .63,.49,.98, 0],
]
const WILLOW_TALUS := [
	[Vector2(10.43,234.74), .71, .31, -.33, 6],
	[Vector2(12.37,234.86), 1.21, .29, .10, 9],
	[Vector2(13.71,240.55), 1.03, .38, .77, 7],
	[Vector2(14.98,241.11), .93, .23, .95, 6],
	[Vector2(15.97,236.39), .82, .27, .79, 5],
	[Vector2(18.72,238.50), .58, .34, 1.07, 4],
]
const WILLOW_ROOTS := [
	[Vector2(10.65,233.85), .88, -.16, 0],
	[Vector2(13.71,234.01), .88,  .81, 1],
	[Vector2(12.41,241.63), 1.14, -.96, 0],
	[Vector2(15.76,234.70), .92,  .50, 1],
	[Vector2(17.02,237.18), 1.10,  .92, 0],
	[Vector2(15.18,244.18), .99, -.46, 1],
]

func _build_banks(world: Node3D) -> void:
	var rims: Array = [[],[],[]]
	var screes: Array = [[],[],[]]
	var seed_rng:=RandomNumberGenerator.new()
	seed_rng.seed=174306
	for item: Array in WILLOW_STONES:
		var x: float = item[0]
		var cross: Vector4 = section(x)
		var offset: float = item[1]
		var q:=Vector2(x,cross.y+signf(offset)*(cross.z+absf(offset)))
		var scale_:=Vector3(item[3],item[4],item[5])
		var scene_xform:=_bank_transform(world,q,item[2],scale_,.21 if x<16.75 else .89,(.11 if x<16.75 else .24)*scale_.y)
		var tone:=Color(.83,.88,.84).lerp(Color.WHITE,seed_rng.randf_range(.10,.57))
		if x>16.75:
			tone=Color(.60,.68,.71)
		rims[int(item[6])].append([scene_xform,tone])
	# Smaller scree lenses are deliberately elongated along the old stream.
	for i: int in WILLOW_TALUS.size():
		var bed: Array=WILLOW_TALUS[i]
		var mid: Vector2=bed[0]
		var length_axis:=Vector2(cos(bed[3]),sin(bed[3]))
		var width_axis:=Vector2(-length_axis.y,length_axis.x)
		for j: int in int(bed[4]):
			var q: Vector2 = mid+length_axis*(seed_rng.randf_range(-1.,1.)*float(bed[1]))+width_axis*(seed_rng.randf_range(-1.,1.)*float(bed[2]))
			var cell:=section(q.x)
			if absf(q.y-cell.y)<cell.z+.12 or world.highland.trail_gap(q.x,q.y)<3.15:
				continue
			var s:=seed_rng.randf_range(.105,.32)*(1.26 if j==0 else .94)
			var pose:=_bank_transform(world,q,float(bed[3])+seed_rng.randf_range(-.62,.75),Vector3(s,s*seed_rng.randf_range(.58,.98),s*1.14),.78,.035)
			screes[(i+j)%3].append([pose,Color(.75,.80,.77).lerp(Color(.98,.94,.87),seed_rng.randf())])
	for n: int in 3:
		var mesh: Mesh = FOREST_DEBRIS.mossy_stone(n)
		var mat: StandardMaterial3D = mesh.surface_get_material(0).duplicate() as StandardMaterial3D
		mat.vertex_color_use_as_albedo = true
		_bank_batch("WillowWornStone%d"%n,mesh,rims[n],57.0,true,mat)
		_bank_batch("WillowTalus%d"%n,mesh,screes[n],27.5,false,mat)

	var roots: Array = [[],[]]
	for item: Array in WILLOW_ROOTS:
		var q: Vector2=item[0]
		if world.highland.trail_gap(q.x,q.y)<3.15:
			continue
		var sz: float=item[1]
		var pose:=_bank_transform(world,q,item[2],Vector3(sz,.92*sz,sz),.94,.035)
		roots[int(item[3])].append([pose,Color.WHITE])
	for k: int in 2:
		var mesh:=load(BANK_ART+("roots_a.res" if k==0 else "roots_b.res")) as Mesh
		_bank_batch("WillowPineRoots%d"%k,mesh,roots[k],31.0,false)
	var stump:=load(BANK_ART+"stump.res") as Mesh
	var cut := [
		[_bank_transform(world,Vector2(10.07,233.11),.82,Vector3(.96,.88,.98),.47,.07),Color.WHITE],
		[_bank_transform(world,Vector2(13.22,242.66),-1.42,Vector3(.63,.75,.66),.34,.08),Color.WHITE],
	]
	_bank_batch("WillowRottenStump",stump,cut,38.0,true)

func _rock_shelves(_world: Node3D) -> void:
	var outcrop:=MeshInstance3D.new()
	outcrop.name = "WillowFracturedBedrock"
	outcrop.mesh=load(BANK_ART+"bedrock.res") as Mesh
	outcrop.visibility_range_end=99.0
	# Permanently fixed to the hillside; the existing ground still owns the
	# slope shadow at a distance, and the relief keeps its own normal map.
	outcrop.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outcrop)

func _bank_transform(world: Node3D,q: Vector2,yaw:float,dimensions:Vector3,follow:float,sink:float)->Transform3D:
	var step:=.24
	var gx:float=(world.surface_height(q.x+step,q.y)-world.surface_height(q.x-step,q.y))/(2.0*step)
	var gz:float=(world.surface_height(q.x,q.y+step)-world.surface_height(q.x,q.y-step))/(2.0*step)
	var up:=Vector3.UP.lerp(Vector3(-gx,1.0,-gz).normalized(),follow).normalized()
	var rough_front:=Vector3(sin(yaw),0.,cos(yaw))
	var right:=up.cross(rough_front).normalized()
	var forward:=right.cross(up)
	var b:=Basis(right,up,forward).scaled_local(dimensions)
	return Transform3D(b,Vector3(q.x,world.surface_height(q.x,q.y)-sink,q.y)-ANCHOR)

func _bank_batch(label:String, art:Mesh,entries:Array,detail_radius:float,shadows:bool,mat:Material=null)->void:
	if art==null or entries.is_empty():
		return
	var multi:=MultiMesh.new()
	multi.transform_format=MultiMesh.TRANSFORM_3D
	multi.use_colors=mat!=null
	multi.mesh=art
	multi.instance_count=entries.size()
	for i: int in entries.size():
		multi.set_instance_transform(i,entries[i][0])
		if mat!=null:
			multi.set_instance_color(i,entries[i][1])
	var instance:=MultiMeshInstance3D.new()
	instance.name=label
	instance.multimesh=multi
	instance.material_override=mat
	instance.visibility_range_end=detail_radius
	instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
