extends CharacterBody3D
var actor := preload("res://art/pass/paladin.glb").instantiate()
var animation := AnimationPlayer.new()
var steer := Vector2.ZERO
var move_id := -1
var look_id := -1
var origin := Vector2.ZERO
var first := false
@onready var head: Node3D = $Orbit

func _ready() -> void:
	add_child(actor)
	actor.scale = Vector3.ONE*.00955
	actor.position.y = -.941
	actor.rotation.y = PI
	actor.find_child("bastardsword",true,false).hide()
	actor.add_child(animation)
	animation.add_animation_library("",preload("res://art/pass/movement.res"))
	for clip in ["idle","walk","run"]:
		animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	animation.mixer_applied.connect(_shoulders)
	animation.play("idle")
	animation.advance(0)
	$Orbit/Arm.add_excluded_object(get_rid())

func rotate_view(motion: Vector2) -> void:
	head.rotation.y -= motion.x*.0034
	head.rotation.x = clampf(head.rotation.x-motion.y*.003,-.92,.9)

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			if e.position.x<get_viewport().get_visible_rect().size.x*.44 and move_id<0:
				move_id=e.index
				origin=e.position
			elif look_id<0: look_id=e.index
		else:
			if e.index==move_id:
				steer=Vector2.ZERO
				move_id=-1
			if e.index==look_id: look_id=-1
	if e is InputEventScreenDrag:
		if e.index==move_id: steer=((e.position-origin)/110.).limit_length()
		elif e.index==look_id: rotate_view(e.relative)
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and not OS.has_feature("mobile"):
		rotate_view(e.relative)
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_V:
		first = not first
		actor.visible = not first
		$Orbit/Arm.spring_length = 0 if first else 3.8
		$Orbit/Arm.position.x = 0 if first else .78

func _physics_process(dt: float) -> void:
	var stick := steer+Vector2(int(Input.is_key_pressed(KEY_D))-int(Input.is_key_pressed(KEY_A)),int(Input.is_key_pressed(KEY_S))-int(Input.is_key_pressed(KEY_W)))
	var dir := Basis(Vector3.UP,head.rotation.y)*Vector3(stick.x,0,stick.y).limit_length()
	var moving := dir.length()>.08
	var running := moving and (steer.length()>.83 or Input.is_key_pressed(KEY_SHIFT))
	var speed := 4.65 if running else 2.45
	velocity = Vector3(dir.x*speed,velocity.y-18*dt,dir.z*speed)
	if moving: actor.rotation.y=lerp_angle(actor.rotation.y,atan2(dir.x,dir.z),minf(1,dt*10))
	var clip := "run" if running else ("walk" if moving else "idle")
	if animation.current_animation!=clip: animation.play(clip,.23)
	move_and_slide()
	if position.y < -15: position=Vector3(0,1,0)

# Коррекция разведения плеч после переноса движений с другого рига.
func _shoulders() -> void:
	var skeleton := actor.find_child("Skeleton3D",true,false) as Skeleton3D
	for id in ["L_arm_015","R_arm_039"]:
		var joint := skeleton.find_bone(id)
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(joint)).basis.orthonormalized()
		var turn := Basis(Vector3.BACK,-.44 if id=="L_arm_015" else .44)
		turn = Basis(Vector3.RIGHT,-.21)*turn
		var basis_value := parent.inverse()*turn*parent
		skeleton.set_bone_pose_rotation(joint,basis_value.get_rotation_quaternion()*skeleton.get_bone_pose_rotation(joint))
