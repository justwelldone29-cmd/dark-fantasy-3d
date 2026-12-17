extends Node3D
## Isolated, host-driven Stone Crown encounter, reusing the .47 world art and actors.
const Hero = preload("res://scripts/Pilgrim.gd")
const Ruin = preload("res://scripts/HighlandRuin.gd")
const Enemy = preload("res://scripts/PassEnemy.gd")
const Fx = preload("res://scripts/SpellFx.gd")
const Hands = preload("res://scripts/MagicViewHands.gd")
const Skins := {"miku":"Мику","agnes":"Агнес","blondie":"Блонди"}
const Clips := ["idle","walk","run","sprint"]
const Colors := [Color("#ffa65a"), Color("#a5e7ff")]
const Elements := ["fire","frost"]
const Waves := [[0,1],[1,0,2],[2,1,0,1]]
const Spawns := [Vector3(-2.8,1,-2.3),Vector3(2.6,1,-3),Vector3(.1,1,-5.7),Vector3(7.5,1,.1)]
const PlayerSpawns := [Vector3(-1.6,.94,5),Vector3(1.6,.94,5)]
signal local_cast(spell: int,direction: Vector3)
signal cast_fx(slot: int,spell: int,start: Vector3,end: Vector3)
signal round_ended(won: bool)

var host := false
var local_slot := 0
var hero: CharacterBody3D
var remote: CharacterBody3D
var remote_model: Node3D
var remote_animation: AnimationPlayer
var local_magic: MagicShim
var hands: Node3D
var actors: Array[CharacterBody3D] = []
var enemies: Array[CharacterBody3D] = []
var effects: Array[Node3D] = []
var snapshots: Array[Vector4] = []
var peer_pose := Vector4.ZERO
var peer_clip := 0
var health: Array[float] = [100.,100.]
var readiness: Array[float] = [0.,0.]
var ttl: Array[float] = [0.,0.]
var wave := 1
var result := 0
var elapsed := 0.
var next_wave := -1.
var last_local := -1.
var tags: Array[Label3D] = []
var names: Array[String] = ["",""]

class MagicShim extends Node3D:
	var arena: Node3D
	var player: CharacterBody3D
	var fx: Node3D
	var dead := false
	var menu_open := false
	var pose := 0.
	func handle_input(_e: InputEvent) -> bool: return false
	func is_casting_pose() -> bool: return pose > 0.
	func movement_magic_multiplier() -> float: return .82 if pose > 0. else 1.
	func world_clear(a: Vector3,b: Vector3) -> bool: return arena.world_clear(a,b)
	func enemy_attack(e: CharacterBody3D) -> void: arena.take_damage(player,10. if e.kind==0 else 13.)
	func mage_shot(e: CharacterBody3D,aim: Vector3) -> void: arena.mage_hit(e,aim)

func altitude(_x:float,_z:float)->float: return -.2
func surface_height(_x:float,_z:float)->float: return -.2

func setup(is_host:bool,local_skin:String,remote_skin:String)->void:
	host=is_host
	local_slot=0 if host else 1
	process_physics_priority=-20
	_scenery()
	for i in 2:
		var fx:=Fx.new()
		add_child(fx)
		effects.append(fx)
	local_magic=MagicShim.new()
	local_magic.arena=self
	local_magic.fx=effects[local_slot]
	local_magic.name="Magic"
	add_child(local_magic)
	hero=_make_hero(local_skin)
	local_magic.player=hero
	hands=Hands.new()
	hero.view.add_child(hands)
	hands.setup(hero,local_magic)
	remote=CharacterBody3D.new()
	remote.name="Partner"
	remote.collision_layer=0
	remote.collision_mask=0
	add_child(remote)
	remote.position=PlayerSpawns[1-local_slot]
	peer_pose=Vector4(remote.position.x,remote.position.y,remote.position.z,PI)
	remote_model=Hero.avatar_scene(remote_skin if Skins.has(remote_skin) else "agnes").instantiate()
	remote.add_child(remote_model)
	remote_model.position.y=-.9
	remote_model.rotation.y=PI
	remote_animation=remote_model.get_node("AnimationPlayer")
	for clip:String in Clips:
		if remote_animation.has_animation(clip): remote_animation.get_animation(clip).loop_mode=Animation.LOOP_LINEAR
	remote_animation.play("idle")
	actors.append(hero if host else remote)
	actors.append(remote if host else hero)
	names[local_slot]=Skins.get(local_skin,"Агнес")
	names[1-local_slot]=Skins.get(remote_skin,"Агнес")
	for i in 2:
		var tag:=Label3D.new()
		tag.billboard=BaseMaterial3D.BILLBOARD_ENABLED
		tag.font_size=48
		tag.pixel_size=.003
		tag.outline_size=9
		tag.modulate=Color("#a9ecd1")
		actors[i].add_child(tag)
		tag.position=Vector3(0,1.18,0)
		tag.visible=i!=local_slot
		tags.append(tag)
	_make_wave(1)

func _scenery()->void:
	var sun:=DirectionalLight3D.new()
	sun.name="Sun"
	add_child(sun)
	sun.rotation_degrees=Vector3(-32,-38,0)
	sun.light_color=Color("#ffd190")
	sun.light_energy=.9
	sun.shadow_enabled=true
	sun.directional_shadow_max_distance=32.
	var day:=WorldEnvironment.new()
	var env:=Environment.new()
	env.background_mode=Environment.BG_SKY
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color("#aab8d0")
	env.ambient_light_energy=.67
	env.fog_enabled=true
	env.fog_density=.022
	env.fog_light_color=Color("#77758c")
	var air:=ProceduralSkyMaterial.new()
	air.sky_top_color=Color("#2a436b")
	air.sky_horizon_color=Color("#e2956c")
	air.ground_horizon_color=Color("#9f8083")
	air.ground_bottom_color=Color("#363346")
	var sky:=Sky.new()
	sky.sky_material=air
	env.sky=sky
	day.environment=env
	add_child(day)
	var ruins:=Ruin.new()
	add_child(ruins)
	ruins.build(self)
	ruins.position-=Vector3(Ruin.CENTER.x,0,Ruin.CENTER.y)
	ruins.claim_reward() # The expedition does not grant the solo relic.
	var mat:=StandardMaterial3D.new()
	mat.albedo_texture=preload("res://art/environment/ground/loam.jpg")
	mat.normal_enabled=true
	mat.normal_texture=preload("res://art/Rock058_1K-JPG_NormalGL.jpg")
	mat.uv1_triplanar=true
	mat.uv1_scale=Vector3.ONE*.29
	mat.albedo_color=Color("#a4a098")
	_box(Vector3(0,-.57,0),Vector3(31.4,.7,31.4),mat)
	for sign in [-1,1]:
		_box(Vector3(15.85*sign,1.6,0),Vector3(.5,4.,32.))
		_box(Vector3(0,1.6,15.85*sign),Vector3(32.,4.,.5))
	var src:Node3D=preload("res://art/pass/crag.glb").instantiate()
	var crag:Mesh=(src.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D).mesh
	src.free()
	var bounds:=crag.get_aabb()
	var field:=MultiMesh.new()
	field.transform_format=MultiMesh.TRANSFORM_3D
	field.mesh=crag
	field.instance_count=29
	var rng:=RandomNumberGenerator.new()
	rng.seed=14037
	for i in field.instance_count:
		var angle:float=i*TAU/field.instance_count
		var d:=rng.randf_range(17.5,25.)
		var s:=Vector3(rng.randf_range(2.4,8.1),rng.randf_range(2.,8.1),rng.randf_range(3.2,7.2))
		var p:=Vector3(cos(angle)*d,s.y*.28-.72,sin(angle)*d)
		var b:=Basis(Vector3.UP,angle+rng.randf()).scaled_local(s/bounds.size.max(Vector3.ONE*.05))
		field.set_instance_transform(i,Transform3D(b,p-b*bounds.get_center()))
	var decor:=MultiMeshInstance3D.new()
	decor.multimesh=field
	decor.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(decor)

func _box(p:Vector3,s:Vector3,mat:Material=null)->void:
	var body:=StaticBody3D.new()
	var col:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=s
	col.shape=shape
	body.add_child(col)
	add_child(body)
	body.position=p
	if mat:
		var mesh:=MeshInstance3D.new()
		mesh.mesh=BoxMesh.new()
		mesh.mesh.size=s
		mesh.material_override=mat
		body.add_child(mesh)

func _make_hero(skin:String)->CharacterBody3D:
	var body:=Hero.new()
	body.name="Pilgrim"
	body.position=PlayerSpawns[local_slot]
	body.collision_layer=2
	body.collision_mask=1
	body.floor_snap_length=.5
	var col:=CollisionShape3D.new()
	var cap:=CapsuleShape3D.new()
	cap.height=1.8
	cap.radius=.31
	col.shape=cap
	body.add_child(col)
	var orbit:=Node3D.new()
	orbit.name="Orbit"
	orbit.position.y=.62
	orbit.rotation.x=-.07
	body.add_child(orbit)
	var arm:=SpringArm3D.new()
	arm.name="Arm"
	arm.position.x=.78
	arm.collision_mask=1
	arm.spring_length=3.8
	arm.margin=.15
	orbit.add_child(arm)
	var camera:=Camera3D.new()
	camera.name="View"
	camera.near=.09
	camera.far=100.
	camera.fov=58.
	arm.add_child(camera)
	add_child(body)
	if Skins.has(skin): body.select_avatar(skin)
	camera.make_current()
	return body

func _make_wave(value:int)->void:
	wave=value
	for old in enemies:
		old.set_physics_process(false)
		old.hide()
		old.queue_free()
	enemies.clear()
	snapshots.clear()
	for i in Waves[value-1].size():
		var body:=Enemy.new()
		add_child(body)
		var ai:=MagicShim.new()
		ai.arena=self
		ai.player=hero
		ai.fx=effects[local_slot]
		body.add_child(ai)
		body.setup(Waves[value-1][i],Spawns[i],ai)
		body.set_physics_process(host)
		if not host:
			body.collision_layer=0
			body.collision_mask=0
		enemies.append(body)
		snapshots.append(Vector4(body.position.x,body.position.y,body.position.z,0))

func world_clear(a:Vector3,b:Vector3)->bool:
	if a.distance_squared_to(b)<.0025: return true
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,1)).is_empty()

func get_pose()->Array:
	var anim:String=hero.animation.current_animation
	return [hero.position,wrapf(hero.actor.rotation.y,-PI,PI),3 if anim=="launch" else maxi(0,Clips.find(anim))]

func set_remote_pose(pos:Vector3,yaw:float,clip:int)->void:
	if not pos.is_finite() or not is_finite(yaw) or clip<0 or clip>=Clips.size(): return
	if absf(pos.x)>16.5 or absf(pos.z)>16.5 or pos.y< -1.5 or pos.y>6.: return
	peer_pose=Vector4(pos.x,pos.y,pos.z,yaw)
	peer_clip=clip

func correct_local(pos:Vector3)->void:
	var safe:Vector3=pos if pos.is_finite() and absf(pos.x)<=15.5 and absf(pos.z)<=15.5 and pos.y> -1. and pos.y<6. else PlayerSpawns[local_slot]
	hero.position=safe
	hero.velocity=Vector3.ZERO
	hero.camera_height=safe.y

func toggle_view()->void:
	if is_instance_valid(hero) and not local_magic.dead: hero.toggle_first_person()

func cast_local(spell:int)->void:
	if not is_instance_valid(hero) or spell<0 or spell>1 or result!=0 or health[local_slot]<=0.: return
	if elapsed-last_local<.32: return
	last_local=elapsed
	local_cast.emit(spell,-hero.view.global_basis.z)

func _unhandled_key_input(e:InputEvent)->void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_1,KEY_2]:
		cast_local(0 if e.keycode==KEY_1 else 1)
		get_viewport().set_input_as_handled()

func host_cast(slot:int,spell:int,dir:Vector3)->void:
	if not host or result!=0 or slot<0 or slot>1 or spell<0 or spell>1: return
	if health[slot]<=0. or elapsed<readiness[slot]: return
	if not dir.is_finite() or dir.length_squared()<.81 or dir.length_squared()>1.21: return
	dir=dir.normalized()
	readiness[slot]=elapsed+(.54 if spell==0 else .74)
	var a:=actors[slot].global_position+Vector3.UP*.43+dir.cross(Vector3.UP).normalized()*.31+dir*.36
	var reach:=13. if spell==0 else 10.
	var stop:=a+dir*reach
	var block:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,stop,1))
	if not block.is_empty(): stop=block.position
	var chosen:CharacterBody3D=null
	var best:=99.
	for e in enemies:
		if e.hp<=0.: continue
		var focus:Vector3=e.focus_point()
		var delta:=focus-a
		var distance:=delta.length()
		if distance>reach+.1 or distance<.06: continue
		var dot:=delta.dot(dir)/distance
		if dot<(.935 if distance>4. else .81) or not world_clear(a,focus): continue
		var rank:=distance*.28+(1.-dot)*23.
		if rank<best:
			chosen=e
			best=rank
	if is_instance_valid(chosen):
		stop=chosen.focus_point()
		chosen.take_hit(25. if spell==0 else 22.,Elements[spell])
	draw_cast(slot,spell,a,stop)
	cast_fx.emit(slot,spell,a,stop)

func draw_cast(slot:int,spell:int,start:Vector3,end:Vector3)->void:
	if slot<0 or slot>1 or spell<0 or spell>1 or not start.is_finite() or not end.is_finite(): return
	if start.distance_squared_to(end)>256.: return
	var v:=effects[slot]
	ttl[slot]=.29 if spell==0 else .38
	var col:Color=Colors[spell]
	var kind:String=Elements[spell]
	if slot==local_slot:
		local_magic.pose=.43
		if hero.first:
			hands.pulse(1)
			hands.sync(1,col,.94,true,true,{"element":kind})
			start=hands.palm_world(1)
	v.stream(start,end,col,kind,1.)
	v.sound(kind,start,1.06 if spell==0 else .95)
	v.prime(end,col,kind,.72)
	v.impact(end,col,kind,.78,(end-start).normalized())

func mage_hit(e:CharacterBody3D,aim:Vector3)->void:
	if not host: return
	var a:Vector3=e.focus_point()
	if not world_clear(a,aim): return
	effects[local_slot].lightning(a,aim,Color("#769fea"),.65)
	for actor in actors:
		if actor.global_position.distance_to(aim)<1.05: take_damage(actor,12.)

func take_damage(player:CharacterBody3D,damage:float)->void:
	if not host or result!=0: return
	var slot:=actors.find(player)
	if slot<0 or health[slot]<=0.: return
	health[slot]=maxf(0.,health[slot]-damage)
	if health[0]<=0. and health[1]<=0.: _outcome(2)

func _outcome(code:int)->void:
	if result!=0: return
	result=code
	round_ended.emit(code==1)

func _physics_process(dt:float)->void:
	if not is_instance_valid(hero) or tags.size()!=2: return
	elapsed+=dt
	local_magic.pose=maxf(0.,local_magic.pose-dt)
	remote.position=remote.position.lerp(Vector3(peer_pose.x,peer_pose.y,peer_pose.z),1.-exp(-dt*18.))
	remote_model.rotation.y=lerp_angle(remote_model.rotation.y,peer_pose.w,1.-exp(-dt*20.))
	if health[1-local_slot]>0.:
		var clip:String=Clips[peer_clip]
		if remote_animation.current_animation!=clip or not remote_animation.is_playing(): remote_animation.play(clip,.16)
		remote_model.rotation.z=move_toward(remote_model.rotation.z,0.,dt*4.5)
	else:
		remote_animation.pause()
		remote_model.rotation.z=move_toward(remote_model.rotation.z,1.56,dt*4.5)
	if health[local_slot]<=0. and not local_magic.dead:
		local_magic.dead=true
		hero.release_controls()
		if hero.first: hero.toggle_first_person()
		hero.fall()
	for i in 2:
		tags[i].text=names[i]+"    "+(str(ceili(health[i])) if health[i]>0. else "Пал")
		if ttl[i]>0.:
			ttl[i]-=dt
			if ttl[i]<=0.:
				effects[i].stop()
				if i==local_slot: hands.sync(1,Color.WHITE,0.,false,false)
		effects[i].update_battle_visuals(dt)
	if absf(hero.position.x)>15.8 or absf(hero.position.z)>15.8 or hero.position.y< -.9: correct_local(PlayerSpawns[local_slot])
	if not host:
		for i in enemies.size():
			var e:=enemies[i]
			var snap:=snapshots[i]
			e.position=e.position.lerp(Vector3(snap.x,snap.y,snap.z),1.-exp(-dt*19.))
			e.rotation.y=lerp_angle(e.rotation.y,snap.w,1.-exp(-dt*20.))
			if e.hp<=0. and not e.has_death_clip: e.model.rotation.z=move_toward(e.model.rotation.z,1.3,dt*4.)
		return
	if result!=0:
		for e in enemies: e.battle.dead=true
		return
	var living:=0
	for e in enemies:
		if e.hp<=0.: continue
		living+=1
		if e.windup>0. and e.battle.player in actors and health[actors.find(e.battle.player)]>0.: continue
		var selected:=0 if health[0]>0. else 1
		if health[1]>0. and e.global_position.distance_squared_to(actors[1].global_position)<e.global_position.distance_squared_to(actors[selected].global_position): selected=1
		e.battle.player=actors[selected]
	if living==0:
		if wave==Waves.size(): _outcome(1)
		elif next_wave<0.: next_wave=elapsed+2.9
		elif elapsed>=next_wave:
			next_wave=-1.
			for i in 2: health[i]=minf(100.,maxf(health[i]+25.,45.))
			_make_wave(wave+1)
	_reset_revived()

func _reset_revived()->void:
	if local_magic.dead and health[local_slot]>0.:
		local_magic.dead=false
		hero.stand_up()
		correct_local(PlayerSpawns[local_slot])

func state_snapshot()->PackedFloat32Array:
	var data:=PackedFloat32Array([float(wave),float(result),health[0],health[1]])
	for i in 4:
		if i>=enemies.size(): data.append_array(PackedFloat32Array([0.,0.,0.,0.,0.,0.]))
		else:
			var e:=enemies[i]
			var p:Vector3=e.position
			var motion:=3. if e.hp<=0. else (2. if e.attack_hold>0. else (4. if e.windup>0. else (1. if e.velocity.length_squared()>.55 else 0.)))
			data.append_array(PackedFloat32Array([p.x,p.y,p.z,wrapf(e.rotation.y,-PI,PI),e.hp,motion]))
	data.append_array(PackedFloat32Array([0.,0.]))
	return data

func apply_snapshot(data:PackedFloat32Array)->void:
	if host or data.size()!=30: return
	for f in data:
		if not is_finite(f): return
	var w:=int(data[0])
	var code:=int(data[1])
	if float(w)!=data[0] or float(code)!=data[1] or w<wave or w>Waves.size() or code<0 or code>2: return
	for i in Waves[w-1].size():
		var j:int=4+i*6
		if absf(data[j])>17. or absf(data[j+2])>17. or absf(data[j+1])>6. or absf(data[j+3])>3.2: return
	if w!=wave: _make_wave(w)
	health=[clampf(data[2],0.,100.),clampf(data[3],0.,100.)]
	_reset_revived()
	for i in enemies.size():
		var j:int=4+i*6
		var e:=enemies[i]
		snapshots[i]=Vector4(data[j],data[j+1],data[j+2],data[j+3])
		e.hp=clampf(data[j+4],0.,e.capacity)
		if e.hp<=0.: e.die()
		elif data[j+5]==2.: e._play(["attack_melee","attack","punch"],false)
		elif data[j+5]==1.: e._play(["run","walk","jog"] if e.kind==0 else ["walk","run","jog"],true)
		elif data[j+5]==4. and e.kind==2: e._play(["heal","attack"],false)
		else: e._play(["idle"],true)
	if code>0: _outcome(code)

func hud_text()->String:
	if result==1: return "Победа! Каменный Венец очищен"
	if result==2: return "Вы оба пали"
	var living:=0
	for e in enemies:
		if e.hp>0.: living+=1
	return "Волна %d / %d   ·   %s   ·   Вы: %d    Союзник: %d"%[wave,Waves.size(),"врагов: "+str(living) if living else "передышка",ceili(health[local_slot]),ceili(health[1-local_slot])]
