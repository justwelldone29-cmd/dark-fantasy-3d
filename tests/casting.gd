extends SceneTree
# Godot 4.5.1 --fixed-fps 30 -s tests/casting.gd [-- --out=DIR --spells=4,1,9]
# No detached camera, teleported enemies, paused AI or altered combat values.
var world: Node3D
var hero: CharacterBody3D
var battle: Node3D
var wolf: CharacterBody3D
var failures := 0
var checks := 0
var output := ""
var spells := PackedInt32Array([1,2,3,4,5,6,7,8,9,10])
var frame_ratio := 1.0

# Express the authored test beats at 30 fps, preserving their duration when
# replaying the same gestures at a different fixed rendering rate.
func frames(count: int) -> int:
	return maxi(1,roundi(count*frame_ratio))


func _initialize() -> void: _run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: print("OK  ",label)
	else:
		failures += 1
		push_error(label)

func touch(index: int, pos: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = pos
	event.pressed = down
	root.push_input(event,true)

func drag(index: int,pos: Vector2,delta: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = pos+delta
	event.relative = delta
	root.push_input(event,true)

func cast(down: bool) -> void:
	touch(3,battle.cast_button.get_global_rect().get_center(),down)

func pick(i: int) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_0 if i==10 else KEY_0+i
	event.pressed = true
	root.push_input(event,true)
	event.pressed = false
	root.push_input(event,true)

func reset() -> void:
	battle.respawn()
	hero.head.rotation = Vector3(-.105,.195,0)
	hero.camera_height = hero.global_position.y
	for i in frames(8): await process_frame

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
		if arg.begins_with("--spells="): spells = PackedInt32Array(Array(arg.trim_prefix("--spells=").split_floats(",")))
	if output!="": DirAccess.make_dir_recursive_absolute(output)
	world = preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	hero = world.get_node("Pilgrim")
	battle = world.get_node("Magic")
	wolf = battle.enemies[0]
	seed(613)
	await reset()
	frame_ratio = 1./maxf(.01,30.*root.get_process_delta_time())
	print("Capture rate: ", snappedf(frame_ratio*30.,.01))
	check(hero.view==root.get_camera_3d() and not hero.first,"normal third-person camera")
	for n in spells:
		await reset()
		pick(n)
		var spell: Dictionary = battle.SPELLS[n-1]
		var clip: Animation = battle.pose.LIBRARY.get_animation(spell.name.replace(" ","_"))
		var name_s: String = spell.name
		check(clip!=null and clip.get_track_count()==63 and clip.length>1.5,name_s+" has authored body and finger tracks")
		var at_rest: Vector3 = battle._hand()-hero.global_position
		var reach := 0.
		var dual := false
		var moving := false
		var stream := false
		var duration := 75 if n in [9,10] else (58 if n<4 else 48)
		var release := 6 if n in [4,5,6,7,8] else (53 if n in [9,10] else 38)
		for f in frames(duration):
			if f==frames(4): cast(true)
			if f==frames(release): cast(false)
			await process_frame
			if output!="":
				await RenderingServer.frame_post_draw
				var file := output.path_join("%02d-%03d.png"%[n,f])
				if root.get_texture().get_image().save_png(file)!=OK: push_error(file)
			if battle.pose.has_pose:
				reach = maxf(reach,at_rest.distance_to(battle.pose.hand_world-hero.global_position))
				moving = moving or battle.pose.clock>0.6
			dual = dual or (battle.fx.palms[0].visible and battle.fx.palms[1].visible)
			stream = stream or battle.fx.stream_core.visible or battle.fx.strokes.electric
		check(moving and reach>.30,name_s+" animates the wrist outside idle: %.2f m"%reach)
		check(dual==spell.get("dual",false),name_s+" hand effects match the action")
		check(stream==(spell.mode in ["stream","beam"]),name_s+" correct channel type")
		check(wolf.hp<wolf.capacity and battle.mana<100.,name_s+" hits a live pursuing wolf from spawn, HP %.1f"%wolf.hp)
		check(not battle.casting and not battle.fx.palms[0].visible and not battle.fx.strokes.electric,name_s+" touch release clears casting")
	await reset()
	pick(1)
	var start := hero.global_position
	var yaw: float = hero.head.rotation.y
	touch(0,Vector2(184,455),true)
	drag(0,Vector2(184,455),Vector2(11,-78))
	touch(1,Vector2(918,240),true)
	cast(true)
	drag(1,Vector2(918,240),Vector2(31,2))
	for i in frames(18): await process_frame
	check(hero.move_id==0 and hero.look_id==1 and battle.touch_cast==3 and battle.channeling,"simultaneous movement, camera and casting")
	check(hero.global_position.distance_to(start)>.6 and hero.head.rotation.y<yaw-.05 and battle.pose.planted<.20,"moving cast preserves gait and free aiming")
	touch(0,Vector2(195,377),false)
	touch(1,Vector2(949,242),false)
	cast(false)
	for i in frames(48): await process_frame
	check(hero.animation.current_animation=="idle" and not battle.pose.has_pose and hero.cast_frame<.01,"recovers into original idle and framing")
	print("In-game casting: ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
