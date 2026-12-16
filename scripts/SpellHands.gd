extends SkeletonModifier3D
## Motion authored in tools/bake_casts.py. Each clip has a normalized lead-in,
## contact at 1, then real-time follow-through or a seamless concentration loop.
const LIBRARY: AnimationLibrary = preload("res://art/miku/casting.res")
const MASTER_LIBRARY: AnimationLibrary = preload("res://art/miku/master_casts.res")
signal palms(right: Vector3, left: Vector3)

var clip: Animation
var baseline: Animation
var physics_hand := Vector3.ZERO
var clock := 0.0
var amount := 0.0
var has_pose := false
var hand_world := Vector3.ZERO
var off_hand_world := Vector3.ZERO
var looped := false
var fading := false
var pitch := 0.0
var planted := 1.0
var mix_age := 0.0
var mix_from := PackedVector4Array()
var results := PackedVector4Array()
var tracks := PackedInt32Array()
var legs := PackedByteArray()
var hips := -1
var spine := -1
var chest := -1
var right := -1
var left := -1
var right_cuff := -1
var left_cuff := -1
var arms: Array[int] = []
var hand_chain: Array[int] = []
var off_chain: Array[int] = []

func _bind() -> void:
	var rig := get_skeleton()
	hips = rig.find_bone("hips")
	spine = rig.find_bone("spine_001")
	chest = rig.find_bone("spine_003")
	right = rig.find_bone("hand_R")
	left = rig.find_bone("hand_L")
	right_cuff = rig.find_bone("Cuff_R")
	left_cuff = rig.find_bone("Cuff_L")
	arms = [rig.find_bone("upper_arm_R"),rig.find_bone("upper_arm_L")]
	for bone in rig.get_bone_count():
		var name_b := rig.get_bone_name(bone)
		tracks.append(clip.find_track(NodePath("Skeleton3D:"+name_b),Animation.TYPE_ROTATION_3D))
		legs.append(int(bone==hips or name_b.get_slice("_",0) in ["thigh","shin","foot","toe","Kneecap"]))
		results.append(Vector4(0,0,0,1))
	for i in [left,right]:
		var j: int = i
		while j>=0:
			(off_chain if i==left else hand_chain).push_front(j)
			j = rig.get_bone_parent(j)

func begin(spell_name: String, sustained: bool) -> void:
	var key:= spell_name.replace(" ","_")
	baseline = LIBRARY.get_animation(key)
	clip = MASTER_LIBRARY.get_animation(key) if MASTER_LIBRARY.has_animation(key) else baseline
	if tracks.is_empty(): _bind()
	mix_from = results.duplicate() if has_pose and amount>.45 else PackedVector4Array()
	mix_age = 0.0
	looped = sustained
	clock = 0.0
	fading = false

func relax() -> void:
	if looped or clock<1.0: fading = true

func clear() -> void:
	amount = 0.0
	has_pose = false
	clock = 0
	clip = null
	baseline = null

func advance(dt: float, aim: float, speed: float) -> void:
	planted = lerpf(planted,1.0-smoothstep(.03,1.2,speed),1.0-exp(-dt*20.0))
	pitch = lerpf(pitch,clampf(-aim,-.63,.67),1.0-exp(-dt*16.0))
	if not clip: return
	mix_age += dt
	if clock>=1:
		clock += dt
		if looped: clock = 1.0+fposmod(clock-1.0,clip.length-1.0)
		elif clock > clip.length-.17: fading = true
	amount = move_toward(amount,0.0 if fading else 1.0,dt*(5.2 if fading else 12.5))
	if fading and amount<=0.0: clear()

func _rot(index: int, parent_hips: Quaternion, take: Animation, mix_pose: bool = true) -> Quaternion:
	var q := take.rotation_track_interpolate(tracks[index],clock)
	# Cancel the gait's hip turn in the spine, not the feet. This keeps both
	# palms aimed through the stride without sliding the character's boots.
	if index==spine:
		q = parent_hips.inverse()*take.rotation_track_interpolate(tracks[hips],clock)*q
	if index==chest: q = Quaternion(Vector3.RIGHT,pitch*.34)*q
	if index in arms: q = Quaternion(Vector3.RIGHT,pitch*.62)*q
	if mix_pose and mix_age<.11 and not mix_from.is_empty():
		var v := mix_from[index]
		q = Quaternion(v.x,v.y,v.z,v.w).slerp(q,smoothstep(0,.11,mix_age))
	return q.normalized()

func _socket(xf: Transform3D, side: float) -> Vector3:
	# Hand axes in this skin's A pose. The socket sits at the open palm,
	# not at the wrist, camera or a point fixed relative to the body.
	return xf * Vector3(.075*side,-.043,.010)

# The long sleeves follow the forearms. Keep collision origins on the
# original palm tracks and place visible magic just beyond the fabric.
func _cuff(xf: Transform3D, side: float) -> Vector3:
	return xf * Vector3(.194*side,-.111,-.012)

func contact(off := false, original := false) -> Vector3:
	# Damage still samples 0.1.10's release origin. Only the rendered spell
	# and the character use the new poses.
	return _hand_from(baseline if original else clip,off,1.0,not original or clip==baseline,not original)

func _hand_from(take: Animation, off: bool, blend: float, mix_pose: bool, visual := false) -> Vector3:
	var rig := get_skeleton()
	var xf := rig.global_transform
	var parent_hips := rig.get_bone_pose_rotation(hips)
	for i in (off_chain if off else hand_chain):
		if visual and (i == left or i == right):
			var cuff := left_cuff if off else right_cuff
			return _cuff(xf * rig.get_bone_pose(cuff),1.0 if off else -1.0)
		var pos := rig.get_bone_pose_position(i)
		var rot := _rot(i,parent_hips,take,mix_pose)
		var strength := blend*(planted if i==hips else 1.0)
		if i==hips: pos=pos.lerp(take.position_track_interpolate(0,clock),strength)
		if i==hips:
			rot=rig.get_bone_pose_rotation(i).slerp(rot,strength)
			parent_hips=rot
		elif blend<1.0:
			rot=rig.get_bone_pose_rotation(i).slerp(rot,strength).normalized()
		xf=xf*Transform3D(Basis(rot),pos)
	return _socket(xf,1.0 if off else -1.0)

func _process_modification() -> void:
	if clip==null or amount<=0.0: return
	var rig := get_skeleton()
	var blend := smoothstep(0,1,amount)
	if clip!=baseline: physics_hand=_hand_from(baseline,false,blend,false)
	var base := rig.get_bone_pose_position(hips)
	rig.set_bone_pose_position(hips,base.lerp(clip.position_track_interpolate(0,clock),blend*planted))
	var parent_hips := rig.get_bone_pose_rotation(hips)
	for i in tracks.size():
		if tracks[i]<0: continue
		var strength := blend*(planted if legs[i] else 1.0)
		var q := _rot(i,parent_hips,clip)
		var rot := rig.get_bone_pose_rotation(i).slerp(q,strength).normalized()
		rig.set_bone_pose_rotation(i,rot)
		if i==hips: parent_hips = rot
		results[i] = Vector4(rot.x,rot.y,rot.z,rot.w)
	if clip==baseline: physics_hand=_socket(rig.global_transform*rig.get_bone_global_pose(right),-1)
	hand_world = _cuff(rig.global_transform*rig.get_bone_global_pose(right_cuff),-1)
	off_hand_world = _cuff(rig.global_transform*rig.get_bone_global_pose(left_cuff),1)
	has_pose = true
	palms.emit(hand_world,off_hand_world)
