extends SkeletonModifier3D
## Additive casting layer. World-space sockets are sampled *after* animation
## and the two-bone solves; the game does not emit from an idle hand bone.
var has_pose := false
var hand_world := Vector3.ZERO
var off_hand_world := Vector3.ZERO
var amount := 0.0
var gesture := 0
var aim_pitch := 0.0
var load_pose := 0.0
var thrust := 0.0
var recoil := 0.0
var elapsed := 0.0
var release_age := -1.0
var joints := {}
# Each entry is [right wind-up, right extension, left wind-up, left extension].
# Coordinates are metres from the animated shoulder, in rig space (+Z forward).
const KEYS := [
	[Vector3(-.31,-.01,.14),Vector3(-.23,-.025,.36),Vector3(-.10,-.18,.16),Vector3(-.19,-.19,.20)], # Flames: sweep forward
	[Vector3(-.22,.19,.12),Vector3(-.27,-.015,.33),Vector3(-.12,-.12,.15),Vector3(-.21,-.19,.18)], # Frostbite: unfurl
	[Vector3(-.29,.19,.08),Vector3(-.21,.095,.35),Vector3(-.10,-.16,.13),Vector3(-.17,-.19,.16)], # Sparks: snap
	[Vector3(-.34,.19,-.09),Vector3(-.24,.13,.34),Vector3(-.11,-.16,.15),Vector3(-.21,-.19,.18)], # Firebolt: throw
	[Vector3(-.28,.25,-.08),Vector3(-.24,.13,.34),Vector3(-.14,-.12,.15),Vector3(-.20,-.18,.18)], # Ice Spike: jab
	[Vector3(-.32,-.05,.10),Vector3(-.21,.145,.35),Vector3(-.24,-.07,.12),Vector3(-.04,-.10,.33)], # Fireball: cup and hurl
	[Vector3(-.32,.22,-.06),Vector3(-.29,.13,.31),Vector3(-.18,-.07,.13),Vector3(-.08,.04,.30)], # Chain: sweeping lash
	[Vector3(-.30,.26,-.04),Vector3(-.25,.17,.31),Vector3(-.13,-.11,.22),Vector3(-.19,-.09,.27)], # Spear: high draw
	[Vector3(-.29,.29,.12),Vector3(-.40,-.08,.07),Vector3(-.29,.29,.12),Vector3(-.40,-.08,.07)], # Storm: overhead to outward
	[Vector3(-.26,.12,.18),Vector3(.01,.02,.43),Vector3(-.26,.12,.18),Vector3(.01,.02,.43)], # Beam: hold both hands forward
]

func strike() -> void:
	release_age = 0.0

func update_motion(dt: float, charging: bool, channeling: bool, charge_progress: float, pitch: float) -> void:
	elapsed += dt
	aim_pitch = lerpf(aim_pitch,clampf(pitch,-.55,.55),1.0-exp(-dt*12.0))
	if release_age >= 0.0:
		release_age += dt
		if release_age >= (.64 if gesture==8 else .43): release_age = -1.0
	var active := charging or channeling or release_age >= 0.0
	amount = move_toward(amount,1.0 if active else 0.0,dt*(12.0 if active else 5.2))
	if charging:
		load_pose = smoothstep(0.0,.95,charge_progress)
		thrust = 0.0
		recoil = 0.0
	elif channeling:
		thrust = move_toward(thrust,1.0,dt*17.0)
		load_pose = 1.0
		recoil = .047*(.5+.5*sin(elapsed*(29.0 if gesture in [2,9] else 16.0)))
	elif release_age >= 0.0:
		var t := release_age
		var hold := .24 if gesture==8 else .11
		thrust = smoothstep(0.0,.062,t)*(1.0-smoothstep(hold,hold+.31,t))
		recoil = .29*sin(PI*smoothstep(.06,.30,t))
	else:
		recoil = move_toward(recoil,0.0,dt*4.0)

func _process_modification() -> void:
	has_pose = false
	if amount <= .001: return
	var rig := get_skeleton()
	if rig == null: return
	if joints.is_empty():
		for side in ["R","L"]:
			for n in ["upper_arm","forearm","hand","f_middle_01","f_index_01","f_pinky_01"]:
				joints[n+"_"+side] = rig.find_bone(n+"_"+side)
		for n in ["spine_002","spine_003","neck"]: joints[n] = rig.find_bone(n)
	var s := ease(amount,.55)
	var wide := gesture in [5,8,9]
	var twist := 0.0 if wide else lerpf(.40,-.24,thrust)*load_pose
	var lean := lerpf(-.19,.23,thrust)-recoil*.35
	_rotate(rig,joints.spine_002,Quaternion(Vector3.UP,twist*.44*s)*Quaternion(Vector3.RIGHT,lean*.48*s))
	_rotate(rig,joints.spine_003,Quaternion(Vector3.UP,twist*.56*s)*Quaternion(Vector3.RIGHT,lean*.52*s))
	_rotate(rig,joints.neck,Quaternion(Vector3.UP,-twist*.54*s)*Quaternion(Vector3.RIGHT,(aim_pitch*.32-lean*.46)*s))
	var k: Array = KEYS[gesture]
	hand_world = _arm(rig,"R",k[0],k[1],s)
	off_hand_world = _arm(rig,"L",k[2],k[3],s*(1.0 if wide or gesture==6 else .56))
	has_pose = true

func _rotate(rig: Skeleton3D, i: int, delta: Quaternion) -> void:
	if i < 0: return
	var g := rig.get_bone_global_pose(i).basis.get_rotation_quaternion()
	_orient(rig,i,delta*g,1.0)

func _orient(rig: Skeleton3D, i: int, desired: Quaternion, weight: float) -> void:
	var parent := rig.get_bone_parent(i)
	var parent_rot := rig.get_bone_global_pose(parent).basis.get_rotation_quaternion() if parent>=0 else Quaternion.IDENTITY
	var local := (parent_rot.inverse()*desired).normalized()
	rig.set_bone_pose_rotation(i,rig.get_bone_pose_rotation(i).slerp(local,weight))

func _arm(rig: Skeleton3D, side: String, cocked: Vector3, extended: Vector3, blend: float) -> Vector3:
	var a: int = joints["upper_arm_"+side]
	var b: int = joints["forearm_"+side]
	var w: int = joints["hand_"+side]
	if mini(mini(a,b),w)<0: return rig.global_position
	var shoulder := rig.get_bone_global_pose(a).origin
	var L := shoulder.distance_to(rig.get_bone_global_pose(b).origin)
	var R := rig.get_bone_global_pose(w).origin.distance_to(rig.get_bone_global_pose(b).origin)
	var sign_x := 1.0 if side=="R" else -1.0
	var wind := Vector3(-.15,-.27,.13).lerp(cocked,load_pose)
	var offset := wind.lerp(extended,thrust)
	offset.y += aim_pitch*.39*thrust + sin(elapsed*18.0)*recoil*.10
	offset.z -= recoil*.21
	offset.x *= sign_x
	var forward := offset.normalized()
	var dist := clampf(offset.length(),absf(L-R)+.009,L+R-.006)
	var base := (L*L-R*R+dist*dist)/(2.0*dist)
	var pole := Vector3(-sign_x*.78,-1.0,-.18)
	if gesture in [3,4,7] and thrust<.5: pole.y = lerpf(.44,-1.0,thrust*2.0)
	var bend := (pole-forward*pole.dot(forward)).normalized()
	var elbow := shoulder + forward*base + bend*sqrt(maxf(0,L*L-base*base))
	_point(rig,a,b,elbow,blend)
	_point(rig,b,w,shoulder+forward*dist,blend)
	var hand := rig.get_bone_global_pose(w).origin
	var finger: int = joints["f_middle_01_"+side]
	if finger >= 0:
		var facing := Vector3(-sign_x*.13,lerpf(.72,aim_pitch+.04,thrust),lerpf(.5,1.0,thrust))
		if gesture==8: facing = Vector3(-sign_x*thrust,1-thrust*.84,.24)
		_point(rig,w,finger,hand+facing,blend*.91)
		var knuckle := rig.get_bone_global_pose(finger).origin
		return rig.to_global(hand.lerp(knuckle,.85) + facing.normalized()*.035)
	return rig.to_global(hand)

func _point(rig: Skeleton3D, bone: int, child: int, goal: Vector3, weight: float) -> void:
	var current := rig.get_bone_global_pose(bone)
	var before := (rig.get_bone_global_pose(child).origin-current.origin).normalized()
	var after := (goal-current.origin).normalized()
	if before.length_squared() < .9 or after.length_squared() < .9: return
	_orient(rig,bone,Quaternion(before,after)*current.basis.get_rotation_quaternion(),weight)
