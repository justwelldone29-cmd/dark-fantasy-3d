extends SceneTree
# Bake onto this specific paladin rig once. Keep the downloaded library untouched.
func _initialize() -> void:
	var model := preload("res://art/pass/paladin.glb").instantiate()
	var sk := model.find_child("Skeleton3D",true,false) as Skeleton3D
	var source := preload("res://art/pass/movement.res")
	var idle := source.get_animation("idle")
	var result := AnimationLibrary.new()
	for name_value in ["idle","walk","run"]:
		var clip := source.get_animation(name_value).duplicate() as Animation
		clip.loop_mode = Animation.LOOP_LINEAR
		var running: bool = name_value=="run"
		var moving: bool = name_value!="idle"
		var pelvis := clip.find_track(NodePath(str(clip.track_get_path(1))),Animation.TYPE_POSITION_3D)
		assert(pelvis>=0)
		var frames := clip.track_get_key_count(pelvis)
		var heights := PackedFloat32Array()
		for frame in frames:
			var hip: Vector3 = clip.track_get_key_value(pelvis,frame)
			sk.set_bone_pose_position(1,hip)
			for i in clip.get_track_count():
				if clip.track_get_type(i)!=Animation.TYPE_ROTATION_3D: continue
				var joint := sk.find_bone(str(clip.track_get_path(i)).get_slice(":",1))
				var turn: Quaternion = clip.track_get_key_value(i,frame)
				if moving:
					var neutral: Quaternion = idle.track_get_key_value(i,0)
					var factor := .80 if running else .60
					if joint in [1,12,13]: factor = .74 if running else .55
					turn = neutral.slerp(turn,factor)
				if joint in [15,39]:
					var parent := sk.get_bone_global_pose(sk.get_bone_parent(joint)).basis.orthonormalized()
					var offset := Basis(Vector3.BACK,-.49 if joint==15 else .49)
					offset = Basis(Vector3.RIGHT,-.32)*offset
					turn = (parent.inverse()*offset*parent).get_rotation_quaternion()*turn
				if joint in [16,40] and not running:
					var upper := sk.get_bone_global_pose(sk.get_bone_parent(joint)).basis.orthonormalized()
					var correction := Basis(Vector3.RIGHT,.29 if not moving else .14)
					turn = (upper.inverse()*correction*upper).get_rotation_quaternion()*turn
				sk.set_bone_pose_rotation(joint,turn)
				clip.track_set_key_value(i,frame,turn.normalized())
			var low := INF
			for b in [5,6,10,11]: low = minf(low,sk.get_bone_global_pose(b).origin.y)
			var lift := clampf((low-8)*.16,0,4.2) if running else 0.0
			heights.append(hip.y+6.6-low+lift if moving else hip.y)
		for i in frames:
			var hip: Vector3 = clip.track_get_key_value(pelvis,i)
			hip.y = heights[i]*.5+(heights[posmod(i-1,frames-1)]+heights[(i+1)%(frames-1)])*.25
			clip.track_set_key_value(pelvis,i,hip)
		result.add_animation(name_value,clip)
	model.free()
	quit(ResourceSaver.save(result,"res://art/pass/gait.res"))
