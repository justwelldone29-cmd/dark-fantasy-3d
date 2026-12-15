extends SkeletonModifier3D
# Upper-body layer; locally rotate the shoulder/elbow while preserving locomotion.
var amount := 0.0
var both := false
var release_kick := 0.0
var hand_world := Vector3.ZERO
var has_pose := false

func _process_modification() -> void:
	has_pose = false
	if amount <= .001: return
	var rig := get_skeleton()
	if rig == null: return
	_arm(rig,"R",1.0)
	if both: _arm(rig,"L",-1.0)
	var hand := rig.find_bone("hand_R")
	if hand >= 0:
		hand_world = rig.to_global(rig.get_bone_global_pose(hand).origin)
		has_pose = true

func _arm(rig: Skeleton3D, side: String, sign_x: float) -> void:
	var upper := rig.find_bone("upper_arm_"+side)
	var lower := rig.find_bone("forearm_"+side)
	var hand := rig.find_bone("hand_"+side)
	if upper < 0 or lower < 0 or hand < 0: return
	var posture := rig.get_bone_global_pose(upper)
	var length := rig.get_bone_global_pose(lower).origin.distance_to(posture.origin)
	var goal := posture.origin+Vector3(sign_x*.28,-.38+release_kick*.19,.84).normalized()*length
	_aim_bone(rig,upper,lower,goal,.83*amount)
	var elbow := rig.get_bone_global_pose(lower).origin
	_aim_bone(rig,lower,hand,elbow+Vector3(sign_x*.10,.62-release_kick*.39,.86),.85*amount)

func _aim_bone(rig: Skeleton3D, bone: int, child: int, goal: Vector3, weight: float) -> void:
	var g := rig.get_bone_global_pose(bone)
	var cur := (rig.get_bone_global_pose(child).origin-g.origin).normalized()
	var direction := (goal-g.origin).normalized()
	if cur.length_squared()<.9 or direction.length_squared()<.9: return
	var desired := Quaternion(cur,direction)*g.basis.get_rotation_quaternion()
	var parent := rig.get_bone_parent(bone)
	var local := (rig.get_bone_global_pose(parent).basis.get_rotation_quaternion().inverse()*desired if parent>=0 else desired)
	rig.set_bone_pose_rotation(bone,rig.get_bone_pose_rotation(bone).slerp(local,weight))
