extends CharacterBody3D
const Bodies := [preload("res://art/keep/malenia_duelist.glb"), preload("res://art/keep/malenia_goddess.glb")]
const Effects := preload("res://scripts/MaleniaFx.gd")
const HEALTH := [298.0,282.0]
const TITLES := ["Маления  I  ·  Клинок Микеллы","Маления  II  ·  Богиня гнили"]
const FIRST := ["thrust","dance","thrust","dance"]
const SECOND := ["echo","dance","bloom","thrust"]
const CUES := {"thrust":"Прокол   ·   Шагни в сторону","dance":"Танец   ·   Выйди за дугу",
	"bloom":"Алое цветение   ·   Покинь круг","echo":"Фантомы   ·   Между линиями"}
const WINDS := {"thrust":1.28,"dance":1.49,"bloom":1.91,"echo":1.58}
const DAMAGE := {"thrust":21.,"dance":25.,"bloom":31.,"echo":24.}
const RECOVER := {"thrust":.88,"dance":.94,"bloom":1.36,"echo":.73}
const HOLD := {"thrust":.28,"dance":.55,"bloom":.63,"echo":.42}
const HEIGHT := 1.04
const SIZE := 1.15
const FAN_ANGLE := 1.095
const FAN_RADIUS := 4.65
const BLOOM_RADIUS := 3.24
const LEASH := 13.3

var court: Node3D
var battle: Node3D
var model: Node3D
var forms: Array[Node3D] = []
var rigs: Array[Skeleton3D] = []
var players: Array[AnimationPlayer] = []
var rig: Skeleton3D
var animation: AnimationPlayer
var effects := Effects.new()
var warning: Label
var hand_indices := PackedInt32Array()
var home := Vector3.ZERO
var capacity := 298.
var hp := capacity
var title: String = TITLES[0]
var aggressive := false
var dead_time := 0.
var phase := 1
var attack := ""
var windup := 0.
var duration := 0.
var active := -1.
var cooldown := 0.
var recovery := 0.
var sequence := 0
var strikes := 0
var connected := false
var changing_phase := false
var rot_left := 0.
var rot_clock := 0.
var burn := 0.
var frost := 0.
var clock := 0.
var trailing := 0.
var tint := Effects.GOLD
var aim := Vector3.FORWARD
var source := Vector3.ZERO
var landing := Vector3.ZERO
var second := Vector3.FORWARD

func setup(arena: Node3D,system: Node3D) -> void:
	court = arena
	battle = system
	home = court.to_global(Vector3(0,HEIGHT,0))
	var collision := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.height = 2.05
	shape.radius = .39
	collision.shape = shape
	add_child(collision)
	var mobile := OS.has_feature("mobile") or "--mobile-fx" in OS.get_cmdline_user_args()
	for asset in Bodies:
		var actor: Node3D = asset.instantiate()
		add_child(actor)
		actor.hide()
		actor.position.y = -HEIGHT
		actor.scale = Vector3.ONE*SIZE
		forms.append(actor)
		rigs.append(actor.find_children("*","Skeleton3D",true,false)[0])
		var motion := actor.find_child("AnimationPlayer",true,false) as AnimationPlayer
		motion.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		for clip in ["idle","idle_bloom","stalk"]:
			if motion.has_animation(clip): motion.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		players.append(motion)
		if mobile:
			for mesh in actor.find_children("*Wing*","MeshInstance3D",true,false):
				mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	warning = battle._label("",18)
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	battle._at(warning,Vector2(.5,0),Rect2(-225,63,450,35))
	add_child(effects)
	effects.setup(battle.world)
	reset_enemy()

func _play(clip: String,blend := .13) -> void:
	animation.play(clip,blend)

func _animation_tick(dt: float,weight: float) -> void:
	var clip := animation.current_animation
	if not clip.is_empty(): animation.advance(dt*weight*animation.get_animation(clip).length)
	else: animation.advance(dt)

func _idle() -> void:
	_play("idle" if phase==1 else "idle_bloom")

func _show_form(index: int) -> void:
	if model!=null: model.hide()
	model = forms[index]
	rig = rigs[index]
	animation = players[index]
	hand_indices = PackedInt32Array([rig.find_bone("hand_R"),rig.find_bone("hand_L")])
	model.position.y = -HEIGHT
	model.show()

func _clear_attack() -> void:
	attack = ""
	windup = 0.
	active = -1.
	recovery = 0.
	connected = false
	warning.hide()
	for palm in effects.palms: palm.hide()
	for mark in effects.seals: mark.hide()

func reset_enemy() -> void:
	_clear_attack()
	effects.reset()
	global_position = home
	rotation = court.rotation
	capacity = HEALTH[0]
	hp = capacity
	aggressive = false
	burn = 0.
	frost = 0.
	rot_left = 0.
	rot_clock = 0.
	dead_time = 0.
	collision_layer = 0
	collision_mask = 0
	velocity = Vector3.ZERO
	phase = 1
	sequence = 0
	cooldown = .61
	clock = 0.
	trailing = 0.
	changing_phase = false
	title = TITLES[0]
	_show_form(0)
	_idle()
	animation.advance(0.)

func focus_point() -> Vector3:
	return global_position+Vector3.UP*.36

func status_suffix() -> String:
	if changing_phase: return "   ·   Пробуждение"
	if burn>0.: return "  ·  Огонь"
	if frost>0.: return "  ·  Лёд"
	return ""

func take_hit(damage: float,element: String) -> void:
	if not aggressive or hp<=0. or changing_phase: return
	if element=="fire": burn=2.
	if element=="frost": frost=2.4
	_damage(damage)

func _damage(amount: float) -> void:
	hp = maxf(0.,hp-amount)
	if hp>0.: return
	if phase==1:
		phase = 2
		capacity = HEALTH[1]
		hp = capacity
		title = TITLES[1]
		burn = 0.
		frost = 0.
		sequence = 0
		changing_phase = true
		_show_form(1)
		_prepare("bloom")
		effects.sound("rise",focus_point(),1.,-5.)
		return
	dead_time = .001
	collision_layer = 0
	velocity = Vector3.ZERO
	aggressive = false
	rot_left = 0.
	_clear_attack()
	_play("fall")
	battle._mark(self)
	effects.fan(focus_point(),aim,PI,true,1.58,44)
	effects.sound("fall",focus_point(),.95,-3.,true)

func _floor_point(p: Vector3) -> Vector3:
	return Vector3(p.x,court.global_position.y+.044,p.z)

func _height_at(p: Vector3,lift := 0.) -> Vector3:
	return Vector3(p.x,battle.world.altitude(p.x,p.z)+HEIGHT+lift,p.z)

func _bound(p: Vector3,range_limit: float) -> Vector3:
	var d := p-_floor_point(home)
	return _floor_point(home)+d.limit_length(range_limit)

func _mark_lane(index: int,begin: Vector3,end: Vector3,w: float,colour: Color) -> void:
	effects.mark(index,begin.lerp(end,.5),begin.direction_to(end),w,begin.distance_to(end)*.5,1,1.,colour)

func _prepare(name: String) -> void:
	_clear_attack()
	attack = name
	source = _floor_point(global_position)
	var hero := _floor_point(battle.player.global_position)
	var distance := source.distance_to(hero)
	aim = source.direction_to(hero) if distance>.01 else global_basis.z
	second = aim.cross(Vector3.UP).normalized()
	duration = WINDS[name]-(.12 if phase==2 and name!="bloom" else 0.)
	windup = duration
	strikes = 0
	tint = Effects.GOLD if phase==1 else (Effects.ECHO if attack=="echo" else Effects.SCARLET)
	rotation.y = atan2(aim.x,aim.z)
	match attack:
		"thrust":
			landing = _bound(source+aim*clampf(distance+1.18,3.8,7.65),6.8)
			if source.distance_to(landing)<.25: landing = source+aim*.41
			_mark_lane(0,source,landing,.86,tint)
		"dance":
			landing = source
			effects.mark(0,source,aim,FAN_RADIUS,FAN_RADIUS,2,FAN_ANGLE,tint)
		"bloom":
			landing = _bound(hero,7.9)
			effects.mark(0,landing,aim,BLOOM_RADIUS,BLOOM_RADIUS,0,1.,tint)
		"echo":
			landing = hero
			_mark_lane(0,hero-aim*4.4,hero+aim*4.4,.62,tint)
			_mark_lane(1,hero-second*4.4,hero+second*4.4,.65,Effects.SCARLET)
	warning.text = CUES[attack]
	warning.add_theme_color_override("font_color",tint.lightened(.5))
	warning.show()
	_play("lunge" if attack=="thrust" else attack)
	velocity = Vector3.ZERO
	if not changing_phase: effects.sound("rise",focus_point(),1.15 if phase==1 else 1.03,-12.)

func _charge(dt: float) -> void:
	var p := 1.-windup/duration
	warning.show()
	for i in effects.seals.size():
		if effects.seals[i].visible: effects.charge(i,p if i==0 else p*.71)
	for i in hand_indices.size():
		if hand_indices[i]<0 or (i==1 and attack=="thrust"): continue
		var point := rig.to_global(rig.get_bone_global_pose(hand_indices[i]).origin)
		effects.palm(i,point+global_basis.z*.072,tint,.31+.66*p)
	_animation_tick(dt,.59/duration)
	if attack=="bloom":
		var air := smoothstep(0.,.77,p)
		var drift := smoothstep(.18,.83,p)
		var dive := smoothstep(.81,1.,p)
		global_position = _height_at(source.lerp(landing,drift),2.01*air*(1.-dive))
	elif attack=="dance":
		global_position = _height_at(source,.43*sin(PI*p*.76)*smoothstep(0.,.4,p))
	if trailing<=0.:
		trailing = .079 if phase==2 else .118
		if phase==2:
			effects.fan(focus_point()-Vector3.UP*.32,aim,.68,false,.41,3 if attack=="bloom" else 1)
		else:
			var hand := effects.palms[0]
			if hand.visible: battle.fx.mote(hand.global_position,Vector3.UP*.68,tint,.11,.29)
		if attack=="bloom":
			var q := Vector3.FORWARD.rotated(Vector3.UP,p*TAU*1.93)
			effects.emit(landing+q*(2.92-2.27*p),-q*.72+Vector3.UP*2.15,.22,.59)

func _in_zone(index: int,point: Vector3) -> bool:
	var q := effects.seals[index].to_local(_floor_point(point))
	if attack=="echo" or attack=="thrust": return absf(q.x)<=1. and absf(q.z)<=1.
	if q.x*q.x+q.z*q.z>1.: return false
	return attack!="dance" or absf(atan2(q.x,q.z))<=FAN_ANGLE

func _strike(index: int,damage: float,from: Vector3) -> void:
	if connected or not _in_zone(index,battle.player.global_position): return
	if not battle.world_clear(from,battle.player.global_position): return
	connected = true
	battle._player_hit(damage)
	# Deflecting the projected edge also denies her a modest siphon.
	hp = minf(capacity,hp+(10. if phase==2 else 8.))
	if attack=="bloom": rot_left = 2.05; rot_clock = .47

func _release() -> void:
	warning.hide()
	for palm in effects.palms: palm.hide()
	active = 0.
	_motion(.0)
	effects.sound(attack,landing,1.,-4. if attack=="bloom" else -7.,true)

func _motion(dt: float) -> void:
	var percent := clampf(active/float(HOLD[attack]),0.,1.)
	match attack:
		"thrust":
			if strikes==0:
				_strike(0,DAMAGE[attack],focus_point())
				effects.blade(source+aim*.87+Vector3.UP*1.15,aim,
					Vector3(1.48,.93,source.distance_to(landing)*.98),tint,-.28)
				if phase==2: effects.fan(source+Vector3.UP,aim,.35,false,1.36,20)
				effects.surface(0,.68,.89)
				strikes += 1
			global_position = _height_at(source.lerp(landing,smoothstep(0.,1.,percent)))
		"dance":
			var stage := 1+int(active>=.185)+int(active>=.372)
			while strikes<stage:
				var yaw := [-.36,.40,0.]
				var flip := strikes%2==1
				var direction := aim.rotated(Vector3.UP,yaw[strikes])
				effects.blade(source+Vector3.UP*(.88+.20*strikes),direction,
					Vector3(4.,1.4,3.6),tint,.21 if flip else -.19,flip)
				if phase==2: effects.fan(source+Vector3.UP*.81,direction,1.30,false,1.38,20)
				effects.surface(0,1.0-.17*strikes,.91)
				_strike(0,DAMAGE[attack],focus_point())
				strikes += 1
				if strikes>1: effects.sound("dance",focus_point(),1.+.17*strikes,-9.,true)
			global_position = _height_at(source,.25*(1.-smoothstep(.0,.90,percent)))
		"bloom":
			if strikes==0:
				global_position = _height_at(landing)
				changing_phase = false
				_strike(0,DAMAGE[attack],focus_point())
				effects.surface(0,1.,1.)
				effects.bloom(landing+Vector3.UP*.06)
				effects.fan(landing+Vector3.UP*.47,aim,PI,true,1.9,82)
				effects.blade(landing+Vector3.UP*.29,aim,Vector3(3.8,1.95,3.35),Effects.SCARLET,.03)
				effects.blade(landing+Vector3.UP*.34,-aim,Vector3(3.8,2.1,3.35),Effects.GOLD,-.04)
				battle.fx.flash(landing+Vector3.UP,Effects.SCARLET,2.5)
				strikes += 1
			if trailing<=0.:
				trailing = .063
				var turned := aim.rotated(Vector3.UP,TAU*percent)
				var petal := _floor_point(landing)+turned*(BLOOM_RADIUS*percent)
				effects.fan(petal+Vector3.UP*.17,turned,PI*.71,true,.76,4)
		"echo":
			var stage := 1+int(active>=.29)
			while strikes<stage:
				var direction := aim if strikes==0 else second
				var colour := tint if strikes==0 else Effects.SCARLET
				var start := landing-direction*2.21
				effects.blade(start+Vector3.UP*.82,direction,Vector3(1.21,2.35,6.65),colour,.41 if strikes==0 else -.42)
				effects.fan(start+Vector3.UP*.63,direction,.28,false,1.42,22)
				effects.surface(strikes,.96,1.)
				_strike(strikes,DAMAGE[attack],focus_point())
				strikes += 1
				if strikes==2: effects.sound("echo",landing,1.32,-8.,true)
	if dt>0.: _animation_tick(dt,.34/float(HOLD[attack]))

func _recover(dt: float) -> void:
	recovery = maxf(0.,recovery-dt)
	var remain := recovery/float(RECOVER[attack])
	for i in effects.seals.size():
		if effects.seals[i].visible:
			effects.surface(i,maxf(0.,remain-.73)*2.1,remain*.96)
	_animation_tick(dt,.13/float(RECOVER[attack]))
	if recovery<=0.:
		_clear_attack()
		cooldown = .61 if phase==1 else .53
		_idle()

func _approach(dt: float) -> void:
	var here := _floor_point(global_position)
	var target := _floor_point(battle.player.global_position)
	var gap := here.distance_to(target)
	var d := here.direction_to(target)
	if not d.is_zero_approx(): rotation.y = rotate_toward(rotation.y,atan2(d.x,d.z),dt*6.8)
	var tangent := d.cross(Vector3.UP)*(-1. if sequence%2==0 else 1.)
	var pace := 2.56 if phase==1 else 2.84
	var next := here+(d*clampf((gap-2.88)*1.3,-1.2,pace)+tangent*.68)*dt*(.52 if frost>0. else 1.)
	global_position = _height_at(_bound(next,6.4))
	if phase==1:
		if animation.current_animation!="stalk": _play("stalk")
		animation.advance(dt*clampf(_floor_point(global_position).distance_to(here)/(dt*.73*SIZE),.18,2.52))
	else:
		animation.advance(dt)
	cooldown = maxf(0.,cooldown-dt)
	if cooldown<=0.:
		var list := FIRST if phase==1 else SECOND
		var kind: String = list[sequence%list.size()]
		sequence += 1
		if gap>FAN_RADIUS+1.42 and kind=="dance": kind = "thrust" if phase==1 else "echo"
		_prepare(kind)

func _physics_process(dt: float) -> void:
	if battle==null: return
	if battle.dead or battle.menu_open:
		warning.hide()
		return
	var here := court.to_local(battle.player.global_position)
	var distance := Vector2(here.x,here.z).length()
	if not aggressive and hp>0. and self in battle.enemies: battle.enemies.erase(self)
	if distance>29. and not aggressive: hide(); return
	show()
	effects.step(dt)
	if hp<=0.:
		if dead_time<3.51:
			dead_time += dt
			animation.advance(dt)
			if dead_time>2.42: model.position.y -= dt*1.31
			if dead_time>=3.51: model.hide()
		return
	if aggressive and (distance>LEASH or here.y>3.1 or here.y<0.):
		reset_enemy()
		if battle.last_target==self: battle.target_linger=0.
	if not aggressive:
		if self in battle.enemies: battle.enemies.erase(self)
		if distance>8.85 or here.y>3. or here.y<0. or not battle.world_clear(focus_point(),battle.player.global_position):
			animation.advance(dt)
			return
		aggressive = true
		collision_layer = 4
		if not self in battle.enemies: battle.enemies.append(self)
	battle._mark(self)
	clock += dt
	trailing -= dt
	if rot_left>0.:
		rot_left = maxf(0.,rot_left-dt)
		rot_clock -= dt
		if rot_clock<=0.:
			rot_clock = .46
			battle._player_hit(2.)
			effects.fan(battle.player.global_position,Vector3.FORWARD,PI,false,.43,4)
			if battle.dead: return
	if burn>0. and not changing_phase:
		_damage(dt*3.8)
		if hp<=0.: return
	if (burn>0. or frost>0.) and Engine.get_physics_frames()%8==0:
		battle.fx.mote(focus_point()+global_basis.z*.17,Vector3.UP*.81 if burn>0. else Vector3.DOWN*.64,
			Color(1.,.32,.045) if burn>0. else Color(.59,.87,1.),.29,.50)
	burn = maxf(0.,burn-dt)
	frost = maxf(0.,frost-dt)
	if windup>0.:
		var tick := minf(windup,dt)
		windup -= tick
		_charge(tick)
		if windup<=0.: _release()
	elif active>=0.:
		active += dt
		_motion(dt)
		if active>=HOLD[attack]:
			active = -1.
			recovery = RECOVER[attack]
	elif recovery>0.: _recover(dt)
	else: _approach(dt)
