extends SceneTree
# Record the normal gameplay camera and stick, with real input and physics.
func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var main := preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var hero := main.get_node("Pilgrim")
	for i in 3: await process_frame
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = Vector2(180,530)
	var move := InputEventScreenDrag.new()
	for i in 60:
		if i == 3: root.push_input(press,true)
		if i >= 3 and i < 53:
			var magnitude := 66.0 if i < 16 else 119.0
			move.position = press.position+Vector2(-.12,-1)*magnitude
			root.push_input(move,true)
		if i == 53:
			press.pressed = false
			root.push_input(press,true)
		await process_frame
		await RenderingServer.frame_post_draw
		var path := "/tmp/veira-%03d.png" % i
		if root.get_texture().get_image().save_png(path)!=OK:
			quit(1)
			return
		if i%10==0: print(i," ",hero.position," ",hero.animation.current_animation)
	quit()
