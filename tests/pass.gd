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
	for i in 12: await physics_frame
	print("Scene ready in ",Time.get_ticks_msec()-start," ms")
	check(hero.is_on_floor(),"spawn is on the path")
	var rig: Skeleton3D = hero.actor.get_node("Skeleton3D")
	check(rig.get_bone_count()==60 and rig.find_bone("TailL_3") >= 0 and rig.find_bone("TailR_3") >= 0, "Miku rig and both hair chains")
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
	hero.position = Vector3(0,main.altitude(0,46.6)+.91,46.6)
	touch.index = 0
	touch.pressed = true
	touch.position = Vector2(150,290)
	root.push_input(touch,true)
	stick.position = touch.position+Vector2(0,125)
	root.push_input(stick,true)
	for i in 85: await physics_frame
	check(hero.position.z > 46.9 and hero.position.z <= 47 and hero.is_on_floor(),"southern ridge blocks the drop")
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
	check(travel > .055 and travel < .09 and nod < .10,"bounded weight transfer")
	for start in [0,60]:
		check(hips[start]-hips[start+15] > .025 and hips[start+44]-hips[start+15] > .055,"load after contact and rise after push-off")
	check(max_step < .007, "smooth head movement including the loop boundary")
	check(contacts.x > 15 and contacts.y > 15, "both legs alternate in the run")
	check(slide < .012,"planar toe slip within 12 mm at gameplay speed")
	print(clip," elbow ",elbow_angles.min()," to ",elbow_angles.max(),", knee ",knee_angles.min()," to ",knee_angles.max())
	check(elbow_angles.min() > 78 and elbow_angles.max() < 117 and elbow_angles.max()-elbow_angles.min() > 12,"elbow stays bent with a relaxed swing")
	check(knee_angles.min() > 13 and knee_angles.max() < 135,"knee stays soft through reach and recovery")
	print(clip," alignment ",knee_offset," ",foot_offset," ",shoulder_tilt," ",wrist_inset)
	check(knee_offset < .012 and foot_offset < .009,"knees track the hips and feet point forward")
	check(shoulder_tilt > .032 and shoulder_tilt < .065 and wrist_inset < .04,"visible shoulder lift with controlled cross-body swing")
	var arc: float = hand_heights.max() - hand_heights.min()
	var width: float = hand_widths.max() - hand_widths.min()
	print(clip," wrist arc relative to chest ",arc," by ",width)
	check(arc > .27 and width > .105 and width < .16,"wrist moves up and inward relative to the chest")
	check(counter_swing,"opposite shoulder leads at contact")
	player.play("idle",0)
	player.advance(0)

func flexion(rig: Skeleton3D, a: int, b: int, c: int) -> float:
	var joint := rig.get_bone_global_pose(b).origin
	var upper := joint - rig.get_bone_global_pose(a).origin
	var lower := rig.get_bone_global_pose(c).origin - joint
	return rad_to_deg(upper.angle_to(lower))
