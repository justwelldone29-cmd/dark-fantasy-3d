extends CharacterBody3D
const Body := preload("res://art/keep/morana.glb")
const Palm := preload("res://shaders/palm.gdshader")
const Sigil := preload("res://shaders/witch_sigil.gdshader")
const CYAN := Color("71ffdf")
const ROSE := Color("fb446f")
const VIOLET := Color("c475ff")
const TITLE := "Морена, ведьма затмения"
const ACTS := ["glyph","ray","sweep"]
const CALLS := {"glyph":"Печать   ·   Выйди из круга","ray":"Разлом   ·   Шагни в сторону",
	"sweep":"Жатва   ·   Отступи","eclipse":"Затмение   ·   Уйди с креста"}
const DELAYS := {"glyph":1.55,"ray":1.21,"sweep":1.53,"eclipse":1.68}
const DAMAGE := {"glyph":19.0,"ray":17.0,"sweep":27.0,"eclipse":24.0}
const WIDTH := {"glyph":1.46,"ray":.68,"sweep":2.79,"eclipse":.76}
const HEIGHT := 1.01
var battle: Node3D
var court: Node3D
var model: Node3D
var animation: AnimationPlayer
var rig: Skeleton3D
var warning: Label
var hands: Array[MeshInstance3D] = []
var seals: Array[MeshInstance3D] = []
var hand_indices: Array[int] = []
var home := Vector3.ZERO
var title := TITLE
var capacity := 328.0
var hp := capacity
var aggressive := false
var dead_time := 0.0
var burn := 0.
var frost := 0.
var phase := 1
var attack := ""
var windup := 0.
var duration := 0.
var cooldown := 0.
var recovery := 0.
var sequence := 0
var locked := Vector3.ZERO
var axis := Vector3.FORWARD
var radius := 0.
var tint := VIOLET
var idle_time := 0.
var trail_time := 0.

func setup(arena: Node3D,system: Node3D) -> void:
	court = arena
	battle = system
	home = court.to_global(Vector3(0,HEIGHT,0))
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.height = 1.93
	shape.radius = .39
	collision.shape = shape
	add_child(collision)
	model = Body.instantiate()
	add_child(model)
	model.position.y = -HEIGHT
	model.scale = Vector3.ONE*1.135
	rig = model.get_node("Skeleton3D")
	animation = model.get_node("AnimationPlayer")
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	animation.get_animation("float").loop_mode = Animation.LOOP_LINEAR
	warning = battle._label("",18)
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	battle._at(warning,Vector2(.5,0),Rect2(-212,63,424,35))
	for side in ["hand_R","hand_L"]:
		hand_indices.append(rig.find_bone(side))
		var palm := QuadMesh.new()
		palm.size = Vector2.ONE
		hands.append(_effect(palm,Palm))
		seals.append(_effect(ArrayMesh.new(),Sigil))
	reset_enemy()

func _effect(mesh: Mesh,shader: Shader) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = shader
	item.mesh = mesh
	item.material_override = mat
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(item)
	item.top_level = true
	item.hide()
	return item

func _hands_hide() -> void:
	for hand in hands: hand.hide()

func _stop_magic() -> void:
	_hands_hide()
	for seal in seals: seal.hide()
	attack = ""
	windup = 0.
	recovery = 0.
	warning.hide()

func reset_enemy() -> void:
	_stop_magic()
	global_position = home
	rotation = court.rotation
	hp = capacity
	aggressive = false
	burn = 0.
	frost = 0.
	dead_time = 0.
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	idle_time = 0.
	trail_time = 0.
	phase = 1
	sequence = 0
	cooldown = .65
	title = TITLE
	model.position.y = -HEIGHT
	model.show()
	animation.play("float",0.)
	animation.seek(0.,true)

func focus_point() -> Vector3:
	return global_position+Vector3.UP*.33

func status_suffix() -> String:
	if burn>0.: return "  ·  Огонь"
	if frost>0.: return "  ·  Лёд"
	return ""

func take_hit(damage: float,element: String) -> void:
	if not aggressive or hp<=0.: return
	hp = maxf(0.,hp-damage)
	if element=="fire": burn=2.
	if element=="frost": frost=2.4
	if hp<=0.: die()

func die() -> void:
	if dead_time>0.: return
	dead_time = .001
	collision_layer = 0
	velocity = Vector3.ZERO
	aggressive = false
	_stop_magic()
	animation.play("fall",.12)
	battle._mark(self)
	battle.fx.burst(focus_point(),CYAN,1.15,"shock")
	battle.fx.sound("hit",focus_point(),.56)

func _show_seal(i: int,point: Vector3,normal: Vector3,lane: bool) -> void:
	var seal := seals[i]
	var mat := seal.material_override as ShaderMaterial
	mat.set_shader_parameter("ink",tint)
	mat.set_shader_parameter("lane",lane)
	mat.set_shader_parameter("charge",0.)
	mat.set_shader_parameter("burst",0.)
	seal.global_transform = Transform3D(Basis(Vector3.UP,atan2(normal.x,normal.z)),point)
	var half_depth := maxf(5.1,global_position.distance_to(battle.player.global_position)*.5+2.7) if lane else radius
	seal.scale = Vector3(radius,1.,half_depth)
	_trace_ground(seal)

	seal.show()

# Sample only the terrain cells touched by a new warning. The same transform
# controls both the shader's visible boundary and the damage test.
func _trace_ground(seal: MeshInstance3D) -> void:
	var basis_x := seal.global_basis.x.abs()
	var basis_z := seal.global_basis.z.abs()
	var span := basis_x+basis_z
	var low := (2.*(seal.global_position-span)).floor()*.5
	var steps := Vector3i((2.*(seal.global_position+span-low)).ceil())
	var positions := PackedVector3Array()
	var tex := PackedVector2Array()
	var faces := PackedInt32Array()
	for iz in steps.z+1:
		for ix in steps.x+1:
			var x := low.x+.5*ix
			var z := low.z+.5*iz
			var local := seal.to_local(Vector3(x,battle.world.altitude(x,z)+.036,z))
			positions.append(local)
			tex.append(Vector2(local.x,local.z)*.5+Vector2(.5,.5))
			if ix<steps.x and iz<steps.z:
				var a := iz*(steps.x+1)+ix
				faces.append_array(PackedInt32Array([a,a+1,a+steps.x+1,a+1,a+steps.x+2,a+steps.x+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV] = tex
	arrays[Mesh.ARRAY_INDEX] = faces
	var surface := seal.mesh as ArrayMesh
	surface.clear_surfaces()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)

func _floor_point(p: Vector3) -> Vector3:
	return Vector3(p.x,court.global_position.y+.035,p.z)

func _prepare() -> void:
	attack = ACTS[sequence%3] if phase==1 else ["eclipse","glyph","ray","sweep"][sequence%4]
	sequence += 1
	var hero := _floor_point(battle.player.global_position)
	var center := _floor_point(global_position)
	if attack=="sweep" and center.distance_to(hero)>3.6: attack="glyph"
	locked = center if attack=="sweep" else hero
	axis = center.direction_to(hero)
	if axis.is_zero_approx(): axis=global_basis.z
	var lane := attack=="ray" or attack=="eclipse"
	if lane: locked=hero.lerp(center,.5)
	duration = DELAYS[attack]*(.89 if phase==2 else 1.)
	windup = duration
	radius = WIDTH[attack]
	tint = ROSE if phase==2 or attack=="sweep" else (CYAN if attack=="ray" else VIOLET)
	warning.text = CALLS[attack]
	warning.add_theme_color_override("font_color",tint.lightened(.46))
	warning.show()
	_show_seal(0,locked,axis,lane)
	if attack=="eclipse": _show_seal(1,hero,axis.cross(Vector3.UP),true)
	for hand in hands:
		var mat := hand.material_override as ShaderMaterial
		mat.set_shader_parameter("tint",tint)
		mat.set_shader_parameter("element",2)
		hand.show()
	animation.play(attack,.12)
	velocity = Vector3.ZERO
	battle.fx.sound("shock",focus_point(),.55 if phase==1 else .76,-4.)

func _charge() -> void:
	var p := 1.-windup/duration
	for i in 2:
		var hand := hands[i]
		var at := rig.to_global(rig.get_bone_global_pose(hand_indices[i]).origin)
		hand.global_position = at+global_basis.z*.076
		hand.scale = Vector3.ONE*(.18+p*.38)
		hand.material_override.set_shader_parameter("phase",idle_time)
		hand.material_override.set_shader_parameter("gain",.50+.42*p)
		seals[i].material_override.set_shader_parameter("charge",p)
	if trail_time<=0.:
		trail_time = .068
		for hand in hands:
			battle.fx.mote(hand.global_position,Vector3.UP*.9,tint,.16,.28)
		if p>.46:
			battle.fx.arc(hands[0].global_position,hands[1].global_position,Color(tint,.65),.012,8,.084,.093)
		var offset := Vector3.RIGHT.rotated(Vector3.UP,p*TAU*2.)*radius*.90
		if attack=="ray" or attack=="eclipse": offset = axis*(p-.5)*6.0
		battle.fx.mote(locked+offset,Vector3.UP*1.53,tint,.26,.38)

func _release() -> void:
	var hero := _floor_point(battle.player.global_position)
	var hit := false
	for seal in seals:
		if not seal.visible: continue
		var point := seal.global_position
		var lane := attack=="ray" or attack=="eclipse"
		if lane:
			var offset := seal.to_local(hero)
			hit = hit or (absf(offset.x)<=1. and absf(offset.z)<=1.)
			var from := point+Vector3.UP*.82
			for s in [-1.,1.]:
				var end: Vector3 = from+seal.global_basis.z*s
				var wall: Dictionary = battle._ray(from,end,1)
				battle.fx.lightning(from,wall.get("position",end),tint,1.38)
		else:
			hit = hit or point.distance_to(hero)<=radius
			battle.fx.lightning(point+Vector3.UP*3.79,point,tint,1.18)
		seal.material_override.set_shader_parameter("burst",.75)
		battle.fx.burst(point+Vector3.UP*.37,tint,1.7,"shock")
		for i in 16:
			var side := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/16.)
			if lane: side = seal.global_basis.z.normalized()*(i-8)*.29
			else: side *= radius*.85
			battle.fx.mote(point+side,Vector3.UP*randf_range(2.,6.),tint,.47,.42,2.,1.8)
	if hit and battle.world_clear(focus_point(),battle.player.global_position):
		battle._player_hit(DAMAGE[attack])
	battle.fx.sound("hit",locked,.74)
	recovery = .48
	cooldown = 1.16 if phase==1 else .84
	_hands_hide()
	warning.hide()

func _glide(dt: float) -> void:
	var step := Vector3.ZERO
	if sequence>0 and recovery<=0.:
		var goal := court.to_global(Vector3((-1. if sequence%2==1 else 1.)*2.15,HEIGHT,-.90))
		goal.y = global_position.y
		step = global_position.direction_to(goal)*minf(2.42,global_position.distance_to(goal)*4.)
		if frost>0.: step *= .47
	velocity = step
	global_position += velocity*dt
	global_position.y = battle.world.altitude(global_position.x,global_position.z)+HEIGHT

func _physics_process(dt: float) -> void:
	if battle==null: return
	if battle.dead or battle.menu_open:
		warning.hide()
		return
	var here := court.to_local(battle.player.global_position)
	var distance := Vector2(here.x,here.z).length()
	if hp<=0.:
		if dead_time<2.6:
			dead_time += dt
			animation.advance(dt)
			if dead_time>1.47: model.position.y -= dt*1.09
			if dead_time>=2.6: model.hide()
		return
	if aggressive and (distance>13.3 or here.y>3. or here.y<0.):
		reset_enemy()
		if battle.last_target==self: battle.target_linger=0.
	if not aggressive:
		if self in battle.enemies: battle.enemies.erase(self)
		if distance>28.: hide(); return
		show()
		if distance>8.85 or here.y>3. or here.y<0. or not battle.world_clear(focus_point(),battle.player.global_position):
			animation.advance(dt)
			return
		aggressive = true
		collision_layer = 4
		if not self in battle.enemies: battle.enemies.append(self)
	battle._mark(self)
	idle_time += dt
	trail_time -= dt
	if burn>0.:
		hp = maxf(0.,hp-dt*3.8)
		if hp<=0.: die(); return
	if (burn>0. or frost>0.) and Engine.get_physics_frames()%8==0:
		battle.fx.mote(focus_point()+global_basis.z*.23,Vector3.UP*.87 if burn>0 else Vector3.DOWN*.64,
			Color(1,.32,.045) if burn>0 else Color(.59,.87,1),.29,.50)
	burn = maxf(0.,burn-dt)
	frost = maxf(0.,frost-dt)
	if hp<=capacity*.5 and phase==1:
		phase = 2
		sequence = 0
		title = "Морена  ·  Затмение"
		battle.fx.burst(focus_point(),ROSE,1.48,"shock")
		battle.fx.sound("frost",focus_point(),.47)
	if windup>0.:
		warning.show()
		var tick := minf(windup,dt*(.77 if frost>0. else 1.))
		windup -= tick
		animation.advance(.89*tick/duration)
		_charge()
		if windup<=0.: _release()
		return
	var forward: Vector3 = battle.player.global_position-global_position
	rotation.y = rotate_toward(rotation.y,atan2(forward.x,forward.z),dt*6.2)
	cooldown = maxf(0.,cooldown-dt)
	if recovery>0.:
		recovery = maxf(0.,recovery-dt)
		for seal in seals:
			seal.material_override.set_shader_parameter("burst",maxf(0.,(recovery-.30)*4.))
			if recovery<.30: seal.hide()
		if recovery<=0.:
			animation.play("float",.16)
			attack = ""
	animation.advance(dt)
	_glide(dt)
	if cooldown<=0.: _prepare()
