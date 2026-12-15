extends Node3D
const Enemy = preload("res://scripts/PassEnemy.gd")
const Effects = preload("res://scripts/SpellFx.gd")
const HandPose = preload("res://scripts/SpellHands.gd")
const Projectile = preload("res://scripts/SpellProjectile.gd")
const COLOURS := {"fire":Color(1.0,.38,.075),"frost":Color(.65,.89,1.0),"shock":Color(.68,.57,1.0)}
const SPELLS := [
	{"name":"Flames","element":"fire","mode":"stream","dmg":23.0,"reach":8.0,"mana":9.0,"charge":.22,"weight":1.00},
	{"name":"Frostbite","element":"frost","mode":"stream","dmg":19.0,"reach":8.0,"mana":9.0,"charge":.29,"weight":1.00},
	{"name":"Sparks","element":"shock","mode":"stream","dmg":25.0,"reach":10.0,"mana":10.0,"charge":.18,"weight":1.00},
	{"name":"Firebolt","element":"fire","mode":"bolt","dmg":28.0,"reach":35.0,"mana":12.0,"speed":30.0,"charge":.37,"weight":1.00},
	{"name":"Ice Spike","element":"frost","mode":"bolt","dmg":30.0,"reach":36.0,"mana":13.0,"speed":35.0,"charge":.39,"weight":1.00},
	{"name":"Fireball","element":"fire","mode":"bolt","dmg":45.0,"reach":34.0,"mana":24.0,"speed":19.0,"radius":4.4,"charge":.55,"weight":1.35,"dual":true},
	{"name":"Chain Lightning","element":"shock","mode":"chain","dmg":45.0,"reach":25.0,"mana":25.0,"charge":.42,"weight":1.31},
	{"name":"Icy Spear","element":"frost","mode":"bolt","dmg":62.0,"reach":40.0,"mana":29.0,"speed":42.0,"charge":.54,"weight":1.55},
	{"name":"Fire Storm","element":"fire","mode":"nova","dmg":71.0,"reach":10.0,"mana":42.0,"charge":1.05,"weight":1.68,"dual":true},
	{"name":"Lightning Storm","element":"shock","mode":"beam","dmg":58.0,"reach":28.0,"mana":23.0,"charge":.81,"weight":1.72,"dual":true},
]
const MAX_HP := 100.0
const MAX_MP := 100.0
const STEP := .0833333
const SHOW_TIME := 3.2
const WORLD_MASK := 1
const FIGHT_MASK := 5
var player: CharacterBody3D
var world: Node3D
var camera: Camera3D
var spawn := Vector3.ZERO
var fx := Effects.new()
var enemies: Array[CharacterBody3D] = []
var missiles: Array[Dictionary] = []
var threats: Array[Dictionary] = []
var hp := MAX_HP
var mana := MAX_MP
var selected := 0
var cooldown := 0.0
var recovery := 0.0
var release_left := 0.0
var casting := false
var dead := false
var menu_open := false
var charge_time := 0.0
var fired := false
var pending_tap := false
var held := false
var active_spell := 0
var channeling := false
var next_tick := 0.0
var touch_cast := -1
var mouse_cast := false
var ui_fingers := {}
var last_target: CharacterBody3D
var target_linger := 0.0
var recently_oom := 0.0
var hostile_hit := 0.0
var hud: Control
var hp_bar: ProgressBar
var mp_bar: ProgressBar
var enemy_bar: ProgressBar
var enemy_label: Label
var hp_label: Label
var mp_label: Label
var cross: Label
var cast_button: Button
var picker: Button
var menu: PanelContainer
var revive_button: Button
var veil: ColorRect
var hint: Label
var fps_counter: Label
var fps_toggle: CheckButton
var fps_delay := 0.0
var head_bone: Skeleton3D
var hand_index := -1
var pose: SkeletonModifier3D

func _ready() -> void:
	world = get_parent() as Node3D
	player = world.get_node("Pilgrim") as CharacterBody3D
	camera = player.get_node("Orbit/Arm/View") as Camera3D
	spawn = player.global_position
	add_child(fx)
	var skeletons := player.find_children("*","Skeleton3D",true,false)
	if not skeletons.is_empty():
		head_bone = skeletons[0]
		hand_index = head_bone.find_bone("hand_R")
		pose = HandPose.new()
		head_bone.add_child(pose)
		pose.palms.connect(_attach_magic)
	for entry in [Vector3(-1.0,0,-8.6),Vector3(1.9,0,-13.6),Vector3(-.9,1,-20.3),
		Vector3(1.1,2,-29.0),Vector3(-1.9,1,-40.0),Vector3(.4,2,-50.0)]:
		var mob := Enemy.new()
		var z: float = entry.z
		var x: float = world.trail(z)+entry.x
		add_child(mob)
		mob.setup(int(entry.y),Vector3(x,world.altitude(x,z)+(.35 if entry.y==0 else .87),z),self)
		enemies.append(mob)
	_build_ui()

func _attach_magic(right: Vector3,left: Vector3) -> void:
	if not player.first and not menu_open and not dead: fx.attach(right,left)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED]:
		touch_cast = -1
		mouse_cast = false
		ui_fingers.clear()
		_cancel_cast()

func _cancel_cast() -> void:
	if pose != null: pose.relax()
	fx.stop()
	held = false
	casting = false
	channeling = false
	pending_tap = false
	charge_time = 0.0
	fired = false

func _set_cast(value: bool) -> void:
	held = value
	if not value:
		# A quick tap casts a bolt after the wind-up. Channels and master
		# spells can be aborted, rather than charging after a finger is lifted.
		if pending_tap and not fired and not dead and not menu_open: return
		_cancel_cast()
		return
	if dead or menu_open or casting: return
	casting = true
	channeling = false
	active_spell = selected
	pending_tap = selected in [3,4,5,6,7]
	charge_time = 0.0
	fired = false
	next_tick = 0.0

func handle_input(e: InputEvent) -> bool:
	if e is InputEventKey and not e.echo:
		if e.keycode == KEY_F:
			_set_cast(e.pressed); return true
		if e.pressed and e.keycode in [KEY_TAB, KEY_ESCAPE]:
			if not dead: _toggle_menu()
			return true
		if e.pressed and e.keycode == KEY_R and dead: respawn(); return true
		if e.pressed and e.keycode >= KEY_0 and e.keycode <= KEY_9:
			_choose((int(e.keycode)-KEY_0+9)%10); return true
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.device == InputEvent.DEVICE_ID_EMULATION:
		# The FPS option handles direct touch, so don't also toggle on its emulated mouse event.
		if menu_open and fps_toggle.get_global_rect().has_point(e.position):
			get_viewport().set_input_as_handled()
			return true
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.device != InputEvent.DEVICE_ID_EMULATION:
		if mouse_cast and not e.pressed:
			mouse_cast = false
			_set_cast(false)
			return true
		if e.pressed and not dead and not menu_open:
			if picker.get_global_rect().has_point(e.position):
				_toggle_menu()
				return true
			if cast_button.get_global_rect().has_point(e.position):
				mouse_cast = true
				_set_cast(true)
				return true
	if e is InputEventMouseMotion and mouse_cast: return true
	if e is InputEventScreenTouch:
		var id: int = e.index
		if e.pressed and not e.canceled:
			if menu_open and fps_toggle.get_global_rect().has_point(e.position):
				ui_fingers[id] = 3
				get_viewport().set_input_as_handled()
				return true
			if dead or menu_open:
				# GUI dispatch remains enabled for the spell list and the respawn button.
				ui_fingers[id] = 0
				return true
			if picker.get_global_rect().has_point(e.position):
				ui_fingers[id] = 1
				_toggle_menu()
				return true
			if cast_button.get_global_rect().has_point(e.position) and touch_cast < 0:
				touch_cast = id
				ui_fingers[id] = 2
				_set_cast(true)
				return true
		elif ui_fingers.has(id):
			if ui_fingers[id]==3:
				if not e.canceled and menu_open and fps_toggle.get_global_rect().has_point(e.position):
					fps_toggle.button_pressed = not fps_toggle.button_pressed
				get_viewport().set_input_as_handled()
			if id == touch_cast:
				touch_cast = -1
				_set_cast(false)
			ui_fingers.erase(id)
			return true
	if e is InputEventScreenDrag and (menu_open or dead or ui_fingers.has(e.index)): return true
	return menu_open or dead

func _ray(a: Vector3,b: Vector3,mask: int = FIGHT_MASK, ignore: Array[RID] = [], inside: bool = false) -> Dictionary:
	if a.distance_squared_to(b)<.00001: return {}
	var skip: Array[RID] = [player.get_rid()]
	skip.append_array(ignore)
	var query := PhysicsRayQueryParameters3D.create(a,b,mask,skip)
	query.hit_from_inside = inside
	return get_world_3d().direct_space_state.intersect_ray(query)

func world_clear(a: Vector3,b: Vector3) -> bool:
	return _ray(a,b,WORLD_MASK).is_empty()

func _camera_point(distance: float) -> Dictionary:
	var center := get_viewport().get_visible_rect().get_center()
	var origin := camera.project_ray_origin(center)
	var direction := camera.project_ray_normal(center)
	var result := _ray(origin,origin+direction*(distance+4.0))
	return {"point":result.get("position",origin+direction*(distance+4.0)), "target":result.get("collider")}

func _hand() -> Vector3:
	if head_bone != null and hand_index >= 0 and not player.first:
		if pose != null and pose.has_pose : return pose.hand_world
		return head_bone.to_global(head_bone.get_bone_global_pose(hand_index).origin)
	var basis := camera.global_basis
	return player.global_position+Vector3.UP*.43+basis.x*.27-basis.z*.45

func _battle_hand() -> Vector3:
	if pose != null and pose.has_pose and not player.first: return pose.physics_hand
	return _hand()

func _aim(distance: float) -> Dictionary:
	var origin := _battle_hand()
	var visual := _hand()
	if pose != null and not player.first and is_equal_approx(pose.clock,1.0):
		origin = pose.contact(false,true)
		visual = pose.contact()
		if active_spell in [5,9]:
			origin = origin.lerp(pose.contact(true,true),.5)
			visual = visual.lerp(pose.contact(true),.5)
	var view := _camera_point(distance)
	var desired: Vector3 = view.point
	var exact: Variant = view.target
	if not _enemy(exact):
		var best := .29
		var forward := -camera.global_basis.z
		for mob in enemies:
			if mob.hp <= 0.0 or origin.distance_to(mob.focus_point())>distance: continue
			var look: Vector3 = (mob.focus_point()-camera.global_position).normalized()
			if forward.dot(look) <= .8: continue
			var error := forward.cross(look).length()+.005*origin.distance_to(mob.focus_point())
			if error < best and world_clear(origin,mob.focus_point()):
				desired = mob.focus_point()
				best = error
	var end := origin + (desired-origin).normalized()*minf(distance,origin.distance_to(desired)+.3)
	var hit := _ray(origin,end)
	return {"start":origin, "visual":visual, "point":hit.get("position",end), "target":hit.get("collider")}

func _enemy(value: Variant) -> bool:
	return value is CharacterBody3D and is_instance_valid(value) and value in enemies and value.hp>0

func _mark(mob: CharacterBody3D) -> void:
	last_target = mob
	target_linger = SHOW_TIME

func _hurt_enemy(mob: CharacterBody3D, damage: float, element: String) -> void:
	if not _enemy(mob): return
	mob.take_hit(damage,element)
	_mark(mob)

func _hurt_area(at: Vector3, radius: float, damage: float, element: String, edge_strength: float) -> void:
	for mob in enemies:
		if mob.hp <= 0: continue
		var d: float = at.distance_to(mob.focus_point())
		if d <= radius and world_clear(at,mob.focus_point()):
			_hurt_enemy(mob,damage*lerpf(1.0,edge_strength,d/radius),element)

func _spend(amount: float) -> bool:
	if mana+.0001<amount:
		recently_oom = .45
		return false
	mana = maxf(0,mana-amount)
	recovery = .85
	return true

func _launch(spell: Dictionary, aim: Dictionary) -> void:
	if missiles.size() >= 12: return
	var origin: Vector3 = aim.start
	var goal: Vector3 = aim.point
	# Intercept lateral motion instead of aiming at the front of an enemy's
	# old hitbox. The projectile never homes and still stops on world geometry.
	if _enemy(aim.target):
		var mob: CharacterBody3D = aim.target
		var offset: Vector3 = mob.focus_point()-origin
		var velocity := Vector3(mob.velocity.x,0,mob.velocity.z)
		var k: float = spell.speed*spell.speed-velocity.length_squared()
		var radial := offset.dot(velocity)
		var travel := (radial+sqrt(maxf(0.,radial*radial+k*offset.length_squared())))/maxf(1.,k)
		var predicted: Vector3 = mob.focus_point()+velocity*minf(.50,travel)
		if world_clear(origin,predicted): goal = predicted
	var direction := (goal-origin).normalized()
	if direction == Vector3.ZERO: direction = -camera.global_basis.z
	var effect := Projectile.new()
	effect.configure(spell,direction)
	add_child(effect)
	if spell.name=="Icy Spear": effect.visual_offset=aim.visual-origin
	effect.global_position = origin+effect.visual_offset
	missiles.append({"spell":spell,"p":origin,"v":effect.speed,"left":spell.reach,"mesh":effect})

func _impact(spell: Dictionary, at: Vector3, target: Variant, direction: Vector3, normal := Vector3.ZERO) -> void:
	var radius: float = spell.get("radius",0.0)
	var colour: Color = COLOURS[spell.element]
	if radius>0:
		_hurt_area(at-direction*.13,radius,spell.dmg,spell.element,.48)
	elif _enemy(target):
		_hurt_enemy(target,spell.dmg,spell.element)
	if spell.name=="Fireball":
		fx.fire_signatures.fireball(at,direction,radius,normal,fx)
	elif spell.name=="Icy Spear":
		fx.impact(at,colour,spell.element,1.1,direction)
	else:
		fx.impact(at,colour,spell.element,maxf(.7,radius),direction)
	_audio("hit",at,.73 if radius>0 else (1.48 if spell.element=="frost" else 1.18))
	if radius>0.0: _audio("fire",at,.71)
	elif spell.element=="frost": _audio("frost",at,1.34)

func _advance_missiles(dt: float) -> void:
	for i in range(missiles.size()-1,-1,-1):
		var p := missiles[i]
		var step: Vector3 = p.v*dt
		var stop: bool = step.length() >= p.left
		var endpoint: Vector3 = p.p + step.limit_length(p.left)
		# A charging enemy may cross the end of the previous sweep before
		# this physics tick. Include starting contacts to prevent tunnelling.
		var hit := _ray(p.p,endpoint,FIGHT_MASK,[],true)
		if not hit.is_empty():
			_impact(p.spell,hit.position,hit.collider,step.normalized(),hit.normal)
			stop = true
		elif stop and p.spell.has("radius"):
			_impact(p.spell,endpoint,null,step.normalized())
		if stop:
			p.mesh.queue_free()
			missiles.remove_at(i)
		else:
			p.left -= step.length()
			p.mesh.travel(dt,p.p,endpoint,fx)
			p.p = endpoint
			missiles[i] = p

func _chain(aim: Dictionary, spell: Dictionary) -> void:
	var colour: Color = COLOURS.shock
	fx.lightning(aim.start,aim.point,colour,spell.weight)
	if not _enemy(aim.target): return
	var at: Vector3 = aim.point
	var target: CharacterBody3D = aim.target
	var visited: Array[CharacterBody3D] = []
	var power: float = spell.dmg
	for jump in 4:
		if target == null: break
		_hurt_enemy(target,power,"shock")
		visited.append(target)
		fx.burst(at,colour,.67,"shock")
		var best := 7.25
		target = null
		for mob in enemies:
			var d: float = at.distance_to(mob.focus_point())
			if mob.hp>0 and not mob in visited and d<best and world_clear(at,mob.focus_point()):
				best = d
				target = mob
		if target != null:
			fx.lightning(at,target.focus_point(),colour,1.14)
			at = target.focus_point()
		power *= .74

func _nova(aim: Dictionary, spell: Dictionary) -> void:
	var at := player.global_position
	var c: Color = COLOURS.fire
	_hurt_area(at,spell.reach,spell.dmg,"fire",.38)
	var base := at+Vector3.DOWN*.62
	fx.burst(base,c,1.4,"fire")
	fx.flash(base,c,4.6)
	fx.fire_signatures.nova(base,spell.reach,world)
	_audio("hit",aim.start,.52)
	_audio("fire",aim.start,.56)

func _audio(sound: String, at: Vector3, pitch := 1.0) -> void:
	fx.sound(sound,at,pitch)

func _use(dt: float) -> void:
	if not casting: return
	var spell: Dictionary = SPELLS[active_spell]
	var element: String = spell.element
	var mode: String = spell.mode
	var charge: float = spell.charge
	var continuous := mode in ["stream","beam"]
	var colour: Color = COLOURS[element]
	if cooldown>0.0 or fired: return
	var prev := charge_time
	charge_time += dt
	if prev==0.0:
		fx.sound(element,_battle_hand(),.67 if charge>.5 else .91,-5.)
		fx.prepare(element,colour,spell.get("dual",false),spell.name)
		if pose != null: pose.begin(spell.name,continuous)
	if pose != null and prev<charge: pose.clock = minf(charge_time/charge,1.0)
	if charge_time < charge:
		fx.strength = charge_time/charge
		var at := _hand()
		if fmod(charge_time,.042)<dt:
			fx.prime(at,colour,element,charge_time/charge)
			if pose != null and pose.has_pose and spell.get("dual",false) and not player.first:
				fx.prime(pose.off_hand_world,colour,element,charge_time/charge)
		return
	if continuous:
		if not held or not _spend(spell.mana*dt):
			_cancel_cast()
			return
		channeling = true
		next_tick -= dt
		if next_tick > .0001: return
		next_tick += STEP
		var aim := _aim(spell.reach)
		fx.stream(aim.start,aim.point,colour,element,spell.weight)
		if fmod(charge_time-charge,.43)<STEP: fx.sound(element,aim.start,.74 if mode=="beam" else 1.09,-1.5)
		if _enemy(aim.target):
			_hurt_enemy(aim.target,spell.dmg*STEP,element)
			if fmod(charge_time,.24)<STEP: fx.burst(aim.point,colour,.36,element)
	elif _spend(spell.mana):
		fired = true
		pending_tap = false
		release_left = .88 if mode=="nova" else .56
		cooldown = .60 if mode=="nova" else .375
		var aim := _aim(spell.reach)
		fx.release(aim.visual if spell.name=="Icy Spear" else aim.start,colour,element,spell.get("dual",false))
		_audio(element,aim.start,1.14 if charge<.45 else .78)
		match mode:
			"bolt": _launch(spell,aim)
			"chain": _chain(aim,spell)
			"nova": _nova(aim,spell)
		if mode=="chain": fx.sound("shock",aim.point,.63,-2.0)
		if not held: _cancel_cast()
	else: _cancel_cast()

func mage_shot(mob: CharacterBody3D, aim: Vector3) -> void:
	if dead or threats.size()>=4: return
	var origin: Vector3 = mob.focus_point()+mob.global_basis.z*.48+Vector3.UP*.12
	var line := (aim-origin).normalized()
	if line.length_squared()<.1: return
	threats.append({"p":origin,"v":line*13.0,"left":1.20})
	fx.lightning(mob.focus_point(),origin+line*.35,Color(.25,.69,.99),.65)
	_audio("frost",origin,.89)

func _advance_threats(dt: float) -> void:
	for i in range(threats.size()-1,-1,-1):
		var shot := threats[i]
		var at: Vector3 = shot.p
		var next: Vector3 = at+shot.v*dt
		shot.left -= dt
		if not world_clear(at,next) or shot.left<=0.0:
			fx.impact(at,Color(.34,.75,.99),"frost",.38,shot.v.normalized())
			threats.remove_at(i)
			continue
		var target := Geometry3D.get_closest_point_to_segment(player.global_position,at,next)
		if target.distance_to(player.global_position)<.59:
			_player_hit(15.0)
			fx.burst(target,Color(.35,.76,.98),.5,"frost")
			threats.remove_at(i)
			continue
		shot.p = next
		if Engine.get_physics_frames()%2==0:
			fx.arc(at-shot.v.normalized()*.20,next,Color(.57,.84,.96),.043,1,.087)
			fx.mote(next,Vector3.UP*.36,Color(.44,.77,.98),.30,.26)

func enemy_attack(mob: CharacterBody3D) -> void:
	if mob.kind==2: mage_shot(mob,player.global_position)
	else:
		_audio("hit",player.global_position,1.51 if mob.kind==0 else .98)
		_player_hit(9.0 if mob.kind==0 else 14.0)

func _player_hit(amount: float) -> void:
	if dead: return
	hp = maxf(0,hp-amount)
	hostile_hit = .30
	if hp <= 0:
		dead = true
		_cancel_cast()
		if pose != null: pose.clear()
		player.fall()
		player.travel = Vector3.ZERO
		player.steer = Vector2.ZERO
		player.move_id = -1
		player.look_id = -1
		player.stick_display.queue_redraw()
		revive_button.show()
		veil.show()
		cast_button.hide()
		picker.hide()

func respawn() -> void:
	hp = MAX_HP
	mana = MAX_MP
	dead = false
	_cancel_cast()
	if pose != null: pose.clear()
	fx.clear()
	player.stand_up()
	release_left = 0.0
	menu_open = false
	last_target = null
	target_linger = 0
	recently_oom = 0
	hostile_hit = 0
	cooldown = 0
	recovery = 0
	touch_cast = -1
	mouse_cast = false
	ui_fingers.clear()
	player.global_position = spawn
	player.velocity = Vector3.ZERO
	player.travel = Vector3.ZERO
	for mob in enemies: mob.reset_enemy()
	for p in missiles: p.mesh.queue_free()
	missiles.clear()
	threats.clear()
	revive_button.hide()
	veil.hide()
	cast_button.show()
	picker.show()
	_update_ui()

func _process(dt: float) -> void:
	if not is_instance_valid(fps_counter) or not fps_counter.visible: return
	fps_delay -= dt
	if fps_delay>0.: return
	fps_delay = .33
	var value := "%d FPS" % Engine.get_frames_per_second()
	if value!=fps_counter.text: fps_counter.text = value

func _fps_safe_inset() -> void:
	if not OS.has_feature("mobile"): return
	# Android's display safe area is in pixels, while the stretched HUD is not.
	var win := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if win.x<=0. or win.y<=0. or not safe.has_area(): return
	var content_scale := hud.size/win
	var right := maxf(0.,win.x-safe.end.x)*content_scale.x
	var top := maxf(0.,safe.position.y)*content_scale.y
	fps_counter.offset_left = -103.-right
	fps_counter.offset_right = -24.-right
	fps_counter.offset_top = 16.+top
	fps_counter.offset_bottom = 38.+top

func _set_fps_visible(state: bool) -> void:
	fps_counter.visible = state
	fps_delay = 0.

func _physics_process(dt: float) -> void:
	if not dead and not menu_open:
		cooldown = maxf(0,cooldown-dt)
		recovery = maxf(0,recovery-dt)
		release_left = maxf(0,release_left-dt)
		hostile_hit = maxf(0,hostile_hit-dt)
		recently_oom = maxf(0,recently_oom-dt)
		if not casting and recovery<=0: mana = minf(MAX_MP,mana+12.0*dt)
		if pose != null:
			pose.advance(dt,asin(clampf(-camera.global_basis.z.y,-1.0,1.0)),player.travel.length())
		_advance_missiles(dt)
		_use(dt)
		_advance_threats(dt)
		fx.update_battle_visuals(dt)
		target_linger = maxf(0,target_linger-dt)
		if not casting and Engine.get_physics_frames()%6 == 0:
			var view := _camera_point(26.0)
			if _enemy(view.target): _mark(view.target)

	_update_ui()

func _frame(fill: Color,border: Color,radius := 4) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	return s

func _bar(colour: Color, pixels: Vector2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = pixels
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background",_frame(Color(.025,.027,.03,.87),Color(.59,.55,.44,.74),3))
	bar.add_theme_stylebox_override("fill",_frame(colour,colour.lightened(.23),3))
	return bar

func _label(text: String, size: int = 17) -> Label:
	var out := Label.new()
	out.text = text
	out.add_theme_font_size_override("font_size",size)
	out.add_theme_color_override("font_outline_color",Color(.04,.04,.05,.92))
	out.add_theme_constant_override("outline_size",5)
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return out

func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size",19)
	b.add_theme_color_override("font_color",Color(.91,.88,.79))
	b.add_theme_stylebox_override("normal",_frame(Color(.047,.050,.058,.88),Color(.52,.47,.35,.92)))
	b.add_theme_stylebox_override("hover",_frame(Color(.092,.10,.118,.96),Color(.76,.67,.49)))
	b.add_theme_stylebox_override("pressed",_frame(Color(.15,.16,.20,.96),Color(.9,.77,.52)))
	return b

func _at(c: Control, anchor: Vector2, bounds: Rect2) -> void:
	hud.add_child(c)
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.anchor_left = anchor.x
	c.anchor_right = anchor.x
	c.anchor_top = anchor.y
	c.anchor_bottom = anchor.y
	c.offset_left = bounds.position.x
	c.offset_right = bounds.end.x
	c.offset_top = bounds.position.y
	c.offset_bottom = bounds.end.y

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	hud = Control.new()
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bars := VBoxContainer.new()
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars.add_theme_constant_override("separation",3)
	_at(bars,Vector2.ZERO,Rect2(26,21,250,70))
	hp_bar = _bar(Color(.60,.14,.12),Vector2(198,11))
	mp_bar = _bar(Color(.13,.33,.60),Vector2(198,11))
	hp_label = _label("Здоровье 100",15)
	mp_label = _label("Мана 100",15)
	for c in [hp_label,hp_bar,mp_label,mp_bar]: bars.add_child(c)
	var target := VBoxContainer.new()
	target.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_at(target,Vector2(.5,0),Rect2(-148,14,296,49))
	enemy_label = _label("",18)
	enemy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	enemy_bar = _bar(Color(.69,.17,.13),Vector2(290,10))
	target.add_child(enemy_label)
	target.add_child(enemy_bar)
	cross = _label("·",27)
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_at(cross,Vector2(.5,.5),Rect2(-15,-18,30,36))
	cast_button = _button("МАГИЯ")
	_at(cast_button,Vector2.ONE,Rect2(-151,-162,124,104))
	cast_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picker = _button("Flames   ▾")
	_at(picker,Vector2.ONE,Rect2(-364,-93,199,53))
	picker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fps_counter = _label("FPS",15)
	fps_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fps_counter.add_theme_color_override("font_color",Color(.79,.81,.76,.93))
	_at(fps_counter,Vector2(1.,0.),Rect2(-103,16,79,22))
	hud.resized.connect(_fps_safe_inset)
	_fps_safe_inset()
	hint = _label("",17)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_at(hint,Vector2(.5,1),Rect2(-200,-43,400,32))
	veil = ColorRect.new()
	hud.add_child(veil)
	veil.color = Color(.13,.027,.02,.58)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.hide()
	revive_button = _button("Вы погибли   ·   Возродиться")
	_at(revive_button,Vector2(.5,.5),Rect2(-201,-28,402,56))
	revive_button.pressed.connect(respawn)
	revive_button.hide()
	menu = PanelContainer.new()
	menu.add_theme_stylebox_override("panel",_frame(Color(.035,.042,.053,.97),Color(.57,.50,.35),5))
	_at(menu,Vector2(.5,.5),Rect2(-312,-205,624,410))
	var pad := MarginContainer.new()
	for side in ["top","bottom","left","right"]: pad.add_theme_constant_override("margin_"+side,17)
	menu.add_child(pad)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation",8)
	pad.add_child(column)
	var heading := HBoxContainer.new()
	column.add_child(heading)
	var caption := _label("РАЗРУШЕНИЕ   /   ВЫБОР ЗАКЛИНАНИЯ",20)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(caption)
	fps_toggle = CheckButton.new()
	fps_toggle.text = "FPS"
	fps_toggle.focus_mode = Control.FOCUS_NONE
	fps_toggle.button_pressed = true
	fps_toggle.toggled.connect(_set_fps_visible)
	heading.add_child(fps_toggle)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",15)
	grid.add_theme_constant_override("v_separation",6)
	column.add_child(grid)
	for row in 5:
		for col in 2:
			var index := row+col*5
			var spell: Dictionary = SPELLS[index]
			var tail := " / с" if spell.mode in ["stream","beam"] else ""
			var b := _button("%s   ·   %d%s" % [spell.name,int(spell.mana),tail])
			b.custom_minimum_size = Vector2(280,47)
			b.add_theme_color_override("font_color",COLOURS[spell.element].lerp(Color.WHITE,.43))
			b.pressed.connect(_choose.bind(index))
			grid.add_child(b)
	var close := _button("Назад")
	close.custom_minimum_size.y = 42
	close.pressed.connect(_toggle_menu)
	column.add_child(close)
	menu.hide()
	_update_ui()

func _choose(index: int) -> void:
	if dead: return
	selected = index
	_cancel_cast()
	if menu_open: _toggle_menu()
	_update_ui()

func _toggle_menu() -> void:
	if dead: return
	menu_open = not menu_open
	menu.visible = menu_open
	_cancel_cast()
	player.steer = Vector2.ZERO
	player.move_id = -1
	player.look_id = -1
	player.stick_display.queue_redraw()
	_update_ui()

func _update_ui() -> void:
	if hud == null: return
	var spell: Dictionary = SPELLS[selected]
	hp_bar.value = hp
	mp_bar.value = mana
	hp_label.text = "Здоровье  %d" % ceili(hp)
	mp_label.text = "Мана  %d" % floori(mana)
	picker.text = "%s   ▾" % spell.name
	cast_button.text = ["ОГОНЬ","ЛЁД","МОЛНИЯ"][["fire","frost","shock"].find(spell.element)]
	cast_button.add_theme_color_override("font_color",COLOURS[spell.element].lightened(.35))
	cast_button.modulate.a = .56 if recently_oom>0 else 1.0
	cross.modulate = Color(1,.45,.34) if hostile_hit>0 else (COLOURS[spell.element].lightened(.5) if casting else Color.WHITE)
	cross.visible = not dead and not menu_open
	var show_target := is_instance_valid(last_target) and target_linger>0 and not menu_open and not dead
	enemy_label.visible = show_target
	enemy_bar.visible = show_target
	if show_target:
		var result := "   ·   Побеждена" if last_target==world.guardian else "   ·   Побеждён"
		enemy_label.text = last_target.title+(result if last_target.hp<=0 else last_target.status_suffix())
		enemy_bar.value = 100.0*last_target.hp/last_target.capacity
	var charge: float = spell.get("charge",0.0)
	hint.text = ("Недостаточно маны" if recently_oom>0 else "Подготовка  %d%%" % int(charge_time/maxf(charge,.01)*100)) if (
		not dead and not menu_open and (recently_oom>0 or (casting and charge_time<charge))) else ""
