extends SceneTree
func _initialize() -> void: _run.call_deferred()
func _run() -> void:
	var main := preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var hero := main.get_node("Pilgrim")
	for i in 2: await process_frame
	await RenderingServer.frame_post_draw
	print("CAPTURE ",root.get_texture().get_image().save_png("/tmp/pass.png")," ",hero.position)
	quit()
