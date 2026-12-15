extends SceneTree
# Desktop visual QA: run with Compatibility, --fixed-fps 30 and -- --out=DIR.
# These are actual Valley scenes using the production camera (with an extra
# profile-angle pass to check the near hand and relative scale in one plane).
var world: Node3D
var hero: CharacterBody3D
var battle: Node3D
var scout: CharacterBody3D
var aim := Vector3.ZERO
var path := "/tmp/veira-combat"
var sequence := 0

func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): path = a.trim_prefix("--out=")
		if a=="--sequence": sequence = 1
	DirAccess.make_dir_recursive_absolute(path)
	world = load("res://scenes/Valley.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	hero = world.get_node("Pilgrim")
	battle = world.get_node("Magic")
	steps_seed()
	for j in 8: await process_frame
	await record("00-valley")
	_place()
	for j in 8: await process_frame
	await record("01-wolf-scale")
	_press(KEY_4,true)
	_press(KEY_F,true)
	for j in 4: await process_frame
	await record("02-firebolt-load")
	for j in 4: await process_frame
	await record("03-firebolt-release")
	_press(KEY_F,false)
	for j in 4: await process_frame
	await record("04-firebolt-follow")
	await _wait(22)
	_press(KEY_1,true)
	_press(KEY_F,true)
	await _wait(14)
	await record("05-flames")
	_press(KEY_F,false)
	await _wait(21)
	if sequence>0:
		_place()
		await _wait(8)
		for index in [4,1,7,9,10]:
			_press(KEY_0 if index==10 else KEY_0+index,true)
			for j in 7: await record("clip-%d-%03d"%[index,j])
			_press(KEY_F,true)
			for j in 31: await record("clip-%d-%03d"%[index,7+j])
			_press(KEY_F,false)
			for j in 16: await record("clip-%d-%03d"%[index,38+j])
			_place()
			await _wait(6)
	quit()

func steps_seed() -> void: seed(613)

func _place() -> void:
	battle.respawn()
	# Tests only: bring a live, normally scaled wolf beside the player on the
	# same trail. Regular encounters remain at their positions in Valley.
	hero.global_position = Vector3(0,world.altitude(0,5)+.91,5)
	hero.head.rotation = Vector3(-.052,0,0)
	for i in battle.enemies.size():
		var mob: CharacterBody3D = battle.enemies[i]
		mob.set_physics_process(false)
		mob.global_position = Vector3(-30.0-i,12.0,12.0)
	scout = battle.enemies[0]
	scout.global_position = Vector3(.70,world.altitude(.70,1.4)+.305,1.4)
	scout.rotation.y = 0.1
	scout.hp = 160.0

func _wait(frames: int) -> void:
	for i in frames: await process_frame

func _press(code: Key,on: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = on
	root.push_input(e,true)

func record(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var filename := path.path_join(name+".png")
	var result := root.get_texture().get_image().save_png(filename)
	if result!=OK: push_error("Could not save frame: "+str(result))
