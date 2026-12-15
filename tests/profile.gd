extends SceneTree
# Side-on or orbiting study of the actual controller. Marks on the floor are 1 m apart.
func _initialize() -> void: record.call_deferred()

func record() -> void:
	var orbit := OS.get_cmdline_user_args().has("--orbit")
	var prefix := "orbit" if orbit else "profile"
	if OS.get_cmdline_user_args().has("--front"): prefix = "front"
	if OS.get_cmdline_user_args().has("--rear"): prefix = "rear"
	var main := Node3D.new()
	root.add_child(main)
	var scene := preload("res://scenes/Valley.tscn").instantiate()
	var hero := scene.get_node("Pilgrim") as CharacterBody3D
	scene.remove_child(hero)
	scene.free()
	main.add_child(hero)
	hero.head.rotation.y = 0
	hero.stick_display.hide()
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("233447")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(.68,.74,.85)
	env.environment.fog_enabled = true
	env.environment.fog_light_color = Color("233447")
	env.environment.fog_density = .029
	main.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46,126,0)
	sun.light_color = Color(1,.93,.8)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 13
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	main.add_child(sun)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(90,90)
	floor_mesh.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type spatial;
		varying vec2 world;
		void vertex(){world=VERTEX.xz;}
		void fragment(){
			vec2 grid=abs(fract(world+.5)-.5);
			float lines=1.-smoothstep(.002,.009,min(grid.x,grid.y));
			ALBEDO=mix(vec3(.146,.203,.25),vec3(.269,.35,.4),lines);
			if(abs(world.x+.52)<.009 || (abs(world.x+.52)<.076 && grid.y<.012))
				ALBEDO=vec3(.84,.72,.47);
			ROUGHNESS=.88;
		}"""
	floor_mesh.material_override=mat
	main.add_child(floor_mesh)
	floor_mesh.create_trimesh_collision()
	var cam := Camera3D.new()
	cam.fov = 30
	main.add_child(cam)
	cam.make_current()
	var overlay := CanvasLayer.new()
	main.add_child(overlay)
	var caption := Label.new()
	caption.add_theme_font_override("font",preload("res://art/fonts/Alegreya.ttf"))
	caption.add_theme_font_size_override("font_size",34)
	caption.position=Vector2(52,36)
	caption.modulate=Color("f7dfb4")
	overlay.add_child(caption)
	var names := {"idle":"Стойка","walk":"Шаг","run":"Бег","launch":"Рывок","sprint":"Спринт","brake_l":"Остановка","brake_r":"Остановка"}
	for i in 153:
		if i == 6: hero.steer = Vector2.UP*.4
		if i == 31: hero.steer = Vector2.UP*.69
		if i == 62: hero.steer = Vector2.UP
		if i == 133: hero.steer = Vector2.ZERO
		await process_frame
		caption.text = names.get(hero.animation.current_animation,"Стойка")
		cam.position = Vector3(-4.38,1.22,hero.position.z+.02)
		var target := Vector3(0,.91,hero.position.z-.08)
		if orbit:
			var angle := lerpf(.76,-.85,smoothstep(42,128,i))
			cam.position = target + Vector3(-4.2, .51, 0).rotated(Vector3.UP,-angle)
		if prefix == "front" or prefix == "rear":
			cam.position = target + Vector3(0,.35,-4.25 if prefix == "front" else 4.25)
		cam.look_at(target)
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png("/tmp/%s-%03d.png"%[prefix,i])!=OK:
			quit(1)
			return
	main.queue_free()
	await process_frame
	await process_frame
	quit()
