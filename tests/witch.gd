extends "res://tests/casting.gd"
# --headless --fixed-fps 30 -s tests/witch.gd
# Optional capture: --disable-render-loop ... -- --out=DIR (30 fps).
# Normal AI, resources, camera, cooldowns and damage throughout the playthrough.
var boss: CharacterBody3D
var court: Node3D
var stick := Vector2(145,445)
var camera_touch := Vector2(935,287)
var frame_number := 0
var attacks := {}
var shots := [39,75,111,147,221,287,355,421,488,554]
var steps := [[125,145,-2.2,1.3],[209,226,1.0,2.1],[269,291,-2.,2.1],
	[340,357,.15,.8],[402,417,2.4,3.8]]

func face(yaw: float,pitch: float,speed: float) -> void:
	var rel := Vector2(angle_difference(yaw,hero.head.rotation.y)/.0034,(hero.head.rotation.x-pitch)/.003)
	drag(1,camera_touch,rel*speed)

func move_to(goal: Vector3) -> void:
	var heading := Basis(Vector3.UP,-hero.head.rotation.y)*(goal-hero.global_position)
	drag(0,stick,Vector2(heading.x,heading.z).normalized()*130.)

func snapshot() -> void:
	if output.is_empty(): return
	RenderingServer.force_draw()
	var img := root.get_texture().get_image()
	if img.save_png(output.path_join("%04d.png"%frame_number))!=OK: push_error("Could not save frame")
	frame_number += 1

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
	if output!="": DirAccess.make_dir_recursive_absolute(output)
	world = preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	hero = world.get_node("Pilgrim")
	battle = world.get_node("Magic")
	court = world.court
	boss = world.guardian
	seed(44741)
	for i in 12: await physics_frame
	check(hero.view==root.get_camera_3d() and not hero.first,"standard third-person camera")
	check(world.find_children("modular_fort_01_tower_round_*","MeshInstance3D",true,false).size()==4,
		"only the four original corner towers remain")
	var origin := court.global_position
	check(battle.world_clear(origin+Vector3.UP*.9,origin+Vector3.UP*24.),"open sky above boss")
	for d in [court.global_basis.x,court.global_basis.z]:
		var delta: Vector3 = d*7.
		check(battle.world_clear(origin+Vector3.UP-delta,origin+Vector3.UP+delta),
			"no tower collision across the former footprint")
	var surface: StandardMaterial3D = boss.rig.get_node("Morana").mesh.surface_get_material(0)
	check(surface.albedo_texture!=null and surface.normal_texture!=null and surface.roughness_texture!=null,
		"colour, normal and roughness textures imported")
	check(boss.animation.get_animation_list().size()==6 and not boss.hand_indices.has(-1),
		"six authored skeletal clips and both hand anchors")
	touch(0,stick,true)
	touch(1,camera_touch,true)
	pick(9)
	var on_ground := true
	for i in 850:
		if i==64: cast(true)
		if i==135: cast(false)
		var z: float = hero.position.z
		if z < -59: break
		move_to(Vector3(world.trail(z-1.6),0,z-1.6))
		face(-.25,-.08,.04)
		await physics_frame
		on_ground = on_ground and hero.is_on_floor()
		if z < -47. and i%2==0: snapshot()
	check(hero.position.z < -59 and on_ground,"run from spawn through gate with live enemies")
	check(not boss.aggressive and not boss in battle.enemies,"no boss on road or at gate")
	var stopped := false
	var crossed := false
	var evaded := false
	var marked := false
	var both := false
	var burning := false
	var slowed := false
	var entry_hp: float = battle.hp
	for f in 620:
		if not stopped:
			var p := court.to_local(hero.position)
			if p.z<3.36:
				touch(0,stick,false)
				stopped = true
			else: move_to(court.to_global(Vector3(0,.9,.91)))
		var ray: Vector3 = (boss.focus_point()-hero.view.global_position).normalized()
		face(atan2(-ray.x,-ray.z),asin(ray.y),.25)
		if f in shots and boss.hp>0:
			pick(8 if f<115 else 4)
			cast(true)
		if f-6 in shots: cast(false)
		for step in steps:
			if f==step[0]: touch(0,stick,true)
			if f>=step[0] and f<step[1]: move_to(court.to_global(Vector3(step[2],.9,step[3])))
			if f==step[1]: touch(0,stick,false)
		await physics_frame
		await physics_frame
		snapshot()
		crossed = crossed or (hero.global_position.distance_to(origin)<2. and hero.is_on_floor())
		marked = marked or (battle.enemy_label.visible and "Морена" in battle.enemy_label.text and battle.enemy_bar.value>0)
		burning = burning or boss.burn>0.
		slowed = slowed or boss.frost>0.
		if boss.windup>0. and boss.warning.visible and boss.seals[0].visible:
			attacks[boss.attack] = true
			if boss.phase==2 and boss.seals[1].visible: both = true
		if f==248: evaded = battle.hp==entry_hp
		if boss.dead_time>2.59 or battle.dead: break
	touch(1,camera_touch,false)
	check(stopped and crossed,"walk through the middle without a residual collider")
	check(marked,"boss name and health visible in combat")
	check(attacks.size()==4 and both,"circle, line, radial and second-phase crossing attacks")
	check(evaded,"sidestep fixed telegraphs without taking damage")
	check(slowed and burning,"Icy Spear and Firebolt apply their existing status effects")
	check(not battle.dead and boss.hp<=0 and boss.collision_layer==0,
		"won with ordinary inputs, player HP %.1f and boss HP %.1f"%[battle.hp,boss.hp])
	check(not boss.model.visible and not boss.seals[0].visible and not boss.seals[1].visible,
		"collapse ends without residual damage zones")
	# Let the surviving pursuing enemy kill the idle hero, then use normal recovery.
	for i in 1200:
		if battle.dead: break
		await physics_frame
	check(battle.dead and battle.revive_button.visible,"regular death still works")
	battle.revive_button.pressed.emit()
	for i in 4: await physics_frame
	check(boss.hp==boss.capacity and boss.phase==1 and not boss.aggressive and
		not boss in battle.enemies and boss.model.visible and hero.global_position.distance_to(battle.spawn)<.5,
		"respawn restores boss and the six original field enemies")
	print("Witch: ",checks," checks, ",failures," failures")
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
