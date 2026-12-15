extends SceneTree
func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var main := preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var hero := main.get_node("Pilgrim")
	for i in 2: await process_frame
	hero.set_physics_process(false)
	var camera := Camera3D.new()
	camera.fov = 43
	main.add_child(camera)
	camera.make_current()
	hero.animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var aim: Vector3 = hero.position+Vector3.UP*.018
	for shot in [["side","idle",.42,Vector3(3.35,.2,.3)],["front","idle",.62,Vector3(1.7,.32,-2.72)],["walk","walk",.34,Vector3(2.9,.45,1.8)],["run","run",.12,Vector3(-3.1,.22,-1.2)]]:
		camera.position = aim+shot[3]
		camera.look_at(aim)
		hero.animation.play(shot[1],0)
		hero.animation.seek(shot[2]*hero.animation.current_animation_length,true)
		await process_frame
		await RenderingServer.frame_post_draw
		var path := "/tmp/pose-"+str(shot[0])+".png"
		print(path,root.get_texture().get_image().save_png(path))
	quit()
