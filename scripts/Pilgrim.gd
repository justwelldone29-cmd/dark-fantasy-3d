extends CharacterBody3D
const STICK_RADIUS := 110.0
const RUN_THRESHOLD := .5
const SPRINT_THRESHOLD := .83
const STRIDES := {"walk":1.48, "run":3.6, "launch":6.552, "sprint":5.85}
var travel := Vector3.ZERO
var sprinting := false
var jogging := false
var burst := 0.0
var cooldown := 0.0
@onready var view: Camera3D = $Orbit/Arm/View
const WALKABLE := Rect2(-127,-95,254,286)
var actor := preload("res://art/agnes/agnes.glb").instantiate()
var animation: AnimationPlayer = actor.get_node("AnimationPlayer")
var camera_height: float
var cast_frame := 0.0
var steer := Vector2.ZERO
var move_id := -1
var look_id := -1
var origin := Vector2.ZERO
var first := false
var stick_display := Control.new()
@onready var head: Node3D = $Orbit

func _ready() -> void:
	add_child(actor)
	actor.position.y = -.90
	actor.rotation.y = PI
	camera_height = position.y
	for clip in ["idle", "walk", "run", "sprint", "launch"]:
		animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	animation.play("idle")
	animation.advance(0)
	$Orbit/Arm.add_excluded_object(get_rid())
	var overlay := CanvasLayer.new()
	add_child(overlay)
	stick_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(stick_display)
	stick_display.draw.connect(_draw_stick)

func _draw_stick() -> void:
	if move_id < 0: return
	var shade := Color(.04,.06,.08,.28)
	var bright := Color(.98,.85,.58,.86) if steer.length() > SPRINT_THRESHOLD else Color(1,1,1,.62)
	var center := steer*STICK_RADIUS
	stick_display.draw_circle(Vector2.ZERO,STICK_RADIUS,shade)
	stick_display.draw_arc(Vector2.ZERO,STICK_RADIUS*RUN_THRESHOLD,0,TAU,48,Color(1,1,1,.35),1.4,true)
	stick_display.draw_arc(Vector2.ZERO,STICK_RADIUS*SPRINT_THRESHOLD,0,TAU,64,bright,1.8,true)
	stick_display.draw_circle(center,27,shade)
	stick_display.draw_circle(center,24,bright,false,3,true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		move_id = -1
		look_id = -1
		steer = Vector2.ZERO
		travel = Vector3.ZERO
		sprinting = false
		burst = 0.0
		stick_display.queue_redraw()

func rotate_view(motion: Vector2) -> void:
	head.rotation.y -= motion.x*.0034
	head.rotation.x = clampf(head.rotation.x-motion.y*.003,-.92,.9)

func _input(e: InputEvent) -> void:
	var battle: Node3D = get_parent().get_node_or_null("Magic")
	if battle != null and battle.handle_input(e): return
	if e is InputEventScreenTouch:
		if e.pressed and not e.canceled:
			if e.position.x<get_viewport().get_visible_rect().size.x*.5 and move_id<0:
				move_id=e.index
				origin=e.position
				stick_display.position=origin
				stick_display.queue_redraw()
			elif look_id<0: look_id=e.index
		else:
			if e.index==move_id:
				steer=Vector2.ZERO
				move_id=-1
				stick_display.queue_redraw()
			if e.index==look_id: look_id=-1
	if e is InputEventScreenDrag:
		if e.index==move_id:
			steer=((e.position-origin)/STICK_RADIUS).limit_length()
			stick_display.queue_redraw()
		elif e.index==look_id: rotate_view(e.relative)
	if e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT and not OS.has_feature("mobile"):
		rotate_view(e.relative)
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_V:
		first = not first
		actor.visible = not first
		$Orbit/Arm.spring_length = 0 if first else 3.8
		$Orbit/Arm.position.x = 0 if first else .78

func _play_motion(clip: String, blend: float) -> void:
	var old := animation.current_animation
	if old == clip: return
	var phase := animation.current_animation_position / maxf(animation.current_animation_length, .001)
	animation.play(clip, blend)
	if old in STRIDES and clip in STRIDES:
		animation.seek(phase * animation.current_animation_length)
	animation.speed_scale = 1.0

func _physics_process(dt: float) -> void:
	var battle: Node3D = get_parent().get_node_or_null("Magic")
	if battle != null and (battle.dead or battle.menu_open): return
	if battle != null and (battle.casting or battle.release_left>0.0):
		var aim := -view.global_basis.z
		actor.rotation.y = rotate_toward(actor.rotation.y,atan2(aim.x,aim.z),dt*10.0)
	var keys := Vector2(int(Input.is_key_pressed(KEY_D))-int(Input.is_key_pressed(KEY_A)),
		int(Input.is_key_pressed(KEY_S))-int(Input.is_key_pressed(KEY_W)))
	var stick := (steer+keys).limit_length()
	var amount := stick.length()
	var moving := amount > .08
	# Different engagement and release thresholds prevent flicker near a ring.
	var dash := Input.is_key_pressed(KEY_SHIFT) or steer.length() > (SPRINT_THRESHOLD - .065 if sprinting else SPRINT_THRESHOLD)
	var jog := amount > (RUN_THRESHOLD - .05 if jogging else RUN_THRESHOLD)
	if keys.length_squared() > 0: jog = not Input.is_key_pressed(KEY_CTRL)
	jogging = moving and jog
	var was_sprinting := sprinting
	sprinting = moving and dash
	burst = maxf(0.0, burst-dt)
	cooldown = maxf(0.0, cooldown-dt)
	if sprinting and not was_sprinting and cooldown <= 0.0:
		burst = .28
		cooldown = .72
	if not sprinting: burst = 0.0
	var heading := Basis(Vector3.UP,head.rotation.y)*Vector3(stick.x,0,stick.y).normalized()
	var target_speed := 0.0
	var turn := 0.0
	if moving:
		if sprinting:
			target_speed = 5.85 + 1.7 * smoothstep(.0,.21,burst)
		elif jogging:
			target_speed = lerpf(2.85,3.8,clampf((amount-RUN_THRESHOLD)/.32,0,1))
		else:
			target_speed = 1.48 if keys.length_squared() > 0 else lerpf(.53,1.8,smoothstep(.08,RUN_THRESHOLD,amount))
		var desired_yaw := atan2(heading.x,heading.z)
		turn = angle_difference(actor.rotation.y,desired_yaw)
		if battle == null or not (battle.casting or battle.release_left>0.0):
			actor.rotation.y = rotate_toward(actor.rotation.y,desired_yaw,dt*12.8)
	var bank := clampf(-turn*.39,-.21,.21)*smoothstep(1.7,5.2,travel.length())
	actor.rotation.z = lerpf(actor.rotation.z,bank,1.0-exp(-dt*11.0))
	var acceleration := 64.0 if burst>0.0 else 31.0
	if not moving: acceleration = 39.0
	travel = travel.move_toward(heading*target_speed,dt*acceleration)
	velocity = Vector3(travel.x,velocity.y-18*dt,travel.z)
	move_and_slide()
	var pace := Vector2(get_real_velocity().x,get_real_velocity().z).length()
	var old := animation.current_animation
	if moving and pace > .1:
		var clip := "walk"
		if sprinting: clip = "launch" if burst>0 else "sprint"
		elif jogging: clip = "run"
		_play_motion(clip,.078 if clip=="launch" else .145)
		var rate := clampf(pace / STRIDES[clip],.39,1.38)
		animation.speed_scale = lerpf(animation.speed_scale,rate,1.0-exp(-dt*23.0))
	elif old in ["run","sprint","launch"]:
		var phase := animation.current_animation_position/animation.current_animation_length
		_play_motion("brake_l" if phase<.24 or phase>.74 else "brake_r",.106)
	elif not old.begins_with("brake") or animation.current_animation_position >= .252:
		_play_motion("idle",.18)
	# Keep high frequency changes of terrain height out of the follow camera.
	camera_height = lerpf(camera_height,position.y,1.0-exp(-dt*12.0))
	camera_height = clampf(camera_height,position.y-.16,position.y+.16)
	head.position.y = .62 + camera_height - position.y
	var framing := smoothstep(2.8,5.8,pace)
	# Continuous shoulder follow, not a cut to a spell camera. Keep the
	# original crosshair ray, thumb controls and spring-arm collision.
	var combat: bool = battle != null and ((battle.casting and not battle.fired) or battle.release_left>0.0)
	var goal := (1.0-.64*framing) if combat and not first else 0.0
	cast_frame = lerpf(cast_frame,goal,1.0-exp(-dt*(6.8 if combat else 4.9)))
	view.fov = lerpf(view.fov,58.0+framing*4.0+2.0*burst/.28-3.0*cast_frame,1.0-exp(-dt*7.0))
	$Orbit/Arm.spring_length = 0.0 if first else 3.8-.78*cast_frame
	var offset := 0.0 if first else lerpf(.78,.28,framing)+.18*cast_frame
	$Orbit/Arm.position.x = lerpf($Orbit/Arm.position.x,offset,1.0-exp(-dt*7.0))
	# The surrounding peaks are scenery outside the solid terrain tile.
	position.x = clampf(position.x,WALKABLE.position.x,WALKABLE.end.x)
	position.z = clampf(position.z,WALKABLE.position.y,WALKABLE.end.y)
	if position.y < -53: position=Vector3(0,1,0)

# Defeat owns the actor transform during the short collapse, not the camera
# or the collision body. Respawn cancels it immediately and resets traversal.
var fall_motion: Tween

func fall() -> void:
	if fall_motion != null: fall_motion.kill()
	fall_motion = create_tween().set_parallel(true)
	fall_motion.tween_property(actor,"rotation:z",1.56,.56).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	fall_motion.tween_property(actor,"position:y",-1.02,.58).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	animation.pause()

func stand_up() -> void:
	cast_frame = 0.0
	if fall_motion != null: fall_motion.kill()
	actor.rotation = Vector3(0,PI,0)
	actor.position = Vector3(0,-.90,0)
	animation.play("idle")
