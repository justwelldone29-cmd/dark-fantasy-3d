extends CharacterBody3D

var kind := 0
var title := ""
var capacity := 0.0
var hp := 0.0
var home := Vector3.ZERO
var burn := 0.0
var frost := 0.0
var cooldown := 0.0
var windup := 0.0
var windup_total := .5
var tell_time := 0.0
var locked_aim := Vector3.ZERO
var status_time := 0.0
var lunge := Vector3.ZERO
var hit_stun := 0.0
var aggressive := false
var dead_time := 0.0
var has_death_clip := false
var model: Node3D
var animation: AnimationPlayer
var attack_hold := 0.0
var body: CollisionShape3D
var battle: Node3D
const TITLES := ["Серый волк","Скелет","Враждебный маг","Пещерный ткач"]
const HP := [44.0,66.0,76.0,47.0]
const SPEED := [4.6,2.4,2.65,3.8]
const RANGE := [1.23,1.54,12.0,1.5]
const TELL := [.57,.71,.99,.47]
const WOLF_HEIGHT := .62
const WOLF_LENGTH := 1.24
static var idle_bounds := {}
const PATHS := ["wolf","skeleton","mage"]

func setup(which: int, start: Vector3, system: Node3D) -> void:
	kind = which
	home = start
	battle = system
	title = TITLES[kind]
	capacity = HP[kind]
	hp = capacity
	position = start
	floor_snap_length = .5
	collision_layer = 4
	collision_mask = 7
	body = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .245 if kind == 0 else .30
	shape.height = .61 if kind in [0,3] else 1.64
	body.shape = shape
	add_child(body)
	if kind==3:
		model = preload("res://scripts/Weaver.gd").new()
		model.position.y = -.31
		add_child(model)
		return
	var path := "res://art/combat/%s.glb" % PATHS[kind]
	if ResourceLoader.exists(path):
		model = (load(path) as PackedScene).instantiate()
	else:
		var mesh := MeshInstance3D.new()
		mesh.mesh = CapsuleMesh.new()
		model = mesh
	add_child(model)
	var a := model.find_children("*","AnimationPlayer",true,false)
	if not a.is_empty(): animation = a[0]
	_play(["idle","Idle","Idle_Loop"], true)
	if animation != null: animation.advance(.05)
	# Mesh.get_aabb() gives bind-space dimensions. The imported wolf uses a
	# scaled rig and inverse binds, so normalizing that AABB made it float and
	# several times too tall. Measure the actual weighted idle geometry once.
	if not idle_bounds.has(kind): idle_bounds[kind] = visual_bounds(model)
	var bounds: AABB = idle_bounds[kind]
	if bounds.size.y>.001:
		var fit := (WOLF_HEIGHT if kind==0 else 1.68)/bounds.size.y
		if kind==0: fit = minf(fit,WOLF_LENGTH/maxf(bounds.size.z,bounds.size.x))
		model.scale *= fit
		model.position.y = -shape.height*.5-(bounds.position.y-model.position.y)*fit

func visual_bounds(root: Node3D) -> AABB:
	var box := AABB()
	var valid := false
	var body_inverse := global_transform.affine_inverse()
	var meshes := root.find_children("*","MeshInstance3D",true,false)
	if root is MeshInstance3D: meshes.append(root)
	for item in meshes:
		var mesh := item as MeshInstance3D
		if mesh.mesh == null or not mesh.visible: continue
		var mtx := body_inverse * mesh.global_transform
		var skeleton := mesh.get_node_or_null(mesh.skeleton) as Skeleton3D if mesh.skin != null else null
		if skeleton == null:
			var b := mtx * mesh.get_aabb()
			box = box.merge(b) if valid else b
			valid = true
			continue
		var joints: Array[Transform3D] = []
		for i in mesh.skin.get_bind_count():
			var index := mesh.skin.get_bind_bone(i)
			if index < 0: index = skeleton.find_bone(mesh.skin.get_bind_name(i))
			joints.append(skeleton.get_bone_global_pose(index)*mesh.skin.get_bind_pose(i)
				if index>=0 else Transform3D.IDENTITY)
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: Variant = arrays[Mesh.ARRAY_BONES]
			var weights: Variant = arrays[Mesh.ARRAY_WEIGHTS]
			var stride: int = (bones.size()/vertices.size()) if bones != null and not vertices.is_empty() else 0
			for i in vertices.size():
				var p := vertices[i]
				if stride>0:
					p = Vector3.ZERO
					for j in stride:
						var x := i*stride+j
						if weights[x] > .00001: p += (joints[bones[x]]*vertices[i])*weights[x]
				p = mtx*p
				box = box.expand(p) if valid else AABB(p,Vector3.ZERO)
				valid = true
	return box

func _play(names: Array, loop: bool) -> bool:
	if animation == null: return false
	for n in names:
		for candidate in animation.get_animation_list():
			var clip_name := String(candidate).to_lower().get_file()
			if not (clip_name.begins_with(String(n).to_lower()) or clip_name.split("_")[-1].begins_with(String(n).to_lower())): continue
			var clip := animation.get_animation(candidate)
			clip.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
			if animation.current_animation != candidate: animation.play(candidate,.14)
			return true
	return false

func focus_point() -> Vector3:
	return global_position + Vector3.UP*(.05 if kind in [0,3] else .26)

func _telegraph(progress: float, dt: float) -> void:
	var fx: Node3D = battle.fx
	tell_time += dt
	if kind==0:
		# Pause and crouch before the bite; no oversized snapping or scaling.
		model.rotation.x = lerpf(0.0,-.16,smoothstep(.15,1.0,progress))
	elif kind==1:
		model.rotation.y = lerpf(0.0,-.36,smoothstep(0.0,1.0,progress))
	elif tell_time > .065:
		tell_time = 0.0
		fx.prime(focus_point()+global_basis.z*.38+Vector3.UP*.13,Color(.25,.68,.94),"frost",progress)
		if progress>.67 and randf()<.53:
			fx.arc(focus_point(),focus_point().lerp(locked_aim,.27),Color(.37,.69,.91,.35),.014,6,.085)

func status_suffix() -> String:
	if burn > 0.0: return "   ·   Горение"
	if frost > 0.0: return "   ·   Замедление"
	return ""

func take_hit(damage: float, element: String) -> void:
	if hp <= 0.0: return
	hp = maxf(0.0,hp-damage)
	aggressive = true
	if element == "fire": burn = maxf(burn,2.0)
	if element == "frost": frost = maxf(frost,2.4)
	if damage >= 22.0:
		hit_stun = .24 if element=="shock" else .13
		if element=="shock": windup = 0.0
	if hp <= 0.0: die()

func die() -> void:
	if dead_time > 0.0: return
	dead_time = .001
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	has_death_clip = _play(["death","die"],false)

func reset_enemy() -> void:
	global_position = home
	hp = capacity
	burn = 0
	frost = 0
	windup = 0
	hit_stun = 0
	attack_hold = 0
	tell_time = 0
	status_time = 0
	lunge = Vector3.ZERO
	cooldown = 0
	dead_time = 0
	aggressive = false
	collision_layer = 4
	collision_mask = 7
	model.rotation = Vector3.ZERO
	show()
	_play(["idle"],true)

func _physics_process(dt: float) -> void:
	if hp <= 0.0:
		dead_time += dt
		if not has_death_clip:
			model.rotation.z = move_toward(model.rotation.z,1.3,dt*4.0)
		if dead_time > 9.0: hide()
		return
	if battle.dead or battle.menu_open:
		velocity = Vector3.ZERO
		return
	status_time += dt
	if (burn>0 or frost>0) and status_time>.17:
		status_time = 0
		battle.fx.mote(focus_point()+Vector3(randf_range(-.20,.20),randf_range(-.22,.16),randf_range(-.20,.20)),
			Vector3.UP*.75 if burn>0 else Vector3.DOWN*.28, Color(1,.32,.045) if burn>0 else Color(.59,.87,1),.18,.37)
	if burn > 0:
		hp = maxf(0.0,hp-3.8*dt)
		if hp <= 0: die(); return
	burn = maxf(0,burn-dt)
	frost = maxf(0,frost-dt)
	cooldown = maxf(0,cooldown-dt)
	hit_stun = maxf(0,hit_stun-dt)
	attack_hold = maxf(0,attack_hold-dt)
	var player: CharacterBody3D = battle.player
	var delta := player.global_position-global_position
	var flat := Vector3(delta.x,0,delta.z)
	var distance := flat.length()
	var sees: bool = distance < 18.0 and battle.world_clear(focus_point(),player.global_position)
	if (sees and distance < (15.0 if kind == 2 else 11.0)): aggressive = true
	if distance > 29.0: aggressive = false; windup = 0
	var desired := Vector3.ZERO
	if aggressive and hit_stun <= 0:
		if distance > .02 and (kind!=2 or windup<=0 or windup>windup_total*.48):
			rotation.y = rotate_toward(rotation.y, atan2(flat.x,flat.z), 9*dt)
		if windup > 0:
			windup = maxf(0,windup-dt)
			var progress := 1.0-windup/windup_total
			if kind==2 and progress<.5: locked_aim = player.global_position
			_telegraph(progress,dt)
			if windup <= 0:
				if kind==2:
					battle.mage_shot(self,locked_aim)
				else:
					if distance <= RANGE[kind] and sees: battle.enemy_attack(self)
					lunge = flat.normalized()*(3.25 if kind==0 else 1.5)
					_play(["attack_melee","attack","punch"],false)
				cooldown = 1.5 if kind==0 else (1.85 if kind==1 else 2.45)
				attack_hold = .25
		elif attack_hold>0.0:
			desired = lunge*attack_hold/.25
		elif distance <= RANGE[kind] and sees and cooldown <= 0:
			windup_total = TELL[kind]
			windup = windup_total
			tell_time = 0
			locked_aim = player.global_position
			if kind==2:
				_play(["heal","attack"],false)
				battle.fx.sound("frost",focus_point(),.68)
			else: _play(["idle"],true)
		elif not sees or distance > RANGE[kind]*.87:
			desired = flat.normalized()*SPEED[kind]
		elif kind==2 and distance<4.2:
			desired = -flat.normalized()*1.8
	elif not aggressive:
		var back := home-global_position
		back.y = 0
		if back.length() > .55:
			desired = back.normalized()*1.5
			rotation.y = rotate_toward(rotation.y,atan2(desired.x,desired.z),dt*8)
	if windup<=0.0:
		model.rotation.x = move_toward(model.rotation.x,0.0,dt*1.6)
		model.rotation.y = move_toward(model.rotation.y,0.0,dt*2.7)
	if frost > 0: desired *= .48
	velocity.x = move_toward(velocity.x,desired.x,dt*21)
	velocity.z = move_toward(velocity.z,desired.z,dt*21)
	velocity.y -= dt*16
	move_and_slide()
	if kind==3: model.animate(dt,desired.length())
	if global_position.y < minf(-10.,home.y-12.): global_position = home; velocity = Vector3.ZERO
	if windup <= 0.0 and attack_hold <= 0.0:
		if desired.length() > .2: _play(["run","walk","jog"] if kind==0 else ["walk","run","jog"],true)
		else: _play(["idle"],true)
