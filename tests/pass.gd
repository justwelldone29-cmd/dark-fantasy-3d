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
	check(hero.actor.find_child("Skeleton3D",true,false).get_bone_count()>50,"human rig")
	check(hero.animation.is_playing() and hero.animation.current_animation=="idle","idle motion")
	for point in [Vector2(100,510),Vector2(1040,380)]:
		var touch := InputEventScreenTouch.new()
		touch.pressed = true
		touch.index = 0 if point.x<500 else 1
		touch.position = point
		hero._input(touch)
		var drag := InputEventScreenDrag.new()
		drag.index = touch.index
		drag.relative = Vector2(0,-95) if point.x<500 else Vector2(25,-10)
		drag.position = point+drag.relative
		hero._input(drag)
	print("viewport ",root.get_visible_rect()," steer ",hero.steer," orbit ",hero.head.rotation)
	for i in 80: await physics_frame
	print("position ",hero.position,hero.animation.current_animation)
	check(hero.position.z < -3 and hero.is_on_floor(),"touch movement and terrain collision")
	check(hero.animation.current_animation=="run","run motion")
	check(hero.head.rotation.y<-.09,"independent camera swipe")
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	hero._input(touch)
	for i in 15: await physics_frame
	check(hero.steer.is_zero_approx() and hero.animation.current_animation=="idle","touch release")
	check(main.lanterns.size()==3,"lantern lights")
	check(main.get_node("Sky").environment.sky.sky_material.panorama is Texture2D,"HDR sky")
	quit(1 if failures>0 else 0)
