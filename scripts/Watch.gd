extends Node3D
const Masonry = preload("res://scripts/Masonry.gd")
const Vault = preload("res://scripts/Vault.gd")
const Enemy = preload("res://scripts/PassEnemy.gd")
const SETTLEMENT := Vector3(-8,-.4,102)
const HOUSES := ["Дом ткача","Трактир","Казарма","Кузница","Тюрьма","Склад","Дом травницы","Дом лекаря","Дом возчика","Дом писца"]
@onready var land = get_parent()
@onready var hero = land.get_node("Pilgrim")
@onready var battle = land.magic
var town: Node3D
var cellar: Vault
var below := false
var people := []
var sites := []
var groups := {}
var cells := {}
var claimed := {}
var check_time := 0.
var clock := 9.
var alarm := 0.
var caption: Label
var action: Button
var current := {}
var message := 0.
var surface_env: Environment
var water_mat := ShaderMaterial.new()
var trees := []
var dwellings := []
var echo_bus := -1

func _ready() -> void:
	get_viewport().use_occlusion_culling = true
	water_mat.shader = preload("res://shaders/current.gdshader")
	water_mat.set_shader_parameter("ripples",preload("res://art/pass/snow_02_nor_gl_1k.jpg"))
	for i in 3: trees.append(land.Spruce.generate(i,true))
	surface_env = land.get_node("Sky").environment
	_ui()
	_site(Vector3(1.,.82,0),"К воротам Серого Дозора")
	_site(Vector3(-8,0,66),"Вернуться на перевал")
	notice("Серый Дозор  ·  74 м на юг, за спиной",6.)
	_stream()

func notice(text: String,duration := 4.) -> void:
	caption.text = text
	message = duration

func _ui() -> void:
	caption = battle._label("",21)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	battle._at(caption,Vector2(.5,1.),Rect2(-305,-139,610,78))
	action = battle._button("")
	battle._at(action,Vector2(.5,1.),Rect2(-172,-77,344,60))
	action.hide()

func _input(e: InputEvent) -> void:
	if not action.visible or battle.menu_open or battle.dead: return
	var click: bool = (e is InputEventScreenTouch or (e is InputEventMouseButton and e.device!=InputEvent.DEVICE_ID_EMULATION and e.button_index==MOUSE_BUTTON_LEFT))
	if (click and e.pressed and action.get_global_rect().has_point(e.position)) or (e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_E):
		get_viewport().set_input_as_handled()
		interact()

func _water(parent: Node3D,p: Vector3,w: float,d: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(w,d)
	plane.subdivide_width = ceili(w*.5)
	plane.subdivide_depth = ceili(d*.5)
	var surface := MeshInstance3D.new()
	surface.mesh = plane
	surface.material_override = water_mat
	surface.position = p
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(surface)

func _cell(key: Vector2i) -> void:
	var patch: MeshInstance3D = land.tiles[key]
	patch.create_trimesh_collision()
	var root := Node3D.new()
	patch.add_child(root)
	cells[key] = root
	var rng := RandomNumberGenerator.new()
	rng.seed = 420+key.x+8*key.y
	var initial := Vector2(key.x*64,key.y*48)
	for j in 3:
		var batch: Array[Transform3D] = []
		for i in 25:
			var x := initial.x+rng.randf()*64
			var z := initial.y+rng.randf()*48
			if land.road(x,z)<3.6 or absf(x+8)<34 and absf(z-102)<34: continue
			if absf(x-34)<6 and absf(z-110)<7: continue
			var y: float = land.altitude(x,z)
			if y< -3.4: continue
			var s := rng.randf_range(.58,1.42)
			var p := Vector3(x,y-.22,z)
			batch.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*s),p))
			var trunk := StaticBody3D.new()
			root.add_child(trunk)
			trunk.position = p+Vector3.UP*2.
			var shape := CollisionShape3D.new()
			shape.shape = CylinderShape3D.new()
			shape.shape.radius = .17*s
			shape.shape.height = 5.
			trunk.add_child(shape)
		if batch.is_empty(): continue
		land._batch(trees[j],batch,118,false)
		land.get_child(-1).reparent(root)
	if key.y>=1:
		_water(root,Vector3(initial.x+32,-4.04,initial.y+24),64,48)

func _stream() -> void:
	var pos: Vector3 = hero.position
	var here := Vector2(pos.x,pos.z)
	for key in land.tiles:
		var rect := Rect2(key.x*64,key.y*48,64,48)
		var d := here.distance_to(here.clamp(rect.position,rect.end))
		if d<79 and not cells.has(key): _cell(key)
		if d>105 and cells.has(key):
			for child in land.tiles[key].get_children(): child.queue_free()
			cells.erase(key)
	if here.distance_to(land.TOWN)<96 and not town: _settle()
	if town:
		town.visible = not below and here.distance_to(land.TOWN)<132
	if pos.z>17 and not groups.has("surface"): _wild()

func _spawn(key: String,kind: int,p: Vector3) -> void:
	var mob := Enemy.new()
	battle.add_child(mob)
	mob.setup(kind,p+Vector3.UP*(.35 if kind in [0,3] else .87),battle)
	battle.enemies.append(mob)
	if not groups.has(key): groups[key] = []
	groups[key].append(mob)

func ground(x: float,z: float) -> Vector3:
	return Vector3(x,land.altitude(x,z),z)

func _wild() -> void:
	for z in [52.,130.]:
		var crossing := Masonry.new()
		add_child(crossing)
		crossing.position = Vector3(land.river(z),-2.8+clampf((z-48.)*.068,0.,5.8),z)
		crossing.piece(Vector3(0,-.17,0),Vector3(23.,.4,4.2),crossing.WOOD,true)
		for side in [-1,1]:
			crossing.piece(Vector3(0,.83,side*2),Vector3(23.,.17,.17),crossing.BEAM,true)
			for i in 8: crossing.piece(Vector3(-10.5+3*i,-1.62,side*2),Vector3(.24,5.17,.24),crossing.BEAM)
		crossing.bake()
	for point in [Vector2(-39,52),Vector2(86,52),Vector2(-74,130),Vector2(88,130),Vector2(-8,158)]:
		var camp := Masonry.new()
		add_child(camp)
		camp.position = ground(point.x,point.y)
		camp.position.y -= .06
		if point.x<0:
			camp.house("Развалины")
		else:
			for side in [-1,1]: camp.piece(Vector3(side*1.4,1.26,0),Vector3(3.96,.14,5.),camp.LINEN,true,Vector3(0,0,-side*.8))
		camp.barrel(Vector3(-3.2,0,3.))
		camp.torch(Vector3(3.8,1.8,3.))
		camp.bake()
		_spawn("surface",1,camp.position+Vector3(0,.2,5.))
		_spawn("surface",2 if point.x>0 else 0,ground(point.x+6,point.y))
	var mouth := Masonry.new()
	add_child(mouth)
	mouth.position = ground(34,110)
	for side in [-1,1]:
		mouth.piece(Vector3(side*2.7,.76,0),Vector3(3.,5.,4.),mouth.ROCK,true,Vector3(.2,.1,.3*side),3)
	mouth.piece(Vector3(0,3.14,0),Vector3(5.42,2.,4.6),mouth.ROCK,true,Vector3.ZERO,3)
	mouth.torch(Vector3(1.,1.62,-2.36))
	mouth.bake()
	_site(mouth.position+Vector3(0,0,-1.),"Лаз в пещеры")

func _site(p: Vector3,title: String,inside := false) -> void:
	sites.append({pos=p,title=title,inside=inside})

func _settle() -> void:
	town = Node3D.new()
	add_child(town)
	town.position = SETTLEMENT
	var walls := Masonry.new()
	town.add_child(walls)
	walls.fort()
	for i in HOUSES.size():
		var hall := Masonry.new()
		town.add_child(hall)
		var side := -1 if i in [0,1,2,6,8] else 1
		var z := (i%3-1)*15 if i<6 else (-18 if i<8 else 18)
		hall.position = Vector3(side*(17 if i<6 else 6),0,z)
		hall.rotation.y = -side*PI/2 if i<6 else (0. if i<8 else PI)
		hall.house(HOUSES[i])
		hall.bake()
		dwellings.append(hall)
		_site(hall.to_global(Vector3(0,0,5.4)),HOUSES[i])
		if i==4: _site(hall.to_global(Vector3(1.4,0,-2.6)),"Спуск в темницу")
	_populate()

func _depths(enter: bool,destination: Vector3) -> void:
	if enter and not cellar:
		cellar = Vault.new()
		add_child(cellar)
		cellar.build()
		_water(cellar,Vector3(35,-4.29,60),66,4.85)
		for mark in cellar.markers: _site(cellar.position+mark[0],mark[1],true)
		for spec in cellar.monsters: _spawn("lower",spec[1],cellar.position+spec[0])
		if DisplayServer.get_name()!="headless": _ambience()
	below = enter
	for sound in cellar.find_children("*","AudioStreamPlayer3D",false,false):
		sound.stream_paused = not enter
	cellar.visible = enter
	cellar.process_mode = PROCESS_MODE_INHERIT if enter else PROCESS_MODE_DISABLED
	if town: town.visible = not below
	var sky: WorldEnvironment = land.get_node("Sky")
	land.get_node("Sun").visible = not below
	sky.environment = surface_env
	if enter:
		var dark := surface_env.duplicate() as Environment
		dark.background_mode = Environment.BG_COLOR
		dark.background_color = Color("10171e")
		dark.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		dark.ambient_light_color = Color("a6bbd1")
		dark.ambient_light_energy = .41
		dark.fog_density = .025
		dark.fog_light_color = Color("18232c")
		sky.environment = dark
	for mob in groups.lower:
		mob.process_mode = PROCESS_MODE_INHERIT if enter else PROCESS_MODE_DISABLED
		mob.visible = enter and mob.dead_time<9.
	hero.position = destination+Vector3.UP*1.02
	hero.camera_height = hero.position.y
	hero.velocity = Vector3.ZERO
	hero.travel = Vector3.ZERO
	hero.head.rotation.y = PI if enter else 0.
	battle._cancel_cast()
	battle.last_target = null
	battle.target_linger = 0.
	action.hide()
	notice("Подземная река  ·  Серый Дозор" if enter else "Серый Дозор")

func interact() -> void:
	if current.is_empty(): return
	action.hide()
	var text: String = current.title
	match text:
		"К воротам Серого Дозора","Вернуться на перевал":
			var south := text.begins_with("К ")
			var point: Vector3 = ground(-8,62)+Vector3.UP*1.1 if south else battle.spawn
			hero.position = point
			hero.camera_height = point.y
			hero.velocity = Vector3.ZERO
			hero.travel = Vector3.ZERO
			hero.head.rotation = Vector3(-.06,PI if south else 0.,0.)
			battle._cancel_cast()
			_stream()
			action.hide()
			notice("Серый Дозор  ·  Тюрьма на восточной стороне площади" if south else "Перевал Седых Скал")
		"Спуск в темницу": _depths(true,Vault.START+Vector3(35,0,18.6))
		"Лаз в пещеры":
			_depths(true,Vault.START+Vector3(64,-4.2,80))
			hero.head.rotation.y = PI*.5
		"На поверхность": _depths(false,dwellings[4].to_global(Vector3(1.4,0,-1.)))
		"Выход к реке": _depths(false,ground(34,106))
		"Сокровище":
			claimed[current.pos] = true
			battle.hp = battle.MAX_HP
			battle.mana = battle.MAX_MP
			notice("Найден янтарный оберег  ·  %d / 3\nЗдоровье и мана восстановлены" % claimed.size())
		"Трактир":
			clock = 8.
			battle.hp = battle.MAX_HP
			notice("Утро в трактире  ·  Здоровье восстановлено")
		_:
			if current.has("npc"): notice(current.npc.reply(alarm>0),5.)
			else: notice(text+"  ·  "+("Лестница в глубине здания" if text=="Тюрьма" else "Серый Дозор"))

func _populate() -> void:
	var names := ["Аск","Торв","Хальд","Рун","Келль","Эйвар","Бран","Гейр","Ульв","Ивар","Рагн","Эйрик","Стур","Коль","Финн","Орм","Торен","Вальд"]
	var jobs := [2,2,3,4,1,1,5,6,6,7,0,0,0,2,2,5,0,1]
	var stations := [Vector2(-2,-25),Vector2(2,-25),Vector2(11.4,-15),Vector2(-11.55,0),Vector2(-8,-3.8),Vector2(8,-3.8),Vector2(6,-11.8),Vector2(-4,9),Vector2(5,-9),Vector2(-6,11.8),Vector2(-11.4,-16),Vector2(11.4,14),Vector2(-11.5,15),Vector2(2,25),Vector2(-2,25),Vector2(-6,-11.8),Vector2(11.4,0),Vector2(-8,3.8)]
	for i in names.size():
		var person := preload("res://scripts/Burgher.gd").new()
		var hall: Node3D = dwellings[[0,2,6,7,8,9][i%6]]
		var entry := hall.transform*Vector3(0,.05,5.55)
		var room := hall.transform*Vector3(1.+i/6*.86,.11,1.14)
		town.add_child(person)
		person.setup(self,i,names[i],jobs[i],[entry,room],Vector3(stations[i].x,.06,stations[i].y))
		people.append(person)

# Covered doorways open onto two side streets with cross lanes at the plaza.
func route(start: Vector3,end: Vector3) -> Array:
	var path := []
	for hall in dwellings:
		var local: Vector3 = hall.transform.affine_inverse()*start
		if absf(local.x)<4.35 and absf(local.z)<4.75:
			path.append(hall.transform*Vector3(0,.1,2.5))
			path.append(hall.transform*Vector3(0,.08,5.55))
			start = path.back()
			break
	var a := 11.46*signf(start.x)
	var b := 11.46*signf(end.x)
	var side := 9.65 if start.z>0 else -9.65
	if absf(start.z)>20:
		path.append(Vector3(0,.04,start.z))
		path.append(Vector3(0,.04,side))
	elif absf(start.x)<10.7: path.append(Vector3(start.x,.04,side))
	path.append(Vector3(a,.04,side))
	if a!=b: path.append(Vector3(b,.04,side))
	if absf(end.x)>10.7: path.append(Vector3(b,.04,end.z))
	elif absf(end.z)>20:
		path.append(Vector3(0,.04,side))
		path.append(Vector3(0,.04,end.z))
	else:
		var lane := 9.65 if end.z>0 else -9.65
		path.append(Vector3(b,.04,lane))
		path.append(Vector3(end.x,.04,lane))
	path.append(end)
	return path

func _ambience() -> void:
	echo_bus = AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(echo_bus,"StoneHall")
	var echo := AudioEffectReverb.new()
	echo.room_size = .85
	echo.wet = .63
	AudioServer.add_bus_effect(echo_bus,echo)
	for clip in ["river","drops"]:
		var sound := AudioStreamPlayer3D.new()
		sound.bus = "StoneHall"
		sound.stream = load("res://art/watch/"+clip+".ogg")
		sound.stream.loop = true
		sound.position = Vector3(35,-3,60 if clip=="river" else 26)
		sound.unit_size = 8.
		sound.volume_db = -10
		cellar.add_child(sound)
		sound.play()

func _exit_tree() -> void:
	Masonry.library.clear()
	Masonry.materials.clear()
	if echo_bus>0 and echo_bus<AudioServer.bus_count: AudioServer.remove_bus(echo_bus)

func _process(dt: float) -> void:
	if battle.dead or battle.menu_open:
		action.hide()
		caption.hide()
		return
	if below and hero.position.y> -12:
		_depths(false,hero.position-Vector3.UP*1.02)
	clock = fmod(clock+dt/18.,24.)
	message -= dt
	alarm = maxf(0,alarm-dt)
	var p: Vector3 = hero.position
	var in_town := p.distance_to(SETTLEMENT)<54 and not below
	if in_town and battle.casting: alarm = 6.
	if in_town:
		for person in people: person.step(dt,clock,alarm>0,p)
	check_time -= dt
	if check_time>0: return
	check_time = .18
	if not below:
		_stream()
		var daylight := smoothstep(5.,8.,clock)*(1.-smoothstep(17.,21.,clock))
		land.get_node("Sun").light_energy = lerpf(.08,.96,daylight)
		surface_env.ambient_light_energy = lerpf(.15,.45,daylight)
		surface_env.fog_light_energy = lerpf(.21,.92,daylight)
		surface_env.sky.sky_material.energy_multiplier = lerpf(.09,.57,daylight)

	for mob in groups.get("surface",[]):
		var near: bool = not below and mob.position.distance_to(p)<44.
		mob.process_mode = PROCESS_MODE_INHERIT if near else PROCESS_MODE_DISABLED
		if near and mob.hp>0 and mob.position.distance_to(SETTLEMENT)<35.: alarm = 6.
	if town:
		for person in people:
			if not in_town: person.motion.active = false
	var nearest := 2.85
	current = {}
	for site in sites:
		if below!=site.inside or claimed.has(site.pos): continue
		var distance := p.distance_to(site.pos)
		if distance<nearest:
			nearest = distance
			current = site
	if in_town:
		for person in people:
			var distance := p.distance_to(person.global_position)
			if distance<nearest:
				nearest = distance
				current = {title=person.who,npc=person}
	if message<=0:
		caption.text = ""
		if in_town:
			caption.text = "Серый Дозор  ·  %02d:%02d" % [int(clock),int(fmod(clock,1.)*60)]
			if alarm>0: caption.text += "  ·  Тревога"
		elif below: caption.text = "Подземная река   ◆   %d / 3" % claimed.size()
		elif p.z>16: caption.text = "Серый Дозор  ·  %d м" % int(p.distance_to(SETTLEMENT))
	caption.visible = not caption.text.is_empty()
	action.visible = not current.is_empty()
	if action.visible: action.text = "Отдохнуть в трактире" if current.title=="Трактир" else current.title
