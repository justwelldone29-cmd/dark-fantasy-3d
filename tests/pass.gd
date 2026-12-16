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
	for mob in main.get_node("Magic").enemies:
		mob.hp = 0.0
		mob.collision_layer = 0
		mob.set_physics_process(false)
	for i in 12: await physics_frame
	print("Scene ready in ",Time.get_ticks_msec()-start," ms")
	check(hero.is_on_floor(),"spawn is on the path")
	var rig: Skeleton3D = hero.actor.get_node("Skeleton3D")
	check(rig.get_bone_count() == 70, "Agnes rig")
	for bone in ["Kneecap_L","Kneecap_R","Tail_4","Coat_BR","Cuff_L","Cuff_R","Ear_L","Tie"]:
		check(rig.find_bone(bone) >= 0, "Agnes bone " + bone)
	for side in ["L","R"]:
		check(rig.get_bone_parent(rig.find_bone("Cuff_"+side)) == rig.get_bone_parent(rig.find_bone("hand_"+side)), "Cuff follows forearm " + side)
	check(hero.animation.has_animation("brake_l") and hero.animation.has_animation("brake_r"),"both foot plant clips")
	check(hero.animation.is_playing() and hero.animation.current_animation=="idle","idle motion")
	check_run(hero,"run")
	check_run(hero,"sprint")
	for point in [Vector2(100,510),Vector2(1040,380)]:
		var touch := InputEventScreenTouch.new()
		touch.pressed = true
		touch.index = 0 if point.x<500 else 1
		touch.position = point
		root.push_input(touch,true)
		var drag := InputEventScreenDrag.new()
		drag.index = touch.index
		drag.relative = Vector2(0,-95) if point.x<500 else Vector2(25,-10)
		drag.position = point+drag.relative
		root.push_input(drag,true)
	print("viewport ",root.get_visible_rect()," steer ",hero.steer," orbit ",hero.head.rotation)
	for i in 8: await physics_frame
	check(hero.animation.current_animation=="launch" and hero.travel.length()>6,"burst before sprint")
	for i in 72: await physics_frame
	print("position ",hero.position,hero.animation.current_animation)
	check(hero.position.z < -3 and hero.is_on_floor(),"touch movement and terrain collision")
	check(hero.animation.current_animation=="sprint" and absf(hero.travel.length()-5.85)<.05,"sustained sprint")
	check(hero.head.rotation.y<-.09,"independent camera swipe")
	var stick := InputEventScreenDrag.new()
	stick.index = 0
	stick.position = hero.origin+Vector2(32,-62)
	root.push_input(stick,true)
	for i in 4: await physics_frame
	check(absf(hero.actor.rotation.z)>.008,"leans on turn")
	for i in 12: await physics_frame
	check(hero.animation.current_animation=="run" and hero.travel.length() < 4.0,"ordinary run")
	stick.position = hero.origin+Vector2(0,-53)
	root.push_input(stick,true)
	for i in 6: await physics_frame
	check(hero.animation.current_animation=="run","stable near the inner ring")
	stick.position = hero.origin+Vector2(0,-44)
	root.push_input(stick,true)
	var before: Vector3 = hero.position
	for i in 30: await physics_frame
	check(hero.animation.current_animation=="walk" and hero.position.distance_to(before)>.45,"gentle touch walks")
	# Stay on the marked path, steering only through viewport touch events.
	var grounded := true
	for i in 1150:
		var z: float = hero.position.z
		if z < -59: break
		var forward := Vector3(main.trail(z-1.6)-hero.position.x,0,-1.6)
		var heading := (Basis(Vector3.UP,-hero.head.rotation.y)*forward).normalized()
		stick.position = hero.origin+Vector2(heading.x,heading.z)*130.
		root.push_input(stick,true)
		await physics_frame
		grounded = grounded and hero.is_on_floor()
	print("Courtyard position ",hero.position)
	check(hero.position.z < -59 and grounded,"run up the trail and through the gate")
	stick.position = hero.origin+Vector2(0,4)
	root.push_input(stick,true)
	for i in 5: await physics_frame
	check(hero.animation.current_animation.begins_with("brake"),"plant a foot when braking")
	var braking_position: Vector3 = hero.position
	for i in 20: await physics_frame
	check(hero.animation.current_animation=="idle" and hero.get_real_velocity().length()<.01,"touch dead zone")
	check(hero.position.distance_to(braking_position) < .15,"limited braking drift")
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	root.push_input(touch,true)
	for i in 15: await physics_frame
	check(hero.steer.is_zero_approx() and hero.animation.current_animation=="idle","touch release")
	touch.index = 1
	root.push_input(touch,true)
	check(hero.look_id == -1,"release camera")
	hero.position = Vector3(0,main.altitude(0,190.6)+.91,190.6)
	touch.index = 0
	touch.pressed = true
	touch.position = Vector2(150,290)
	root.push_input(touch,true)
	stick.position = touch.position+Vector2(0,125)
	root.push_input(stick,true)
	for i in 85: await physics_frame
	check(hero.position.z > 190.9 and hero.position.z <= 191 and hero.is_on_floor(),"southern ridge blocks the drop")
	hero.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(hero.move_id == -1 and hero.steer==Vector2.ZERO,"focus loss releases the stick")
	check(main.lanterns.size()==6,"lantern lights")
	check(main.get_node("Sky").environment.sky.sky_material.panorama is Texture2D,"HDR sky")
	quit(1 if failures>0 else 0)

# Measure the imported rig, including Godot's resampling and key reduction.
func check_run(hero: CharacterBody3D,clip: String) -> void:
	var skeleton: Skeleton3D = hero.actor.get_node("Skeleton3D")
	var player: AnimationPlayer = hero.animation
	var pelvis := skeleton.find_bone("hips")
	var head := skeleton.find_bone("head")
	var left := skeleton.find_bone("foot_L")
	var right := skeleton.find_bone("foot_R")
	if mini(mini(pelvis,head),mini(left,right)) < 0:
		check(false, "missing locomotion bones")
		return
	player.play(clip,0)
	var toes := [skeleton.find_bone("toe_L"),skeleton.find_bone("toe_R")]
	var shoulders := [skeleton.find_bone("upper_arm_L"),skeleton.find_bone("upper_arm_R")]
	if toes.has(-1) or shoulders.has(-1):
		check(false, "missing toe or upper arm")
		return
	var head_heights: Array[float] = []
	var hips: Array[float] = []
	var stride: float = hero.STRIDES[clip] * player.current_animation_length
	var plant_start := Vector3.ZERO
	var elbow := skeleton.find_bone("forearm_L")
	var wrist := skeleton.find_bone("hand_L")
	var knee := skeleton.find_bone("shin_L")
	var thigh := skeleton.find_bone("thigh_L")
	var elbow_angles: Array[float] = []
	var knee_angles: Array[float] = []
	var slide := 0.0
	var counter_swing := true
	var knee_offset := 0.0
	var shoulder_tilt := 0.0
	var wrist_inset := 0.0
	var chest := skeleton.find_bone("spine_003")
	var hand_heights: Array[float] = []
	var hand_widths: Array[float] = []
	var foot_offset := 0.0
	var legs := [[thigh,knee,left],[skeleton.find_bone("thigh_R"),skeleton.find_bone("shin_R"),right]]
	var hands := [wrist,skeleton.find_bone("hand_R")]
	var contacts := Vector2i.ZERO
	for i in 120:
		player.seek(i * player.current_animation_length / 120.0,true)
		elbow_angles.append(flexion(skeleton,shoulders[0],elbow,wrist))
		knee_angles.append(flexion(skeleton,thigh,knee,left))
		var a := skeleton.get_bone_global_pose(shoulders[0]).origin
		var b := skeleton.get_bone_global_pose(shoulders[1]).origin
		var relative := skeleton.get_bone_global_pose(wrist).origin - skeleton.get_bone_global_pose(chest).origin
		hand_heights.append(relative.y)
		hand_widths.append(relative.x)
		shoulder_tilt = maxf(shoulder_tilt,absf(a.y-b.y))
		for j in 2:
			var hip_x := skeleton.get_bone_global_pose(legs[j][0]).origin.x
			var knee_x := skeleton.get_bone_global_pose(legs[j][1]).origin.x
			var ankle_x := skeleton.get_bone_global_pose(legs[j][2]).origin.x
			knee_offset = maxf(knee_offset,absf(knee_x - (hip_x+ankle_x)*.5))
			foot_offset = maxf(foot_offset,absf(skeleton.get_bone_global_pose(toes[j]).origin.x - ankle_x))
			var hand_x := skeleton.get_bone_global_pose(hands[j]).origin.x
			wrist_inset = maxf(wrist_inset,(skeleton.get_bone_global_pose(shoulders[j]).origin.x-hand_x)*(1 if j==0 else -1))
		hips.append(skeleton.get_bone_global_pose(pelvis).origin.y)
		head_heights.append(skeleton.get_bone_global_pose(head).origin.y)
		var difference := skeleton.get_bone_global_pose(left).origin.y - skeleton.get_bone_global_pose(right).origin.y
		if difference < -.14: contacts.x += 1
		if difference > .14: contacts.y += 1
		# Both feet should stay planted through load and the start of heel lift.
		var side := 0 if i < 60 else 1
		var tick := i % 60
		if tick == 0:
			plant_start = skeleton.get_bone_global_pose(toes[side]).origin
			var near_z := skeleton.get_bone_global_pose(shoulders[side]).origin.z
			var far_z := skeleton.get_bone_global_pose(shoulders[1-side]).origin.z
			counter_swing = counter_swing and far_z - near_z > .085
		if tick <= 28:
			var toe := skeleton.get_bone_global_pose(toes[side]).origin
			var drift := toe - plant_start
			slide = maxf(slide,Vector2(drift.x,drift.z + stride*tick/120.0).length())
	var max_step := 0.0
	for i in head_heights.size():
		max_step = maxf(max_step,absf(head_heights[i]-head_heights[i-1]))
	var travel: float = hips.max()-hips.min()
	var nod: float = head_heights.max()-head_heights.min()
	print(clip," vertical travel in metres, hips ",travel,", head ",nod,", max head step ",max_step,", stance slip ",slide)
	check(travel > .095 and travel < .115 and nod < .10,"bounded weight transfer")
	for start in [0,60]:
		check(hips[start]-hips[start+15] > .025 and hips[start+44]-hips[start+15] > .055,"load after contact and rise after push-off")
	check(max_step < .0085, "smooth head movement including the loop boundary")
	check(contacts.x > 15 and contacts.y > 15, "both legs alternate in the run")
	check(slide < .012,"planar toe slip within 12 mm at gameplay speed")
	print(clip," elbow ",elbow_angles.min()," to ",elbow_angles.max(),", knee ",knee_angles.min()," to ",knee_angles.max())
	check(elbow_angles.min() > 65 and elbow_angles.max() < 128 and elbow_angles.max()-elbow_angles.min() > 40,"elbow stays bent with a relaxed swing")
	check(knee_angles.min() > 13 and knee_angles.max() < 143,"knee stays soft through reach and recovery")
	print(clip," alignment ",knee_offset," ",foot_offset," ",shoulder_tilt," ",wrist_inset)
	check(knee_offset < .012 and foot_offset < .009,"knees track the hips and feet point forward")
	check(shoulder_tilt > .07 and shoulder_tilt < .10 and wrist_inset < .04,"visible shoulder lift with controlled cross-body swing")
	var arc: float = hand_heights.max() - hand_heights.min()
	var width: float = hand_widths.max() - hand_widths.min()
	print(clip," wrist arc relative to chest ",arc," by ",width)
	check(arc > .14 and arc < .19 and width > .21 and width < .265,"wrist moves up and inward relative to the chest")
	check(counter_swing,"opposite shoulder leads at contact")
	if clip == "sprint": check_sprint_poses(skeleton,player)
	player.play("idle",0)
	player.advance(0)

func flexion(rig: Skeleton3D, a: int, b: int, c: int) -> float:
	var joint := rig.get_bone_global_pose(b).origin
	var upper := joint - rig.get_bone_global_pose(a).origin
	var lower := rig.get_bone_global_pose(c).origin - joint
	return rad_to_deg(upper.angle_to(lower))

# Traced centres from a 478 x 854 three-quarter view. Contact is frame 0.
# Each row contains the near and far fists followed by the two ankles.
const SPRINT_TARGETS := [
	[Vector2(315,313), Vector2(316,312), Vector2(64,446), Vector2(316,748)],
	[Vector2(257,374), Vector2(322,319), Vector2(87,416), Vector2(269,751)],
	[Vector2(165,398), Vector2(350,339), Vector2(117,411), Vector2(223,743)],
	[Vector2(102,358), Vector2(378,331), Vector2(149,449), Vector2(181,736)],
	[Vector2(92,317), Vector2(397,291), Vector2(198,521), Vector2(146,699)],
	[Vector2(91,292), Vector2(394,257), Vector2(226,606), Vector2(111,639)],
	[Vector2(94,281), Vector2(373,243), Vector2(256,668), Vector2(96,592)],
	[Vector2(101,276), Vector2(359,260), Vector2(281,722), Vector2(104,520)],
	[Vector2(108,286), Vector2(354,318), Vector2(268,759), Vector2(116,449)],
	[Vector2(121,317), Vector2(353,385), Vector2(224,760), Vector2(140,419)],
	[Vector2(147,335), Vector2(350,400), Vector2(183,754), Vector2(157,410)],
	[Vector2(200,320), Vector2(338,368), Vector2(142,740), Vector2(186,445)],
	[Vector2(266,281), Vector2(323,329), Vector2(106,707), Vector2(226,517)],
	[Vector2(305,244), Vector2(317,309), Vector2(78,640), Vector2(274,590)],
	[Vector2(323,242), Vector2(308,301), Vector2(76,593), Vector2(312,657)],
	[Vector2(332,257), Vector2(312,299), Vector2(94,515), Vector2(332,721)],
]

func project_landmark(point: Vector3) -> Vector2:
	# Pinhole camera, 34 degrees to the front of the runner.
	var azimuth := deg_to_rad(34.)
	var x := point.x*cos(azimuth)+point.z*sin(azimuth)
	var depth := point.z*cos(azimuth)-point.x*sin(azimuth)
	return Vector2(222,499) + Vector2(443*x,269-443*point.y)/(1.-443.*depth/2048.)

func check_sprint_poses(rig: Skeleton3D, player: AnimationPlayer) -> void:
	check(absf(player.current_animation_length-16./30.) < .001,"sprint repeats every 16 frames at 30 fps")
	var bones := ["hand_R","hand_L","foot_R","foot_L"]
	var mean_error := Vector2.ZERO
	var peak_error := Vector2.ZERO
	for frame in SPRINT_TARGETS.size():
		player.seek(frame/30.,true)
		for j in 4:
			var pose := rig.get_bone_global_pose(rig.find_bone(bones[j]))
			# Estimate the centre of the curled fingers from the wrist.
			var point := pose.origin
			if j < 2:
				point = pose * Vector3(-.065 if j == 0 else .065,-.041,0.)
			var error := project_landmark(point).distance_to(SPRINT_TARGETS[frame][j])
			var group := 0 if j < 2 else 1
			mean_error[group] += error / 32.
			peak_error[group] = maxf(peak_error[group],error)
	print("fists and ankles in reference pixels, mean ",mean_error,", peak ",peak_error)
	check(mean_error.x < 14 and peak_error.x < 32,"both hands track all 16 poses")
	check(mean_error.y < 24 and peak_error.y < 49,"foot contact and heel recovery track all 16 poses")
