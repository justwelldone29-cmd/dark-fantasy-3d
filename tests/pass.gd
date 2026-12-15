extends SceneTree
var failures := 0

func _initialize() -> void: _run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
	else: print("OK  ",label)

func _run() -> void:
	var start := Time.get_ticks_msec()
	var main := preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var hero := main.get_node("Pilgrim")
	for i in 12: await physics_frame
	print("Scene ready in ",Time.get_ticks_msec()-start," ms")
	check(hero.is_on_floor(),"spawn is on the path")
	var rig: Skeleton3D = hero.actor.get_node("Skeleton3D")
	check(rig.get_bone_count()==60 and rig.find_bone("TailL_3") >= 0 and rig.find_bone("TailR_3") >= 0, "Miku rig and both hair chains")
	check(hero.animation.has_animation("brake_l") and hero.animation.has_animation("brake_r"),"both foot plant clips")
	check(hero.animation.is_playing() and hero.animation.current_animation=="idle","idle motion")
	check_run(hero,"run")
	check_run(hero,"sprint")
	for point in [Vector2(100,510),Vector2(1040,380)]:
		var touch := InputEventScreenTouch.new()
		touch.pressed = true
		touch.index = 0 if point.x<500 else 1
		touch.position = point
		root.push_input(touch,true)
		var drag := InputEventScreenDrag.new()
		drag.index = touch.index
		drag.relative = Vector2(0,-95) if point.x<500 else Vector2(25,-10)
		drag.position = point+drag.relative
		root.push_input(drag,true)
	print("viewport ",root.get_visible_rect()," steer ",hero.steer," orbit ",hero.head.rotation)
	for i in 8: await physics_frame
	check(hero.animation.current_animation=="launch" and hero.travel.length()>6,"burst before sprint")
	for i in 72: await physics_frame
	print("position ",hero.position,hero.animation.current_animation)
	check(hero.position.z < -3 and hero.is_on_floor(),"touch movement and terrain collision")
	check(hero.animation.current_animation=="sprint" and absf(hero.travel.length()-5.85)<.05,"sustained sprint")
	check(hero.head.rotation.y<-.09,"independent camera swipe")
	var stick := InputEventScreenDrag.new()
	stick.index = 0
	stick.position = hero.origin+Vector2(32,-62)
	root.push_input(stick,true)
	for i in 4: await physics_frame
	check(absf(hero.actor.rotation.z)>.008,"leans on turn")
	for i in 12: await physics_frame
	check(hero.animation.current_animation=="run" and hero.travel.length() < 4.0,"ordinary run")
	stick.position = hero.origin+Vector2(0,-53)
	root.push_input(stick,true)
	for i in 6: await physics_frame
	check(hero.animation.current_animation=="run","stable near the inner ring")
	stick.position = hero.origin+Vector2(0,-44)
	root.push_input(stick,true)
	var before: Vector3 = hero.position
	for i in 30: await physics_frame
	check(hero.animation.current_animation=="walk" and hero.position.distance_to(before)>.45,"gentle touch walks")
	# Stay on the marked path, steering only through viewport touch events.
	var grounded := true
	for i in 1150:
		var z: float = hero.position.z
		if z < -59: break
		var forward := Vector3(main.trail(z-1.6)-hero.position.x,0,-1.6)
		var heading := (Basis(Vector3.UP,-hero.head.rotation.y)*forward).normalized()
		stick.position = hero.origin+Vector2(heading.x,heading.z)*130.
		root.push_input(stick,true)
		await physics_frame
		grounded = grounded and hero.is_on_floor()
	print("Courtyard position ",hero.position)
	check(hero.position.z < -59 and grounded,"run up the trail and through the gate")
	stick.position = hero.origin+Vector2(0,4)
	root.push_input(stick,true)
	for i in 5: await physics_frame
	check(hero.animation.current_animation.begins_with("brake"),"plant a foot when braking")
	var braking_position: Vector3 = hero.position
	for i in 20: await physics_frame
	check(hero.animation.current_animation=="idle" and hero.get_real_velocity().length()<.01,"touch dead zone")
	check(hero.position.distance_to(braking_position) < .15,"limited braking drift")
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	root.push_input(touch,true)
	for i in 15: await physics_frame
	check(hero.steer.is_zero_approx() and hero.animation.current_animation=="idle","touch release")
	touch.index = 1
	root.push_input(touch,true)
	check(hero.look_id == -1,"release camera")
	hero.position = Vector3(0,main.altitude(0,46.6)+.91,46.6)
	touch.index = 0
	touch.pressed = true
	touch.position = Vector2(150,290)
	root.push_input(touch,true)
	stick.position = touch.position+Vector2(0,125)
	root.push_input(stick,true)
	for i in 85: await physics_frame
	check(hero.position.z > 46.9 and hero.position.z <= 47 and hero.is_on_floor(),"southern ridge blocks the drop")
	hero.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(hero.move_id == -1 and hero.steer==Vector2.ZERO,"focus loss releases the stick")
	check(main.lanterns.size()==6,"lantern lights")
	check(main.get_node("Sky").environment.sky.sky_material.panorama is Texture2D,"HDR sky")
	quit(1 if failures>0 else 0)

# Measure the imported rig, including Godot's resampling and key reduction.
func check_run(hero: CharacterBody3D,clip: String) -> void:
	var skeleton: Skeleton3D = hero.actor.get_node("Skeleton3D")
	var player: AnimationPlayer = hero.animation
	var pelvis := skeleton.find_bone("hips")
	var head := skeleton.find_bone("head")
	var left := skeleton.find_bone("foot_L")
	var right := skeleton.find_bone("foot_R")
	if mini(mini(pelvis,head),mini(left,right)) < 0:
		check(false, "missing locomotion bones")
		return
	player.play(clip,0)
	var highest := -INF
	var lowest := INF
	var head_heights: Array[float] = []
	var contacts := Vector2i.ZERO
	for i in 120:
		player.seek(i * player.current_animation_length / 120.0,true)
		var y := skeleton.get_bone_global_pose(pelvis).origin.y
		highest = maxf(highest,y)
		lowest = minf(lowest,y)
		head_heights.append(skeleton.get_bone_global_pose(head).origin.y)
		var difference := skeleton.get_bone_global_pose(left).origin.y - skeleton.get_bone_global_pose(right).origin.y
		if difference < -.14: contacts.x += 1
		if difference > .14: contacts.y += 1
	var max_step := 0.0
	for i in head_heights.size():
		max_step = maxf(max_step,absf(head_heights[i]-head_heights[i-1]))
	print(clip," vertical travel in metres, hips ",highest-lowest,", head ",head_heights.max()-head_heights.min(),", max head step ",max_step)
	check(highest-lowest < .04 and head_heights.max()-head_heights.min() < .04,"limited body bounce")
	check(max_step < .005, "no abrupt head movement at loop boundary")
	check(contacts.x > 15 and contacts.y > 15, "both legs alternate in the run")
	player.play("idle",0)
	player.advance(0)
