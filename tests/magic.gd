extends SceneTree

var failures := 0
var game: Node3D
var battle: Node3D
var hero: CharacterBody3D
var focus: CharacterBody3D

func _initialize() -> void: _run.call_deferred()

func check(ok: bool, label: String) -> void:
	if ok: print("OK  ",label)
	else:
		failures += 1
		push_error(label)

func wait_steps(n: int) -> void:
	for i in n: await physics_frame

func key(code: Key, press: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = press
	root.push_input(event,true)

func touch(pos: Vector2, id: int, press: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = id
	event.position = pos
	event.pressed = press
	root.push_input(event,true)

func place(mob: CharacterBody3D, x: float, z: float) -> void:
	mob.reset_enemy()
	mob.global_position = Vector3(x,game.altitude(x,z)+(.305 if mob.kind==0 else .84),z)
	mob.set_physics_process(false)
	mob.hp = 120.0

func arrange() -> void:
	battle.respawn()
	hero.global_position = Vector3(0,game.altitude(0,10)+.91,10)
	for i in battle.enemies.size():
		var mob: CharacterBody3D = battle.enemies[i]
		mob.set_physics_process(false)
		mob.global_position = Vector3(26+i,10,26)
	hero.head.rotation = Vector3(-.14,0,0)
	hero.first = true
	hero.actor.hide()
	hero.get_node("Orbit/Arm").spring_length = 0
	hero.get_node("Orbit/Arm").position.x = 0
	place(focus,.0,5.4)
	await wait_steps(8)

func _run() -> void:
	game = preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	hero = game.get_node("Pilgrim")
	battle = game.get_node("Magic")
	focus = battle.enemies[0]
	await wait_steps(14)
	check(battle.enemies.size()==6 and battle.SPELLS.size()==10,"six enemies and ten spells on the existing pass")
	# Sample the same standing idle pose as setup; the first WAKE/run transition
	# differs across the 4.5 and 4.7 mixers and can put one foot mid-stride.
	var test_wolf: CharacterBody3D = battle.enemies[0]
	test_wolf.animation.play("idle",0.0)
	test_wolf.animation.seek(.05,true)
	var silhouette: AABB = test_wolf.visual_bounds(test_wolf.model)
	check(silhouette.size.y>.38 and silhouette.size.y<.77 and
		maxf(silhouette.size.x,silhouette.size.z)<1.32 and absf(silhouette.position.y+.305)<.15,
		"wolf's deformed idle mesh stays small and its paws are near the floor of its hit box (%s)"%silhouette)
	for i in battle.enemies.size():
		check(battle.enemies[i].animation!=null,"imported enemy model and clips "+str(i))
	for index in 10:
		await arrange()
		var second: CharacterBody3D = battle.enemies[1]
		if index in [5,6,8]: place(second,1.8,5.8)
		key(KEY_0 if index==9 else KEY_1+index,true)
		var hp0: float = focus.hp
		check(battle.selected == index,"keyboard selection "+str(index))
		key(KEY_F,true)
		await wait_steps(86 if index in [8,9] else 52)
		key(KEY_F,false)
		var spell: Dictionary = battle.SPELLS[index]
		check(focus.hp < hp0 and battle.mana < 100.0,"%s hits and spends mana (%.1f HP, %.1f MP)" %[spell.name,focus.hp,battle.mana])
		if spell.element=="fire": check(focus.burn>0.0,spell.name+" applies burning")
		if spell.element=="frost": check(focus.frost>0.0,spell.name+" slows")
		if index in [5,6,8]: check(second.hp<120.0,spell.name+" damages a second target")
	await arrange()
	hero.first = false
	hero.actor.show()
	hero.get_node("Orbit/Arm").spring_length = 3.8
	await wait_steps(8)
	var resting_hand: Vector3 = battle._hand()-hero.global_position
	key(KEY_3,true)
	key(KEY_F,true)
	await wait_steps(30)
	var aiming_hand: Vector3 = battle._hand()-hero.global_position
	print("pose ",battle.pose.has_pose," hand offset ",resting_hand.distance_to(aiming_hand))
	check(battle.pose.has_pose and resting_hand.distance_to(aiming_hand)>.09,"upper-body casting animation moves the hand in third person")
	key(KEY_F,false)
	await arrange()
	var menu_at: Vector2 = battle.picker.get_global_rect().get_center()
	touch(menu_at,2,true)
	touch(menu_at,2,false)
	check(battle.menu_open and not battle.casting,"touch opens menu without moving the camera")
	var menu_target: Button
	for n in battle.menu.find_children("*","Button",true,false):
		if String(n.text).begins_with("Sparks"): menu_target = n
	menu_target.pressed.emit()
	check(not battle.menu_open and battle.selected==2,"spell menu selects a spell")
	var cast_at: Vector2 = battle.cast_button.get_global_rect().get_center()
	touch(cast_at,2,true)
	await wait_steps(20)
	touch(cast_at,2,false)
	check(focus.hp<120.0 and battle.touch_cast==-1 and hero.look_id==-1 and not battle.casting,"touch cast deals damage and releases without grabbing camera")
	var reduced: float = battle.mana
	await wait_steps(80)
	check(battle.mana>reduced,"mana recovers once casting stops")
	await arrange()
	key(KEY_4,true)
	key(KEY_F,true)
	await wait_steps(2)
	key(KEY_F,false)
	await wait_steps(38)
	check(focus.hp<120.0 and battle.mana<100.0,"short touch/keyboard taps finish a bolt's wind-up")
	await arrange()
	key(KEY_9,true)
	key(KEY_F,true)
	await wait_steps(12)
	key(KEY_F,false)
	await wait_steps(75)
	check(focus.hp==120.0 and battle.mana==100.0,"releasing a master cast during preparation aborts it without spending mana")
	await arrange()
	var mage: CharacterBody3D = battle.enemies[3]
	place(mage,0.0,5.4)
	battle.mage_shot(mage,hero.global_position)
	check(battle.threats.size()==1 and battle.hp==100.0,"mage releases a projectile rather than instantly damaging the player")
	hero.global_position.x += 1.8
	await wait_steps(46)
	check(battle.hp==100.0,"sidestepping the mage's aimed projectile avoids damage")
	await arrange()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3,3,.15)
	shape.shape = box
	wall.add_child(shape)
	game.add_child(wall)
	wall.position=Vector3(0,hero.position.y,7.6)
	await wait_steps(4)
	key(KEY_4,true)
	key(KEY_F,true)
	await wait_steps(40)
	key(KEY_F,false)
	check(focus.hp==120.0,"wall intercepts a fast projectile")
	wall.queue_free()
	await arrange()
	var before := focus.global_position
	focus.set_physics_process(true)
	await wait_steps(42)
	check(focus.aggressive and focus.global_position.distance_to(before)>.35,"wolf detects and pursues the player")
	await wait_steps(110)
	check(battle.hp < 100.0,"wolf attacks at close range")
	for i in 15: battle.enemy_attack(focus)
	check(battle.dead and battle.revive_button.visible,"player dies and gets a revive control")
	key(KEY_R,true)
	check(not battle.dead and battle.hp==100 and battle.mana==100,"revive resets resources")
	focus.take_hit(200.0,"fire")
	check(focus.hp==0.0 and focus.collision_layer==0,"dead enemy stops taking hits and blocking path")
	print("Magic checks complete: ",failures," failures")
	quit(1 if failures>0 else 0)
