# SPDX-License-Identifier: CC0-1.0
extends Node3D
const MarkShader := preload("res://shaders/duel_mark.gdshader")
const TraceShader := preload("res://shaders/duel_trace.gdshader")
const PetalShader := preload("res://shaders/duel_petal.gdshader")
const PALM := preload("res://shaders/palm.gdshader")
const GOLD := Color("ea9849")
const SCARLET := Color("fb434b")
const ECHO := Color("da7b99")
const MARK_COUNT := 2
const PETAL_MOBILE := 96
const PETAL_DESKTOP := 132
const BLOOM_MOBILE := 12
const BLOOM_DESKTOP := 18
const SAMPLES := {
	"thrust":preload("res://art/keep/malenia_thrust.ogg"),
	"dance":preload("res://art/keep/malenia_dance.ogg"),
	"rise":preload("res://art/keep/malenia_rise.ogg"),
	"bloom":preload("res://art/keep/malenia_bloom.ogg"),
	"echo":preload("res://art/keep/malenia_echo.ogg"),
	"fall":preload("res://art/keep/malenia_fall.ogg"),
}
const TRAIL_COUNT := 5
var terrain: Node3D
var seals: Array[MeshInstance3D] = []
var palms: Array[MeshInstance3D] = []
var traces: Array[MeshInstance3D] = []
var trail_timers := PackedFloat32Array()
var petals: MultiMeshInstance3D
var flower: MultiMeshInstance3D
var petal_pos := PackedVector3Array()
var petal_vel := PackedVector3Array()
var petal_life := PackedVector4Array() # remaining, duration, scale, hue
var petal_spin := PackedVector2Array() # rotation seed, turn rate
var flower_side := PackedVector3Array()
var petal_limit := PETAL_DESKTOP
var flower_limit := BLOOM_DESKTOP
var budget_mobile := false
var flower_time := 0.
var flower_origin := Vector3.ZERO
var next_petal := 0
var next_trail := 0
var rng := RandomNumberGenerator.new()
var clock := 0.
var tone: AudioStreamPlayer3D
var accent: AudioStreamPlayer3D

func setup(world: Node3D) -> void:
	terrain = world
	for k in MARK_COUNT: seals.append(_effect(ArrayMesh.new(),MarkShader))
	for k in TRAIL_COUNT:
		traces.append(_effect(_ribbon(),TraceShader))
		trail_timers.append(0.)
	for k in 2:
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		palms.append(_effect(quad,PALM))
	budget_mobile = OS.has_feature("mobile") or "--mobile-fx" in OS.get_cmdline_user_args()
	if budget_mobile:
		petal_limit = PETAL_MOBILE
		flower_limit = BLOOM_MOBILE
	var leaf_mesh := _petal()
	var material := ShaderMaterial.new()
	material.shader = PetalShader
	petals = _bank(leaf_mesh,material,petal_limit)
	flower = _bank(leaf_mesh,material,flower_limit)
	petal_pos.resize(petal_limit)
	petal_vel.resize(petal_limit)
	petal_life.resize(petal_limit)
	petal_spin.resize(petal_limit)
	for i in flower_limit:
		flower_side.append(Vector3.FORWARD.rotated(Vector3.UP,TAU*i/flower_limit+.20*(i%2)))
	tone = AudioStreamPlayer3D.new()
	accent = AudioStreamPlayer3D.new()
	for voice in [tone,accent]:
		voice.max_distance = 36.
		add_child(voice)
	reset()

func _bank(leaf_mesh: Mesh,material: ShaderMaterial,limit: int) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.top_level = true
	node.global_transform = Transform3D.IDENTITY
	node.material_override = material
	var bank := MultiMesh.new()
	bank.transform_format = MultiMesh.TRANSFORM_3D
	bank.use_custom_data = true
	bank.mesh = leaf_mesh
	bank.instance_count = limit
	bank.visible_instance_count = 0
	# All effects stay near the existing castle markers.
	bank.custom_aabb = AABB(Vector3(-8,3,-97),Vector3(53,15,51))
	node.multimesh = bank
	return node

func _effect(mesh: Mesh,shader: Shader) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var material := ShaderMaterial.new()
	material.shader = shader
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.top_level = true
	node.hide()
	return node

func reset() -> void:
	rng.seed = 23031
	clock = 0.
	next_petal = 0
	next_trail = 0
	for p in palms: p.hide()
	for seal in seals: seal.hide()
	for i in traces.size():
		trail_timers[i] = 0.
		traces[i].hide()
	petal_life.fill(Vector4.ZERO)
	petals.multimesh.visible_instance_count = 0
	flower.multimesh.visible_instance_count = 0
	flower_time = 0.
	petals.hide()
	flower.hide()
	tone.stop()
	accent.stop()

func sound(key: String,p: Vector3,pitch: float,volume: float,tail := false) -> void:
	if DisplayServer.get_name()=="headless": return
	var voice := accent if tail else tone
	voice.global_position = p
	voice.stream = SAMPLES[key]
	voice.pitch_scale = pitch
	voice.volume_db = volume
	voice.play()

func mark(index: int,position: Vector3,face: Vector3,wide: float,deep: float,
		kind: int,angle: float,colour: Color) -> void:
	var seal := seals[index]
	var mat := seal.material_override as ShaderMaterial
	mat.set_shader_parameter("pattern",kind)
	mat.set_shader_parameter("angle",angle)
	mat.set_shader_parameter("ink",colour)
	charge(index,0.)
	surface(index,0.,1.)
	seal.global_transform = Transform3D(Basis(Vector3.UP,atan2(face.x,face.z)),position)
	seal.scale = Vector3(wide,1.,deep)
	_trace_ground(seal)
	seal.show()

func charge(index: int,p: float) -> void:
	seals[index].material_override.set_shader_parameter("charge",clampf(p,0.,1.))

func surface(index: int,peak: float,present: float) -> void:
	seals[index].material_override.set_shader_parameter("flash",peak)
	seals[index].material_override.set_shader_parameter("presence",present)

func palm(index: int,p: Vector3,hue: Color,power: float) -> void:
	var hand := palms[index]
	hand.global_position = p
	hand.scale = Vector3.ONE*(.105+power*.54)
	hand.material_override.set_shader_parameter("phase",clock*1.12)
	hand.material_override.set_shader_parameter("element",0)
	hand.material_override.set_shader_parameter("tint",hue)
	hand.material_override.set_shader_parameter("gain",power)
	hand.show()

func blade(p: Vector3,face: Vector3,span: Vector3,colour: Color,tilt: float,flipped := false) -> void:
	var index := next_trail
	next_trail = (index+1)%TRAIL_COUNT
	var node := traces[index]
	var orientation := Basis(Vector3.UP,atan2(face.x,face.z))*Basis(Vector3.FORWARD,tilt)
	if flipped: span.x *= -1.
	node.global_transform = Transform3D(orientation,p)
	node.scale = span
	node.material_override.set_shader_parameter("ink",colour)
	node.material_override.set_shader_parameter("life",1.)
	node.material_override.set_shader_parameter("drift",clock)
	trail_timers[index] = .41
	node.show()

func emit(p: Vector3,v: Vector3,size: float,ttl: float) -> void:
	var index := next_petal
	next_petal = (index+1)%petal_limit
	petal_pos[index] = p
	petal_vel[index] = v
	petal_spin[index] = Vector2(rng.randf_range(0.,TAU),rng.randf_range(-6.,6.))
	petal_life[index] = Vector4(ttl,ttl,size,rng.randf())
	petals.show()

func bloom(p: Vector3) -> void:
	flower_origin = p
	flower_time = .98
	flower.show()
	flower.multimesh.visible_instance_count = flower_limit

func fan(p: Vector3,face: Vector3,half_angle: float,bloom: bool,scale: float,count: int) -> void:
	var forward := Vector3.FORWARD if face.is_zero_approx() else face
	var amount := mini(64,count) if budget_mobile else count
	for i in amount:
		var u := float(i)/maxi(1,amount-1)
		var r := forward.rotated(Vector3.UP,lerpf(-half_angle,half_angle,u)+rng.randf_range(-.05,.05))
		var v := r*scale*rng.randf_range(1.2,3.8)+Vector3.UP*scale*rng.randf_range(.6,2.50)
		var start := p+r*rng.randf_range(.09,.44)
		if bloom:
			v += r.cross(Vector3.UP)*rng.randf_range(.65,1.24)
			start.y += rng.randf_range(.05,.29)
		emit(start,v,rng.randf_range(.10,.30)*(1.4 if bloom else 1.),rng.randf_range(.54,1.37))

func _flower_tick(dt: float) -> void:
	if flower_time<=0.: return
	flower_time = maxf(0.,flower_time-dt)
	if flower_time<=0.:
		flower.multimesh.visible_instance_count = 0
		flower.hide()
		return
	var unfold := smoothstep(.02,.37,.98-flower_time)
	var exit := smoothstep(.05,.46,flower_time)
	var bank := flower.multimesh
	for i in flower_limit:
		var outer := i%2==0
		var side := flower_side[i]
		var angle := lerpf(1.11,.18 if outer else .62,unfold)
		var heading := side*cos(angle)+Vector3.UP*sin(angle)
		var width := heading.cross(Vector3.UP).normalized()
		var base := Basis(width,heading,width.cross(heading))
		var growth := (.24+.76*unfold)*exit
		var scale := Vector3((1.1 if outer else .68)*growth,(1.89 if outer else 1.24)*growth,.94*growth)
		var at := flower_origin+heading*(.38+unfold*(1.17 if outer else .71))
		bank.set_instance_transform(i,Transform3D(base.scaled_local(scale),at))
		bank.set_instance_custom_data(i,Color(exit,.77 if outer else .27,0.,1.))

func step(dt: float) -> void:
	clock += dt
	for i in traces.size():
		if trail_timers[i]<=0.: continue
		trail_timers[i] = maxf(0.,trail_timers[i]-dt)
		if trail_timers[i]<=0.: traces[i].hide(); continue
		var power := trail_timers[i]/.41
		traces[i].material_override.set_shader_parameter("life",power*power)
	_flower_tick(dt)
	if not petals.visible: return
	var bank := petals.multimesh
	var visible := 0
	# Fixed storage and compact draw range: idle slots are never submitted.
	for i in petal_limit:
		var data := petal_life[i]
		if data.x<=0.: continue
		data.x -= dt
		petal_life[i] = data
		if data.x<=0.: continue
		var spin := petal_spin[i]
		var speed := petal_vel[i]
		speed += Vector3(cos(spin.x+clock*3.)*.28,-1.62,sin(spin.x+clock*2.6)*.32)*dt
		petal_pos[i] += speed*dt
		petal_vel[i] = speed*maxf(0.,1.-dt*1.54)
		var life := minf(1.,4.*data.x/data.y)
		var turn := Basis.from_euler(Vector3(spin.x+spin.y*clock,clock*2.1+spin.x,-clock*2.+spin.x))
		bank.set_instance_transform(visible,Transform3D(turn.scaled(Vector3.ONE*maxf(.001,data.z*life)),petal_pos[i]))
		bank.set_instance_custom_data(visible,Color(life,data.w,0.,1.))
		visible += 1
	bank.visible_instance_count = visible
	if visible==0: petals.hide()

func _trace_ground(seal: MeshInstance3D) -> void:
	# The original yard is triangulated on a 0.5 m grid. Precisely follow it.
	var spread := seal.global_basis.x.abs()+seal.global_basis.z.abs()
	var low := (2.*(seal.global_position-spread)).floor()*.5
	var steps := Vector3i((2.*(seal.global_position+spread-low)).ceil())
	var positions := PackedVector3Array()
	var tex := PackedVector2Array()
	var faces := PackedInt32Array()
	for iz in steps.z+1:
		for ix in steps.x+1:
			var x := low.x+.5*ix
			var z := low.z+.5*iz
			var point := seal.to_local(Vector3(x,terrain.altitude(x,z)+.041,z))
			positions.append(point)
			tex.append(Vector2(point.x,point.z)*.5+Vector2(.5,.5))
			if ix<steps.x and iz<steps.z:
				var a := iz*(steps.x+1)+ix
				faces.append_array(PackedInt32Array([a,a+1,a+steps.x+1,a+1,a+steps.x+2,a+steps.x+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_INDEX] = faces
	var surface_mesh := seal.mesh as ArrayMesh
	surface_mesh.clear_surfaces()
	surface_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)

func _ribbon() -> Mesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 20:
		for j in 2:
			for corner in [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(1,0),Vector2(1,1),Vector2(0,1)]:
				var t: float = (i+corner.x)/20.
				var w: float = (j+corner.y)/2.
				var angle := lerpf(-1.43,1.43,t)
				var radial := lerpf(.99,.52,w)
				mesh.set_uv(Vector2(t,w))
				mesh.add_vertex(Vector3(sin(angle)*radial,.14*sin(PI*t)+.18*(w-.4),cos(angle)*radial))
	mesh.generate_normals()
	return mesh.commit()

func _petal() -> Mesh:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		for j in 2:
			for corner in [Vector2(0,0),Vector2(1,0),Vector2(0,1),Vector2(1,0),Vector2(1,1),Vector2(0,1)]:
				var u: float = (j+corner.x)/2.
				var v: float = (i+corner.y)/5.
				var taper := pow(maxf(0.,sin(PI*v)),.72)
				var x := (u-.5)*1.12*taper
				var y := (v-.5)*1.53
				var z := .30*v*v+.13*absf(u-.5)*taper
				mesh.set_uv(Vector2(u,v))
				mesh.add_vertex(Vector3(x,y,z))
	mesh.generate_normals()
	return mesh.commit()
