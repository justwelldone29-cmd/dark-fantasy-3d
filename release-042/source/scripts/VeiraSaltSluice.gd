extends "res://scripts/Masonry.gd"
## An old salt-workers' crossover with no profile changes or teleport.
const SITE := "salt"
const SHUTTER_AUDIO: AudioStreamWAV = preload("res://art/salt/sluice_grate.res")
const FONT = preload("res://art/fonts/Alegreya.ttf")
const SALT_NOR = preload("res://art/forest_debris/mossy_stones_rock_moss_set_01_nor_gl_1k.jpg")
const SALT_TEX = preload("res://art/Rock058_1K-JPG_Color.jpg")
const WOOD_TEX = preload("res://art/watch/bridge_wood_01.png")
var catacombs: Node3D
var gallery_route: PackedVector3Array = []
var room_width: Array[float] = []
var gate: Node3D
var gate_grate: AnimatableBody3D
var gate_collision: CollisionShape3D
var lever: Node3D
var latch_audio: AudioStreamPlayer3D
var gate_open := false
var gate_up := false
var rng := RandomNumberGenerator.new()
var salt_rock: StandardMaterial3D
var salt_floor: StandardMaterial3D
var pale: StandardMaterial3D
var iron: StandardMaterial3D
var copper: StandardMaterial3D
var old_ink: StandardMaterial3D
var water: StandardMaterial3D
var actions: Dictionary = {}
var entrance_faces: Array[Vector3] = []
var gate_point: Vector3
var gate_motion: Vector3
var gate_halfwidth: float

func install(owner: Node3D, shift: Vector3, doors: Array[Dictionary]) -> void:
	catacombs = owner
	name = "SaltSluice"
	rng.seed = 702467
	_materials()
	var control: Array[Vector3] = [
		doors[0].before-Vector3.UP*.009, doors[0].after,
		shift+Vector3(3.52,-1.47,15.49), shift+Vector3(7.20,-2.05,16.21),
		shift+Vector3(10.48,-2.28,18.23), shift+Vector3(12.29,-2.07,21.32),
		doors[1].after, doors[1].before-Vector3.UP*.009,
	]
	_excavate(control)
	for i in 2:
		_threshold(doors[i],i)
	_stones_and_ties()
	_inspection()
	_build_gate()
	_dispatch_room()
	bake()
	set_process(false)

func _materials() -> void:
	salt_rock = materials[ROCK].duplicate() as StandardMaterial3D
	salt_rock.albedo_color = Color("#898278")
	salt_rock.roughness = 0.95
	salt_rock.cull_mode = BaseMaterial3D.CULL_DISABLED
	salt_floor = salt_rock.duplicate() as StandardMaterial3D
	salt_floor.albedo_color = Color("#777266")
	salt_floor.uv1_scale = Vector3.ONE*.65
	pale = StandardMaterial3D.new()
	pale.albedo_texture = SALT_TEX
	pale.normal_enabled = true
	pale.normal_texture = SALT_NOR
	pale.albedo_color = Color("#c7bca9")
	pale.uv1_triplanar = true
	pale.uv1_scale = Vector3.ONE*1.25
	pale.roughness = 0.76
	iron = materials[IRON].duplicate() as StandardMaterial3D
	iron.albedo_color = Color("#6a5a4d")
	iron.roughness = .89
	iron.metallic = .44
	copper = iron.duplicate() as StandardMaterial3D
	copper.albedo_color = Color("#be9b6b")
	copper.roughness = .53
	copper.metallic = .41
	old_ink = StandardMaterial3D.new()
	old_ink.albedo_texture = WOOD_TEX
	old_ink.albedo_color = Color("#c4a785")
	old_ink.uv1_triplanar = true
	old_ink.uv1_scale = Vector3.ONE*2.7
	old_ink.roughness = 1.0
	water = StandardMaterial3D.new()
	water.albedo_color = Color("#48453e")
	water.normal_enabled = true
	water.normal_texture = preload("res://art/pass/snow_02_nor_gl_1k.jpg")
	water.normal_scale = .22
	water.uv1_triplanar = true
	water.uv1_scale = Vector3.ONE*.98
	water.metallic = .30
	water.roughness = .27
	water.cull_mode = BaseMaterial3D.CULL_DISABLED

func _excavate(control: Array[Vector3]) -> void:
	for j in range(control.size()-1):
		var a := control[maxi(0,j-1)]
		var b := control[j]
		var c := control[j+1]
		var d := control[mini(control.size()-1,j+2)]
		var count := ceili(b.distance_to(c)/.58)
		for k in count:
			gallery_route.append(b.cubic_interpolate(c,a,d,float(k)/count))
	gallery_route.append(control.back())
	var floor_tool := SurfaceTool.new()
	var wall_tool := SurfaceTool.new()
	floor_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	wall_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev_floor: Array[Vector3] = []
	var prev_shell: Array[Vector3] = []
	var steps := gallery_route.size()
	for j in steps:
		var p := gallery_route[j]
		var tangent := _tangent(j)
		var across := Vector3(tangent.z,0,-tangent.x)
		var t := float(j)/(steps-1)
		var width := 1.43+0.12*sin(t*PI)+1.62*exp(-pow((t-.495)*8.7,2.0))+0.07*cos(j*.33)
		room_width.append(width)
		var height := 3.07+.45*width+.20*sin(j*.47)
		var ground: Array[Vector3] = []
		var shell: Array[Vector3] = []
		var step_count := 10
		for i in range(step_count+1):
			var frac := float(i)/step_count
			var x := 2.0*frac-1.0
			var wiggle := sin(j*.55+i*1.58)*.083
			ground.append(p+across*x*width+Vector3.UP*wiggle*absf(x))
			if i in [0,step_count]:
				shell.append(ground[i])
			else:
				var a := (1.0-frac)*PI
				var jag := sin(j*1.41+i*.87)*.16+sin(j*.51-i*.97)*.12
				shell.append(p+across*cos(a)*(width+jag)+Vector3.UP*(sin(a)*height+jag*.72))
		if j>0:
			for i in step_count:
				_surface_face(floor_tool,prev_floor[i],prev_floor[i+1],ground[i+1],ground[i])
				# The edge rings overlap the parent corridor for a smooth,
				# physical connection. Add a short recess to each side by
				# starting the new roof a fraction ahead of the inner floor.
				if j==1 or j==steps-1: continue
				_surface_face(wall_tool,prev_shell[i+1],prev_shell[i],shell[i],shell[i+1])
		prev_floor = ground
		prev_shell = shell
	_body_mesh(floor_tool,"SluiceFloor",salt_floor)
	_body_mesh(wall_tool,"SluiceRoughShell",salt_rock)

func _surface_face(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	for v in [a,b,c,a,c,d]:
		st.add_vertex(v)

func _body_mesh(st: SurfaceTool,id: String,mat: Material) -> void:
	st.generate_normals()
	var form := st.commit()
	var mesh := _display(self,form,Vector3.ZERO,mat)
	mesh.name = id
	var col := CollisionShape3D.new()
	var shape := form.create_trimesh_shape()
	shape.backface_collision = true
	col.shape = shape
	body.add_child(col)

func _display(parent: Node3D,form: Mesh,at: Vector3,mat: Material = null) -> MeshInstance3D:
	var display := MeshInstance3D.new()
	display.mesh = form
	display.position = at
	display.material_override = mat
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(display)
	return display

func _tangent(j: int) -> Vector3:
	var d := gallery_route[mini(j+1,gallery_route.size()-1)]-gallery_route[maxi(j-1,0)]
	return Vector3(d.x,0,d.z).normalized()

func _idx(t: float) -> int:
	return clampi(roundi(t*(gallery_route.size()-1)),0,gallery_route.size()-1)

func _basis_at(i: int) -> Basis:
	var tangent := _tangent(i)
	return Basis(Vector3.UP,atan2(tangent.x,tangent.z))

func _threshold(door: Dictionary, side: int) -> void:
	var heel: Vector3 = door.heel
	var normal: Vector3 = door.normal
	entrance_faces.append(heel)
	var front := heel + normal*.41
	var orient := Basis(Vector3.UP,atan2(normal.x,normal.z))
	var yaw := orient.get_euler().y
	for i: int in [-1,1]:
		var edge := front+orient*Vector3(i*1.29,.02,.08)
		piece(edge+Vector3.UP*.17,Vector3(.58,.36,.83),ROCK,true,Vector3(.10,.09*i+yaw,.07*i),3)
		for layer in 4:
			var size := Vector3(.43+.044*cos(i+layer),.58,.72-.025*layer)
			piece(edge+Vector3(i*.019*layer,.48+.49*layer,.02*cos(layer)),size,STONE,true,Vector3(0,yaw+.035*sin(layer),.025*i))
		piece(edge+Vector3.UP*2.29,Vector3(.63,.24,.89),STONE,false,Vector3(.02,yaw+.032,0))
		var splinter := edge + orient*Vector3(i*.31,.46,.32)
		piece(splinter,Vector3(.69,.86,.54),ROCK,false,Vector3(.12,yaw+i*.38,.10*i),3)
	piece(front+Vector3.UP*2.61,Vector3(3.15,.42,.71),BEAM,true,Vector3(0,yaw,.016))
	piece(front+Vector3.UP*2.86,Vector3(3.62,.50,.92),ROCK,false,Vector3(-.055,yaw+.11,.029),3)
	for j in 3:
		var q := front + normal*(.44*float(j)-.37)
		piece(q+Vector3.UP*.037,Vector3(2.33-.061*j,.12,.52),STONE,false,Vector3(0,yaw+.023*cos(j),0))
	# Both doorway lights are the original torch material and participate in
	# VaultLights' five-nearest budget, not an emissive cave ambient source.
	var wall: Vector3 = front + orient*Vector3(-1.06,1.35,.41)
	catacombs.torch(wall,5.95 if side==0 else 6.35)

func _stones_and_ties() -> void:
	var course := SurfaceTool.new()
	var facets := SurfaceTool.new()
	course.begin(Mesh.PRIMITIVE_TRIANGLES)
	facets.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(5,gallery_route.size()-5):
		if i%2==0:
			var p := gallery_route[i]+Vector3.UP*.045
			var b := _basis_at(i)
			var yaw := b.get_euler().y
			if i<_idx(.56) or i>_idx(.83):
				piece(p,Vector3(1.21,.13,.17),WOOD,false,Vector3(.053*sin(i),yaw+.088*sin(i*1.42),.039*cos(i)))
			if i > _idx(.42) and i < _idx(.63):
				var side := p+b*Vector3(1.31,0,0)
				var nxt := gallery_route[i+1]+_basis_at(i+1)*Vector3(1.31,.045,0)
				_surface_face(course,side+b*Vector3(-.28,0,0),side+b*Vector3(.43,0,0),nxt+b*Vector3(.43,0,0),nxt+b*Vector3(-.28,0,0))
		if i%7==0:
			var p := gallery_route[i]
			var b := _basis_at(i)
			var s := -1.0 if i%3==0 else 1.0
			var gap := room_width[i]*.75
			var at := p+b*Vector3(s*gap,0,0)
			_crust(facets, at, i)
			if i%14==0:
				piece(at+Vector3.UP*.32,Vector3(.46,.79,.63),ROCK,false,Vector3(.27,i*.31,.17),3)
	course.generate_normals()
	_display(self,course.commit(),Vector3.ZERO,water).name = "SaltDampTrack"
	for t: float in [.19,.61,.90]:
		var j := _idx(t)
		var side := -1.0 if t < .65 else 1.0
		var point := gallery_route[j]+_basis_at(j)*Vector3(side*room_width[j]*.64,1.57,.14)
		catacombs.torch(point,6.17)
	facets.generate_normals()
	_display(self,facets.commit(),Vector3.ZERO,pale).name = "SaltVeins"

func _crust(facets: SurfaceTool,p: Vector3,index: int) -> void:
	for j in 4:
		var spread := Vector3(.12*sin(j*2.74+index),.04,.21*cos(j*2.2+index))
		var b := p+spread
		var h := .14 + rng.randf_range(.04,.31)
		var mid := b + Vector3(rng.randf_range(-.087,.087),h*.72,rng.randf_range(-.061,.059))
		var tip := mid + Vector3(rng.randf_range(-.049,.033),h*.28,rng.randf_range(-.025,.042))
		var radius := rng.randf_range(.044,.124)
		for i in 6:
			var ax := i*TAU/6.0
			var ay := (i+1)*TAU/6.0
			var d0 := Vector3(cos(ax),0,sin(ax))*radius
			var d1 := Vector3(cos(ay),0,sin(ay))*radius
			_surface_face(facets,b+d0,b+d1,mid+d1*.74,mid+d0*.74)
			for v in [mid+d0*.74,mid+d1*.74,tip]:
				facets.add_vertex(v)

func _inspection() -> void:
	var j := _idx(.148)
	var p := gallery_route[j]
	var basis := _basis_at(j)
	var y := basis.get_euler().y
	var board := p+basis*Vector3(-.89,.51,.29)
	piece(board,Vector3(.52,1.12,.41),STONE,true,Vector3(.023,y,-.078))
	var upper := p+basis*Vector3(-.89,1.14,.28)
	piece(upper,Vector3(.61,.19,.52),IRON,false,Vector3(.073,y,-.074))
	var marker := Label3D.new()
	marker.text = "III"
	marker.font = FONT
	marker.font_size = 34
	marker.pixel_size = .0086
	marker.modulate = Color("#ad936b")
	marker.outline_size = 1
	marker.rotation.y = y+PI
	marker.position = p+basis*Vector3(-.88,.89,.059)
	add_child(marker)
	actions["salt_trace"] = [p+basis*Vector3(-.32,0,-.08)]

func _build_gate() -> void:
	var j := _idx(.77)
	gate_point = gallery_route[j]
	gate_motion = _tangent(j)
	var basis := _basis_at(j)
	var yaw := basis.get_euler().y
	gate_halfwidth = room_width[j]
	gate = Node3D.new()
	gate.name = "DrySluiceGrate"
	gate.position = gate_point
	gate.rotation.y = yaw
	add_child(gate)
	for i: int in [-1,1]:
		var at := gate_point+basis*Vector3(i*1.23,0,0)
		piece(at+Vector3.UP*1.37,Vector3(.36,2.74,.91),STONE,true,Vector3(0,yaw,.02*i))
		piece(at+Vector3.UP*.13,Vector3(.45,.27,.98),ROCK,false,Vector3(.03,yaw,.05*i),3)
		piece(at+Vector3.UP*2.79,Vector3(.51,.21,1.02),BEAM,false,Vector3(0,yaw,0))
	piece(gate_point+Vector3.UP*2.79,Vector3(2.72,.28,.84),BEAM,true,Vector3(0,yaw,.013))
	piece(gate_point+Vector3.UP*3.03,Vector3(3.23,.54,1.10),ROCK,false,Vector3(.09,yaw,.02),3)
	gate_grate = AnimatableBody3D.new()
	gate_grate.name = "RisingIron"
	gate_grate.sync_to_physics = false
	gate.add_child(gate_grate)
	gate_collision = CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.60,2.47,.205)
	gate_collision.position.y = 1.205
	gate_collision.shape = shape
	gate_grate.add_child(gate_collision)
	var bars: Array[Transform3D] = []
	for i in 11:
		bars.append(Transform3D(Basis(Vector3.FORWARD,.006*cos(i)).scaled_local(Vector3(.054,2.39,.077)),Vector3(-1.18+i*.236,1.24,.006*sin(i))))
	for y in [.33,1.58,2.42]:
		bars.append(Transform3D(Basis.from_scale(Vector3(2.53,.10,.118)),Vector3(0,y,-.012)))
	_batch_gate(BoxMesh.new(),iron,bars)
	var rivets: Array[Transform3D] = []
	var nut := SphereMesh.new()
	nut.height = .073
	nut.radius = .037
	nut.radial_segments = 8
	nut.rings = 3
	for i in 6:
		rivets.append(Transform3D(Basis.from_scale(Vector3(1.,1.,.48)),Vector3(-1.14+i*.456,1.60,-.084)))
	_batch_gate(nut,copper,rivets)
	latch_audio = AudioStreamPlayer3D.new()
	latch_audio.name = "GrateCounterweightSound"
	latch_audio.position = Vector3(1.04,1.35,-.52)
	latch_audio.stream = SHUTTER_AUDIO
	latch_audio.unit_size = 3.48
	latch_audio.max_distance = 15.0
	latch_audio.volume_db = -6.5
	gate.add_child(latch_audio)
	var housing := BoxMesh.new()
	housing.size = Vector3(.18,.68,.39)
	_display(gate,housing,Vector3(1.04,1.17,-.50),iron)
	lever = Node3D.new()
	lever.position = Vector3(1.005,1.12,-.606)
	lever.rotation.x = -.52
	gate.add_child(lever)
	var handle := CylinderMesh.new()
	handle.height = .64
	handle.top_radius = .039
	handle.bottom_radius = .069
	handle.radial_segments = 10
	_display(lever,handle,Vector3.UP*.302,iron)
	var knob := TorusMesh.new()
	knob.rings = 17
	knob.ring_segments = 6
	knob.inner_radius = .045
	knob.outer_radius = .089
	_display(lever,knob,Vector3.UP*.69,copper).rotation.x = PI*.5
	actions["salt_gate"] = [gate_point+basis*Vector3(.41,.013,-1.01), gate_point+basis*Vector3(.41,.016,1.02)]
	catacombs.torch(gate_point+basis*Vector3(-.91,1.61,-1.37),5.63)

func _batch_gate(form: Mesh,mat: Material,poses: Array[Transform3D]) -> void:
	var all := MultiMesh.new()
	all.transform_format = MultiMesh.TRANSFORM_3D
	all.mesh = form
	all.instance_count = poses.size()
	for i in poses.size(): all.set_instance_transform(i,poses[i])
	var display := MultiMeshInstance3D.new()
	display.multimesh = all
	display.material_override = mat
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gate_grate.add_child(display)

func _dispatch_room() -> void:
	var j := _idx(.48)
	var p := gallery_route[j]
	var b := _basis_at(j)
	var yaw := b.get_euler().y
	var end := p+b*Vector3(-1.87,0,.03)
	var candidate := p+b*Vector3(-.73,0,-.33)
	actions["salt_dispatch"] = [candidate]
	piece(end+Vector3.UP*.49,Vector3(1.20,.94,1.09),ROCK,true,Vector3(.13,yaw+.072,.08),3)
	piece(end+b*Vector3(.19,.89,0),Vector3(1.36,.16,.91),WOOD,true,Vector3(0,yaw+.077,0))
	var folio := BoxMesh.new()
	folio.size = Vector3(.46,.038,.31)
	_display(self,folio,end+b*Vector3(.01,1.0,.13),old_ink).rotation = Vector3(0,yaw-.48,.02)
	var receipt := BoxMesh.new()
	receipt.size = Vector3(.27,.015,.39)
	_display(self,receipt,end+b*Vector3(.11,1.005,-.19),old_ink).rotation = Vector3(.054,yaw+.68,-.10)
	var tiny_letters := Label3D.new()
	tiny_letters.font = FONT
	tiny_letters.text = "СМЕНА VII"
	tiny_letters.font_size = 30
	tiny_letters.pixel_size = .0020
	tiny_letters.modulate = Color("#625141")
	tiny_letters.outline_size = 0
	tiny_letters.rotation = Vector3(-PI*.5,yaw-.48,0)
	tiny_letters.position = end+b*Vector3(.01,1.024,.13)
	add_child(tiny_letters)
	for i in 8:
		var v := end + b*Vector3(-.70+float(i%2)*.28,.19+float(i%4)*.24,-.80+.19*(i%3))
		piece(v,Vector3(.44+rng.randf()*.18,.42,.53+rng.randf()*.13),LINEN,false,Vector3(.12*sin(i),yaw+i*.29,.09*cos(i)),1)
	var rest := p+b*Vector3(1.75,0,-1.61)
	piece(rest+Vector3.UP*.28,Vector3(1.19,.25,.72),WOOD,true,Vector3(0,yaw-.11,0))
	piece(rest+b*Vector3(.05,.46,.14),Vector3(.18,.18,.196),IRON,false,Vector3(.19,yaw,0),1)
	piece(rest+b*Vector3(.45,.11,.08),Vector3(.26,.26,.81),BEAM,false,Vector3(.04,yaw-.11,0),1)
	catacombs.torch(p+b*Vector3(1.29,1.62,-.54),6.36)

func append_actions(hero_world: Vector3, list: Array) -> void:
	for key: String in ["salt_trace","salt_dispatch","salt_gate"]:
		if key == "salt_gate" and gate_open:
			continue
		var point := action_point(key,hero_world)
		var label: String = {"salt_trace":"Осмотреть зарубки","salt_dispatch":"Прочитать журнал солеваров","salt_gate":"Поднять решётку"}[key]
		if point.is_finite(): list.append([point,key,label,SITE])

func action_point(key: String, hero_world: Vector3) -> Vector3:
	var best := Vector3.INF
	var distance := 2.8
	for raw: Vector3 in actions.get(key,[]):
		var p := to_global(raw)
		var dist := hero_world.distance_to(p+Vector3.UP*.90)
		if dist>=distance: continue
		best=p
		distance=dist
	return best

func use(key: String, at: Vector3) -> String:
	if not action_point(key,at).is_finite(): return ""
	match key:
		"salt_trace": return "trace"
		"salt_dispatch": return "journal"
		"salt_gate":
			if gate_open: return ""
			gate_open = true
			latch_audio.play()
			var anim := create_tween().set_parallel(true)
			anim.tween_property(gate_grate,"position:y",2.70,0.84).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			anim.tween_property(lever,"rotation:x",.79,0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			anim.chain().tween_callback(_release_grate)
			return "gate"
	return ""

func _release_grate() -> void:
	gate_collision.set_deferred("disabled",true)
	gate_up = true
