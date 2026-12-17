extends "res://scripts/Masonry.gd"
## Three original, non-blocking noticeboards. Text gives directions, never a puzzle answer.
const Letters = preload("res://scripts/TravelMarks.gd")
const NOTES := {
	"willow": {
		"at": Vector2(-2.51, 261.92), "toward": Vector2(-5.65, 259.36), "sign": "ДОМА БРОДА",
		"title": "Дома Ивового Брода", "source": "ДОСКА У ВОРОТ",
		"leaves": ["Дом лесника\nТравница\nдо ворот", "Столярная\nза воротами"],
		"words": "Перед воротами к западу от тропы стоит дом лесника, к востоку, у грядок, дом травницы. Столярная за воротами, к западу от дороги. Двери открыты, заходи с крыльца.",
	},
	"salt": {
		"at": Vector2(-1170.30, 1462.46), "toward": Vector2(-1171.24, 1464.86), "sign": "ВХОД  ←",
		"title": "Вход в Соляные катакомбы", "source": "ДОСКА СОЛЕВАРОВ",
		"leaves": ["Обход скалы\nс запада\nк факелу", "Соляные\nкатакомбы"],
		"words": "Камень пути поставили за скалой. Обойди скалу слева от этой доски, с запада. На другой стороне ищи вход с факелом. Под землёй старый ход артели отмечен зарубками.",
	},
	"starveil": {
		"at": Vector2(-230.80, 2677.92), "toward": Vector2(-235.32, 2674.54), "sign": "ЗИМНИЙ САД",
		"title": "Зимний сад Академии", "source": "ДОСКА БЕЛОЙ ЗВЕЗДЫ",
		"leaves": ["По восточной\nстороне двора", "Теплица\nза столами"],
		"words": "За воротами держись восточной стороны двора. За рабочими столами увидишь маленькую теплицу под снегом. Возле её двери лежит записка садовницы.",
	}
}
var paper: StandardMaterial3D
const PAPER := 9

func install(world: Node3D, id: String) -> void:
	var note: Dictionary = NOTES[id]
	name = "WaysideNote_" + id
	var p: Vector2 = note.at
	var towards := p.direction_to(note.toward)
	var y: float = world.surface_height(p.x,p.y) if p.y < 432.0 else world.frontier.chunks.surface_height(p)
	var ground := Vector3(p.x,y,p.y)
	var query := PhysicsRayQueryParameters3D.create(ground+Vector3.UP*.65,ground-Vector3.UP*.77,1,[world.frontier.hero.get_rid()])
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.normal.y > .72: ground.y = hit.position.y
	global_position = ground
	rotation.y = atan2(towards.x,towards.y)
	paper = (materials[LINEN] as StandardMaterial3D).duplicate()
	paper.albedo_color = Color("#d9c491")
	paper.roughness = .97
	for side: float in [-1,1]:
		piece(Vector3(side*.61,.94,-.075),Vector3(.133,1.94,.142),BEAM,false,Vector3(.018,side*.065,-side*.021))
		piece(Vector3(side*.60,.10,-.07),Vector3(.31,.28,.31),ROCK,false,Vector3(.17,side*1.1,.22),3)
		piece(Vector3(side*.62,1.723,.053),Vector3(.041,.045,.068),IRON,false,Vector3(PI*.5,0,0),1)
	for i in 5:
		piece(Vector3(.015*sin(i*2.7),1.04+i*.139,.012),Vector3(1.38-.061*sin(i*2.41),.145,.097),WOOD,false,Vector3(0,.01*sin(i),.013*sin(i*2.4)))
	piece(Vector3(.015,1.807,.02),Vector3(1.57,.108,.294),BEAM,false,Vector3(-.14,.005,-.018))
	piece(Vector3(0,1.646,.074),Vector3(1.34,.154,.057),BEAM,false,Vector3(0,0,.009))
	piece(Vector3(-.204,1.292,.078),Vector3(.566,.407,.013),PAPER,false,Vector3(0,0,-.071))
	piece(Vector3(.401,1.248,.080),Vector3(.418,.323,.016),PAPER,false,Vector3(0,0,.089))
	for side: float in [-1,1]:
		var leaf := -.203 if side < 0 else .40
		piece(Vector3(leaf+.065,1.467 if side<0 else 1.398,.102),Vector3(.036,.024,.016),IRON)
		var ink := Label3D.new()
		ink.text = note.leaves[0 if side<0 else 1]
		ink.font = Letters.RUS
		ink.font_size = 30 if side<0 else 25
		ink.pixel_size = .00262
		ink.outline_size = 0
		ink.modulate = Color("#4d3830")
		ink.position = Vector3(leaf,1.275 if side<0 else 1.232,.101)
		ink.rotation.z = -.071 if side<0 else .089
		ink.visibility_range_end = 10.0
		add_child(ink)
	bake()
	for mesh: Node in get_children():
		if mesh is GeometryInstance3D:
			mesh.visibility_range_end = 48.0
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var title := Label3D.new()
	title.text = note.sign
	title.font = Letters.RUS
	title.font_size = 34
	title.outline_size = 3
	title.pixel_size = .00298
	title.modulate = Color("#f1deb2")
	title.outline_modulate = Color("#302318")
	title.position = Vector3(0,1.648,.109)
	title.visibility_range_end = 18.0
	add_child(title)

func _palette(key: int) -> Material:
	if key == PAPER: return paper
	return super._palette(key)

func in_reach(hero: CharacterBody3D, camera: Camera3D, combat: Node3D) -> bool:
	if not hero.is_on_floor(): return false
	var local := to_local(hero.global_position)
	if local.z < .22 or absf(local.y-.89) > 1.0: return false
	var to_face := to_global(Vector3(0,1.18,.12)) - hero.global_position
	if to_face.length_squared() > 2.18*2.18: return false
	var from := camera.global_position if is_instance_valid(camera) else hero.global_position + Vector3.UP*.5
	var end := to_global(Vector3(0,1.23,.14))
	if is_instance_valid(camera) and (-camera.global_basis.z).dot((end-from).normalized()) < .30: return false
	return combat.world_clear(hero.global_position + Vector3.UP*.53,end)
