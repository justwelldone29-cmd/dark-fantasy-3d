extends "res://tests/casting.gd"
# --headless --fixed-fps 30 -s tests/malenia.gd
# Drives actual movement/look/casting touches from spawn to the courtyard.
var boss: CharacterBody3D
var court: Node3D
var stick := Vector2(145,445)
var look := Vector2(935,287)
var frame_number := 0
var frame_idx := 0
var capture_stride := 2
var capture_mode := ""
var capture_ranges: Array[Vector2i] = []
var seen := {}
var moving := true
var dodge_goal := Vector3.ZERO
var move_cue := ""
var tap := 0
var shots := 0
var lose := false

func face(yaw: float,pitch: float,speed: float) -> void:
	var rel := Vector2(angle_difference(yaw,hero.head.rotation.y)/.0034,(hero.head.rotation.x-pitch)/.003)
	drag(1,look,rel*speed)

func move_to(goal: Vector3,slow := false) -> void:
	if not moving:
		touch(0,stick,true)
		moving = true
	var heading := Basis(Vector3.UP,-hero.head.rotation.y)*(goal-hero.global_position)
	var direction := Vector2(heading.x,heading.z)
	drag(0,stick,direction.normalized()*(34. if slow else 130.))

func stop() -> void:
	if moving: touch(0,stick,false)
	moving = false

func snap() -> void:
	if output.is_empty(): return
	RenderingServer.force_draw()
	if root.get_texture().get_image().save_png(output.path_join("%04d.png"%frame_number))!=OK:
		push_error("Cannot save primary camera frame")
	frame_number += 1

func capture_this(tick: int) -> bool:
	if not capture_ranges.is_empty():
		for bounds in capture_ranges:
			if tick>=bounds.x and tick<=bounds.y: return true
		return false
	return capture_mode in ["all",""] or (capture_mode=="highlights" and
		(boss.windup>0. or boss.active>=0. or boss.dead_time>0.))

func beats(tag: String) -> void:
	print("Moment ",tag,": ",frame_idx,", HP ",snappedf(battle.hp,.1)," / ",
		snappedf(boss.hp,.1),", mana ",snappedf(battle.mana,.1))

func fight() -> void:
	var position := hero.global_position
	var center := court.global_position
	var active: String = boss.attack
	var actionable: bool = boss.windup>0. or boss.active>=0.
	if actionable and boss.attack!=move_cue:
		move_cue = boss.attack
		var seal: MeshInstance3D = boss.effects.seals[0]
		var point := seal.global_position
		match boss.attack:
			"thrust":
				var lateral := seal.global_basis.x.normalized()
				var sign_x := signf(seal.to_local(position).x)
				if absf(seal.to_local(position).x)<.13:
					sign_x = -1. if point.x>center.x else 1.
				dodge_goal = position+lateral*sign_x*2.15
			"dance":
				var from := Vector3(position.x-boss.source.x,0.,position.z-boss.source.z)
				if from.is_zero_approx(): from = -boss.aim
				dodge_goal = boss.source+from.normalized()*5.28
			"bloom":
				# The cue follows no player once drawn. Run out past its boundary,
				# preferably toward the center of the courtyard.
				var outward := (center-point)*Vector3(1.,0.,1.)
				if outward.length()<.48:
					outward = (-boss.aim).rotated(Vector3.UP,.61)
				dodge_goal = point+outward.normalized()*4.65
			"echo":
				var side := seal.global_basis.x.normalized()
				dodge_goal = position+(side+seal.global_basis.z.normalized())*1.94
	if not actionable:
		move_cue = ""
	if lose and boss.phase==2:
		stop()
		if tap>0: cast(false); tap = 0
		return
	if actionable and Vector2(dodge_goal.x-position.x,dodge_goal.z-position.z).length()>.32:
		move_to(dodge_goal)
	elif position.distance_to(center)>8.88:
		move_to(center)
	elif active.is_empty() and position.distance_to(boss.global_position)>6.5:
		move_to(boss.global_position)
	else:
		stop()
	var view_ray: Vector3 = (boss.focus_point()-hero.view.global_position).normalized()
	face(atan2(-view_ray.x,-view_ray.z),asin(view_ray.y),.24)
	if tap>0:
		tap -= 1
		if tap==0: cast(false)
	if boss.changing_phase or not boss.aggressive or boss.hp<=0. or battle.casting: return
	if frame_idx%8 != 0 or battle.cooldown>.04: return
	if active=="thrust" and boss.windup<.2 and boss.recovery<=0.: return
	if battle.mana<12.3 or (battle.mana<27. and not active.is_empty() and boss.windup<=.44): return
	pick(8 if battle.mana>=32. else 4)
	cast(true)
	tap = 6
	shots += 1

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
		if arg.begins_with("--capture="): capture_mode = arg.trim_prefix("--capture=")
		if arg.begins_with("--frames="):
			for span in arg.trim_prefix("--frames=").split(","):
				var bounds := span.split("-")
				if bounds.size()==2: capture_ranges.append(Vector2i(int(bounds[0]),int(bounds[1])))
		if arg=="--lose": lose = true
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
	check(battle.fps_counter.visible and battle.fps_toggle.button_pressed and battle.fps_counter.text.ends_with(" FPS"),
		"compact FPS enabled and populated by engine")
	var input := InputEventKey.new()
	input.keycode = KEY_TAB
	input.pressed = true
	root.push_input(input,true)
	await process_frame
	var toggle: Vector2 = battle.fps_toggle.get_global_rect().get_center()
	touch(6,toggle,true)
	await process_frame
	touch(6,toggle,false)
	await process_frame
	check(battle.menu_open and not battle.fps_counter.visible,"touch in menu hides FPS")
	touch(6,toggle,true)
	await process_frame
	touch(6,toggle,false)
	await process_frame
	check(battle.menu_open and battle.fps_counter.visible,"same touch in menu re-enables FPS")
	root.push_input(input,true)
	await physics_frame
	check(world.find_children("modular_fort_01_tower_round_*","MeshInstance3D",true,false).size()==4,
		"original corner towers, not the former center tower")
	var origin := court.global_position
	check(battle.world_clear(origin+Vector3.UP*.9,origin+Vector3.UP*24.),"open sky above boss")
	for d in [court.global_basis.x,court.global_basis.z]:
		var delta: Vector3 = d*7.
		check(battle.world_clear(origin+Vector3.UP-delta,origin+Vector3.UP+delta),
			"no tower collision across the former footprint")
	for i in 2:
		var actor: Node3D = boss.forms[i]
		var shell := actor.get_node("Skeleton3D/Regalia") as MeshInstance3D
		var wings := actor.find_child("Wing*",true,false) as MeshInstance3D
		var cape := actor.get_node("Skeleton3D/Mantle") as MeshInstance3D
		check(wings.visible==(i==1) and cape.visible==(i==0),"phase %d toggles cape and wings"%(i+1))
		var high_res := false
		for j in shell.mesh.get_surface_count():
			var material := shell.get_surface_override_material(j) as ShaderMaterial
			if material==null: continue
			var tex := material.get_shader_parameter("diffuse") as Texture2D
			if tex != null and tex.get_size()==Vector2(2048,2048):
				high_res = true
		check(high_res, "phase %d has a 2K atlas"%(i+1))
		var skeleton := actor.get_node("Skeleton3D") as Skeleton3D
		for side in ["R","L"]:
			var wrist := skeleton.find_bone("hand_"+side)
			var elbow := skeleton.find_bone("forearm_"+side)
			var upper := skeleton.find_bone("upper_arm_"+side)
			check(wrist>=0 and elbow>=0 and upper>=0 and skeleton.get_bone_parent(wrist)==elbow and
				skeleton.get_bone_parent(elbow)==upper,"continuous arm chain "+side)
	check(boss.animation.get_animation_list().size()==8 and not boss.hand_indices.has(-1) and
		boss.players[1].get_animation_list().size()==8,"eight retargeted clips per form and both hand anchors")
	check(boss.HEALTH[0]+boss.HEALTH[1]==580. and boss.hp==298. and not boss.forms[1].visible,
		"separate health pools totaling 580; first model only")
	touch(0,stick,true)
	touch(1,look,true)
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
		if z< -47. and i%2==0 and capture_mode=="all": snap()
	check(hero.position.z < -59 and on_ground,"regular inputs from spawn through gate against live mobs")
	check(not boss.aggressive and not boss in battle.enemies,"no boss ambush on road or outside walls")
	var crossed := false
	var marked := false
	var burning := false
	var slowed := false
	var red := false
	var full_two := false
	var boss_two_started := false
	var infected := false
	var troop: int = boss.effects.get_child_count()
	var peak_petals := 0
	var peak_bloom := 0
	var dodged := 0
	var last_checkpoint := -1.
	var alive_seconds := 0
	var duration_frames := 4400
	for tick in duration_frames:
		frame_idx = tick
		fight()
		await physics_frame
		crossed = crossed or (hero.global_position.distance_to(origin)<2. and hero.is_on_floor())
		infected = infected or boss.rot_left>0.
		peak_petals = maxi(peak_petals,boss.effects.petals.multimesh.visible_instance_count)
		peak_bloom = maxi(peak_bloom,boss.effects.flower.multimesh.visible_instance_count)
		marked = marked or (battle.enemy_label.visible and "Маления" in battle.enemy_label.text and battle.enemy_bar.value>0)
		burning = burning or boss.burn>0.
		slowed = slowed or boss.frost>0.
		red = red or (boss.phase==2 and not boss.forms[0].visible and boss.forms[1].visible and boss.global_position.y>boss.home.y+.95)
		full_two = full_two or (boss.phase==2 and boss.hp==282. and "Богиня гнили" in boss.title)
		if boss.windup>0. and boss.warning.visible and boss.effects.seals[0].visible:
			if not seen.has(boss.attack): beats(boss.attack)
			seen[boss.attack] = true
			if boss.windup>boss.duration-.031 and last_checkpoint<0.: last_checkpoint = battle.hp
		if boss.recovery>0. and last_checkpoint>=0.:
			if battle.hp==last_checkpoint: dodged += 1
			last_checkpoint = -1.
		if boss.phase==2 and not boss_two_started:
			boss_two_started = true
			beats("phase 2")
		if boss.aggressive: alive_seconds += 1
		if tick%capture_stride==0 and capture_this(tick): snap()
		if tick%300==0 and tick>0: beats("fight")
		if boss.dead_time>=3.51 or battle.dead: break
	touch(1,look,false)
	stop()
	if tap>0: cast(false)
	print("Result: ",snappedf(alive_seconds/60.,.2),"s active, ",shots," casts, ",dodged," evaded cues, HP ",battle.hp," / ",boss.hp)
	if lose:
		check(infected and battle.dead and boss.phase==2,"staying in the readably marked bloom applies rot; death in phase 2")
	else:
		check(crossed,"can cross through the old tower's center")
		check(marked,"boss name and health visible under normal HUD")
		check(seen.size()==4 and red and full_two,"gold lunge/fan and scarlet bloom/phantom cues; true 298 to 282 phase transition")
		check(dodged>=3,"dodge cues using normal running speed")
		check(slowed and burning,"Icy Spear and Firebolt retain their existing status effects")
		check(not battle.dead and boss.hp<=0 and boss.collision_layer==0,
			"won normally using live cast, movement and look inputs at %.1f HP"%battle.hp)
		check(not boss.model.visible and not boss.effects.seals[0].visible and not boss.effects.seals[1].visible,
			"collapse ends without residual damaging zones or boss collider")
	check(troop==boss.effects.get_child_count() and peak_petals>0 and peak_bloom>0 and
		peak_petals<=boss.effects.petal_limit and peak_bloom<=boss.effects.flower_limit,
		"reused stable FX pool: %d children, peak %d live petals and %d bloom leaves"%[troop,peak_petals,peak_bloom])
	print("Mobile FX budget: ",boss.effects.budget_mobile,", limit ",boss.effects.petal_limit)
	# Let a surviving ordinary mob land hits instead of mutating the player's resources.
	if not battle.dead:
		touch(0,stick,true)
		moving = true
		for i in 795:
			if battle.dead or hero.global_position.z> -35.: break
			move_to(Vector3(world.trail(hero.global_position.z+2.3),0,hero.global_position.z+2.3))
			await physics_frame
		stop()
		for i in 1040:
			if battle.dead: break
			await physics_frame
	check(battle.dead and battle.revive_button.visible,"regular death still works")
	battle.revive_button.pressed.emit()
	for i in 4: await physics_frame
	check(boss.hp==298. and boss.phase==1 and not boss.aggressive and not boss.forms[1].visible and
		not boss in battle.enemies and boss.model.visible and hero.global_position.distance_to(battle.spawn)<.5,
		"respawn restores boss with wings hidden and regular spawn")
	print("Malenia: ",checks," checks, ",failures," failures")
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
