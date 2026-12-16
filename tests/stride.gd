extends SceneTree

# Portrait study from the three-quarter angle used in the pose test.
# Sample the imported clip itself at 60 Hz, including the in-between poses.
func _initialize() -> void:
	record.call_deferred()

func record() -> void:
	var main := Node3D.new()
	root.add_child(main)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-46,-12,0)
	light.light_energy = .36
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 7
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	main.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("656565")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(.74,.74,.77)
	main.add_child(env)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200,200)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("948a81")
	floor_mesh.material_override = mat
	main.add_child(floor_mesh)
	var cam := Camera3D.new()
	cam.fov = 23.55
	main.add_child(cam)
	var target := Vector3(.032,.768,.022)
	cam.position = target + Vector3(-2.586,-.163,3.83)
	cam.look_at(target)
	var actor := preload("res://art/agnes/agnes.glb").instantiate()
	main.add_child(actor)
	var player := actor.get_node("AnimationPlayer") as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play("sprint",0)
	for i in 32:
		player.seek(i/60.0,true)
		await process_frame
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png("/tmp/stride-%02d.png"%i) != OK:
			quit(1)
			return
	main.queue_free()
	await process_frame
	await process_frame
	quit()
