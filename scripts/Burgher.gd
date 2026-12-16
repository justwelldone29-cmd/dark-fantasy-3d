extends Node3D
const CLOTHES := ["tunic_01_03","tunic_01_05","chainmail_04_01","leather_02","tunic_noble_01_02","druid_03","tunic_02_01","druid_04"]
const JOBS := ["Горожанин","Купец","Дозорный","Кузнец","Трактирщик","Чародей","Странник","Летописец"]
const LINES := [
	"Ночью слышно, как под колодцем шумит река.",
	"За западным озером остались дома. Там теперь волки.",
	"К башням ведут лестницы вдоль внутренних стен.",
	"Уголь кончился. С тех пор как внизу завелись ткачи, в шахту никто не ходит.",
	"У входа можно отдохнуть до утра. Восстановишь силы.",
	"В нижних залах спрятаны три оберега. Найдёшь один — вернёшь силы.",
	"У реки за восточной стеной я видел лаз. Оттуда тянет дымом.",
	"Писарь исчез в темнице. Ищи проход за восточной площадью."
]
var actor: Node3D
var motion: AnimationPlayer
var who: String
var role: int
var index: int
var home: Array
var work: Vector3
var stage := -1
var path: Array = []
var road
var linger := 0.
var anim := ""

func setup(manager,i: int,person: String,job: int,place: Array,station: Vector3) -> void:
	road = manager
	index = i
	role = job
	home = place
	work = station
	who = person+" · "+JOBS[job]
	actor = preload("res://art/combat/mage.glb").instantiate()
	add_child(actor)
	for mesh in actor.find_children("*","MeshInstance3D",true,false):
		var material: StandardMaterial3D = mesh.mesh.surface_get_material(0).duplicate()
		if material.resource_name=="celt_a" and i%7!=0:
			material.albedo_texture = load("res://art/watch/celt_"+char(97+i%7)+".png")
		if material.resource_name=="celt_mistletoe": mesh.visible = role==5
		if material.resource_name=="druid_01":
			material.albedo_texture = load("res://art/watch/"+CLOTHES[job]+".png")
			material.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
			material.albedo_color = [Color("bb9486"),Color("89998d"),Color("adacae"),Color("9b876c")][i%4]
		mesh.material_override = material
		mesh.visibility_range_end = 48.
	actor.scale *= .94+.025*(i%6)
	motion = actor.get_node("AnimationPlayer")
	position = work
	play("idle")
	motion.seek(fmod(i*.32,motion.current_animation_length))
	linger = 1.+i*.95

func play(clip: String) -> void:
	if anim==clip: return
	anim = clip
	motion.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	motion.play(clip,.23)

func reply(danger: bool) -> String:
	linger = 4.
	return who+"\n"+("Скорее под крышу! На площади опасно!" if danger else LINES[role])

func plan(period: int) -> void:
	stage = period
	var plaza := Vector3(-11.47,.05,0)
	var offset := Vector3((index%5-2)*.71,0,(index/5-1.5)*.8)
	var end: Vector3 = home[1] if period==0 else work
	var entry: Vector3 = home[0] if period==0 else work
	if period==3:
		end = Vector3(-16.76,.11,.08)+offset
		entry = plaza
	elif period==2:
		end = Vector3(-9.+(index%6)*3.6,.04,-10.+(index/6)*2.1)
		entry = end
	path = road.route(position,entry)
	if entry!=end: path.append(end)

func step(dt: float,hour: float,alarm: bool,player: Vector3) -> void:
	var period := 0 if hour<6 or hour>=22 else (1 if hour<13 or (hour>=15 and hour<18) else (2 if hour<15 else 3))
	if alarm: period = 0
	if stage!=period: plan(period)
	var gap := player-global_position
	var active := gap.length_squared()<38*38
	motion.active = active
	linger -= dt
	if not alarm and (gap.length()<2.3 or linger>0):
		if active:
			play("idle")
			if gap.length()<2.3: rotation.y = rotate_toward(rotation.y,atan2(gap.x,gap.z),dt*4.)
		return
	if path.is_empty():
		if period==1 and role in [0,2,6]:
			plan(2)
			stage = period
			linger = 4.
			if position.distance_to(path.back())<.2: plan(1)
		if active: play("gather_praise" if period==1 and role in [3,5] else "idle")
		return
	var diff: Vector3 = path.front()-position
	position = position.move_toward(path.front(),dt*(3.25 if alarm else 1.18+index*.019))
	if active:
		rotation.y = rotate_toward(rotation.y,atan2(diff.x,diff.z),dt*5.)
		play("run" if alarm else "walk")
	if diff.length()<.13: path.pop_front()
