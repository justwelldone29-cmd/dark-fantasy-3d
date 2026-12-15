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
var hit_stun := 0.0
var aggressive := false
var dead_time := 0.0
var has_death_clip := false
var model: Node3D
var animation: AnimationPlayer
var attack_hold := 0.0
var body: CollisionShape3D
var battle: Node3D
const TITLES := ["Серый волк","Скелет","Враждебный маг"]
const HP := [44.0,66.0,76.0]
const SPEED := [4.6,2.4,2.65]
const RANGE := [1.50,1.58,12.0]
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
	shape.radius = .34 if kind == 0 else .30
	shape.height = .96 if kind == 0 else 1.64
	body.shape = shape
	add_child(body)
	var path := "res://art/combat/%s.glb" % PATHS[kind]
	if ResourceLoader.exists(path):
		model = (load(path) as PackedScene).instantiate()
	else:
		var mesh := MeshInstance3D.new()
		mesh.mesh = CapsuleMesh.new()
		model = mesh
	add_child(model)
	# Scale the imported models to the same grounded height as their hit boxes.
	var bounds := visual_bounds(model)
	if bounds.size.y > .001:
		var height := .90 if kind==0 else 1.68
		model.scale = Vector3.ONE*(height/bounds.size.y)
		model.position.y = -bounds.position.y*model.scale.y-shape.height*.5
	var a := model.find_children("*","AnimationPlayer",true,false)
	if not a.is_empty(): animation = a[0]
	_play(["idle","Idle","Idle_Loop"], true)

func visual_bounds(root: Node3D) -> AABB:
	var box := AABB()
	var valid := false
	var meshes := root.find_children("*","MeshInstance3D",true,false)
	if root is MeshInstance3D: meshes.append(root)
	for item in meshes:
		var mesh := item as MeshInstance3D
		if mesh.mesh == null: continue
		var b := root.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = box.merge(b) if valid else b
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
	return global_position + Vector3.UP*(.03 if kind==0 else .26)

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
	if element == "shock" and damage >= 21.0:
		hit_stun = .22
		windup = 0.0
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
	cooldown = 0
	dead_time = 0
	aggressive = false
	collision_layer = 4
	collision_mask = 7
	model.rotation.z = 0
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
		if distance > .02:
			rotation.y = rotate_toward(rotation.y, atan2(flat.x,flat.z), 9*dt)
		if windup > 0:
			windup = maxf(0,windup-dt)
			if windup <= 0:
				if distance <= RANGE[kind] and sees: battle.enemy_attack(self)
				cooldown = 1.5 if kind==0 else (1.85 if kind==1 else 2.45)
				attack_hold = .22
		elif distance <= RANGE[kind] and sees and cooldown <= 0:
			windup = .35 if kind == 0 else .62
			if kind==2: _play(["heal","attack","punch"],false)
			else: _play(["attack_melee","attack","punch"],false)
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
	if frost > 0: desired *= .48
	velocity.x = move_toward(velocity.x,desired.x,dt*21)
	velocity.z = move_toward(velocity.z,desired.z,dt*21)
	velocity.y -= dt*16
	move_and_slide()
	if global_position.y < -10.0: global_position = home; velocity = Vector3.ZERO
	if windup <= 0.0 and attack_hold <= 0.0:
		if desired.length() > .2: _play(["run","walk","jog"] if kind==0 else ["walk","run","jog"],true)
		else: _play(["idle"],true)
