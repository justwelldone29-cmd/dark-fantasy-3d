extends CharacterBody3D
const STICK_RADIUS := 110.0
const SPRINT_THRESHOLD := .83
const WALKABLE := Rect2(-63,-95,126,142)
var actor := preload("res://art/pass/paladin.glb").instantiate()
var animation := AnimationPlayer.new()
var steer := Vector2.ZERO
var move_id := -1
var look_id := -1
var origin := Vector2.ZERO
var first := false
var stick_display := Control.new()
@onready var head: Node3D = $Orbit

func _ready() -> void:
	add_child(actor)
	actor.scale = Vector3.ONE*.00955
	actor.position.y = -.941
	actor.rotation.y = PI
	var scabbard := actor.find_child("BastardScabbard",true,false) as Node3D
	var sword := actor.find_child("bastardsword",true,false) as Node3D
	sword.reparent(scabbard,false)
	sword.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*.89),Vector3(0,-12,0))
	scabbard.rotate_object_local(Vector3.BACK,-.39)
	actor.add_child(animation)
	animation.add_animation_library("",preload("res://art/pass/gait.res"))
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
	stick_display.draw_arc(Vector2.ZERO,STICK_RADIUS*SPRINT_THRESHOLD,0,TAU,64,bright,1.8,true)
	stick_display.draw_circle(center,27,shade)
	stick_display.draw_circle(center,24,bright,false,3,true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		move_id = -1
		look_id = -1
		steer = Vector2.ZERO
		stick_display.queue_redraw()

func rotate_view(motion: Vector2) -> void:
	head.rotation.y -= motion.x*.0034
	head.rotation.x = clampf(head.rotation.x-motion.y*.003,-.92,.9)

func _input(e: InputEvent) -> void:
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

func _physics_process(dt: float) -> void:
	var stick := steer+Vector2(int(Input.is_key_pressed(KEY_D))-int(Input.is_key_pressed(KEY_A)),int(Input.is_key_pressed(KEY_S))-int(Input.is_key_pressed(KEY_W)))
	var dir := Basis(Vector3.UP,head.rotation.y)*Vector3(stick.x,0,stick.y).limit_length()
	var moving := dir.length()>.08
	var running := moving and (steer.length()>SPRINT_THRESHOLD or Input.is_key_pressed(KEY_SHIFT))
	var speed := 3.8 if running else 1.86
	if not moving: dir = Vector3.ZERO
	velocity = Vector3(dir.x*speed,velocity.y-18*dt,dir.z*speed)
	if moving: actor.rotation.y=lerp_angle(actor.rotation.y,atan2(dir.x,dir.z),minf(1,dt*10))
	var clip := "run" if running else ("walk" if moving else "idle")
	if animation.current_animation!=clip: animation.play(clip,.18)
	animation.speed_scale = maxf(.48,dir.length()*1.14) if moving else .7
	move_and_slide()
	# The surrounding peaks are scenery outside the solid terrain tile.
	position.x = clampf(position.x,WALKABLE.position.x,WALKABLE.end.x)
	position.z = clampf(position.z,WALKABLE.position.y,WALKABLE.end.y)
	if position.y < -15: position=Vector3(0,1,0)
