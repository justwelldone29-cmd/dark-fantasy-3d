extends "res://scripts/FrontierBellCore.gd"
## Salt Catacombs only. All other sites keep the existing constructors.
const SaltCatacombs = preload("res://scripts/VeiraSaltCatacombs.gd")
const SALT_SITE_ID := "salt"
const NURSERY_HOME := "starveil"
const NURSERY_NODE := NodePath("WinterNursery")
const NURSERY_SCRIPT := "res://scripts/VeiraAcademyNursery.gd"
const NURSERY_DONE_KEY := "starveil:nursery_open"
const Waynote = preload("res://scripts/VeiraWaynote.gd")
const WAYNOTE_KEY := "wayside_note"
var waynotes: Dictionary = {}

func step() -> void:
	super.step()
	if not is_instance_valid(hero) or not is_instance_valid(action) or not is_instance_valid(quest.menu): return
	if not inside_id.is_empty() or world.region.below or world.arrival_active or world.magic.menu_open or world.magic.dead or get_tree().paused:
		return
	var pos := Vector2(hero.global_position.x,hero.global_position.z)
	for id: String in Waynote.NOTES:
		var at: Vector2 = Waynote.NOTES[id].at
		var gap := pos.distance_squared_to(at)
		if gap < 45.0*45.0 and not waynotes.has(id):
			var board := Waynote.new()
			add_child(board)
			board.install(world,id)
			waynotes[id] = board
		elif gap > 53.0*53.0 and waynotes.has(id):
			waynotes[id].queue_free()
			waynotes.erase(id)
	# Inspect both old systems' candidates, not just their buttons (our prompt also hides those buttons).
	if waynotes.is_empty() or action.visible or not prompt_key.is_empty() or _waynote_has_other_prompt(): return
	if not _waynote_safe(): return
	for id: String in waynotes:
		var board: Node3D = waynotes[id]
		if board.in_reach(hero,world.magic.camera,world.magic):
			prompt_key = WAYNOTE_KEY
			prompt_id = id
			action.text = "Прочитать объявление"
			action.show()
			return

func _waynote_has_other_prompt() -> bool:
	return not world.region.current.is_empty() or (is_instance_valid(life) and not life.focused.is_empty())

func _waynote_safe() -> bool:
	if not inside_id.is_empty() or world.region.below or world.arrival_active or world.magic.dead or world.magic.menu_open or get_tree().paused or quest.menu.opened: return false
	if is_instance_valid(map_ui) and map_ui.is_open(): return false
	if is_instance_valid(waystones) and waystones.is_open(): return false
	return travel_allowed(false)

func _read_waynote(id: String) -> void:
	var board: Node3D = waynotes.get(id)
	if not _waynote_safe() or _waynote_has_other_prompt() or not is_instance_valid(board) or not board.in_reach(hero,world.magic.camera,world.magic): return
	var note: Dictionary = Waynote.NOTES[id]
	quest.menu.show_words(note.source,note.title,note.words,[])
	prompt_key = ""
	prompt_id = ""
	action.hide()


func _read() -> void:
	super._read()
	if not ready_to_save or unreadable_profile == profile_path: return
	var cfg: ConfigFile = Store.load_config(profile_path)
	if not cfg or not cfg.has_section("Progress"): return
	var flags: Variant = cfg.get_value("Progress", "solved", {})
	if not flags is Dictionary: return
	var complete: Variant = flags.get(NURSERY_DONE_KEY, false)
	if complete is bool and complete: solved[NURSERY_DONE_KEY] = true

func _nursery() -> Node3D:
	var home: Node3D = objects.get(NURSERY_HOME)
	return home.get_node_or_null(NURSERY_NODE) if is_instance_valid(home) else null

func _attach_nursery() -> void:
	if _nursery(): return
	var home: Node3D = objects.get(NURSERY_HOME)
	if not is_instance_valid(home) or home.surface_route.size() < 2: return
	var factory := load(NURSERY_SCRIPT) as GDScript
	if not factory or not factory.can_instantiate(): return
	var garden: Node3D = factory.new()
	home.add_child(garden)
	garden.install(self, solved.has(NURSERY_DONE_KEY))
	garden.cue.connect(_nursery_cue)

func _nursery_cue(value: String) -> void:
	detect_cooldown = 0.0
	match value:
		"wrong_magic": world.region.notice("Лёд не поддаётся. Прогрей пробку направленным огнём.", 3.2)
		"thawed": world.region.notice("Лёд сошёл с крана. Теперь можно пустить воду.", 4.4)
		"water_arrived": world.region.notice("Вода дошла до грядок. Открой дверь и проверь рассаду.", 4.3)


func _build(s: Dictionary) -> void:
	if s.id != SALT_SITE_ID:
		super._build(s)
		if s.id == NURSERY_HOME: _attach_nursery()
		return
	if objects.has(SALT_SITE_ID):
		return
	var site := SaltCatacombs.new()
	world.add_child(site)
	site._initialize_site(world, s)
	objects[SALT_SITE_ID] = site

func _points(n: Node3D, id: String, list: Array) -> void:
	super._points(n, id, list)
	if id == SALT_SITE_ID and inside_id == id and is_instance_valid(n):
		n.append_salt_actions(hero.global_position, list)
	elif id == NURSERY_HOME and inside_id.is_empty():
		var garden := _nursery()
		if garden: garden.append_points(hero.global_position, list)

func interact() -> void:
	if prompt_key == WAYNOTE_KEY:
		_read_waynote(prompt_id)
		return
	if prompt_id == NURSERY_HOME and prompt_key.begins_with("nursery_"):
		_interact_nursery(prompt_key)
		return
	if prompt_id != SALT_SITE_ID or not prompt_key.begins_with("salt_"):
		super.interact()
		return
	if inside_id != SALT_SITE_ID or world.magic.dead or world.magic.menu_open or world.arrival_active or get_tree().paused:
		return
	if is_instance_valid(map_ui) and map_ui.is_open():
		return
	var site: Node3D = objects.get(SALT_SITE_ID)
	if not is_instance_valid(site):
		return
	var result: String = site.use_salt_action(prompt_key, hero.global_position)
	match result:
		"trace":
			world.region.notice("Зарубки артели\nПо боковому ходу носили соль. Ищи рычаг у решётки.", 5.2)
		"journal":
			world.region.notice("Последняя смена\n«Вода пошла в нижний ход. Людей вывели. Сухой шлюз за собой не запирайте».", 6.3)
		"gate":
			world.region.notice("Решётка поднята. Сухой ход снова соединяет залы.", 4.7)
		_:
			return
	prompt_key = ""
	prompt_id = ""
	action.hide()

func _interact_nursery(key: String) -> void:
	if world.magic.dead or world.magic.menu_open or world.arrival_active or world.region.below or not inside_id.is_empty() or get_tree().paused:
		return
	if is_instance_valid(map_ui) and map_ui.is_open(): return
	if is_instance_valid(waystones) and waystones.is_open(): return
	var garden := _nursery()
	if not garden: return
	var result: String = garden.use(key, hero.global_position)
	match result:
		"note", "note_done":
			var words := "Ночью прихватило кран на бочке. Поднеси к ледяной пробке пламя, потом поверни ручку. Как вода побежит по жёлобу, открой дверь. Проверь белые цветы: их этой весной ждут в полевой лечебнице.\n\nВельда, садовница"
			if result == "note_done":
				words = "Вода снова доходит до грядок. Белые зимники пережили мороз. Как только оттает перевал, отнесу рассаду в полевую лечебницу.\n\nВельда, садовница"
			quest.menu.show_words("ЗАПИСКА НА ПЮПИТРЕ", "Сад под снегом", words, [["nursery_close", "Закрыть"]])
		"still_frozen":
			world.region.notice("Кран схватило льдом. Направь на пробку «Пламя» или «Огненную стрелу».", 4.6)
		"water":
			world.region.notice("Кран открыт. Проследи, куда бежит вода.", 3.1)
		"still_dry":
			world.region.notice("Грядки сухие. Пюпитр у двери подскажет, как пустить воду.", 4.5)
		"waiting":
			world.region.notice("Подожди, пока вода дойдёт до грядок.", 3.1)
		"restored":
			if not solved.has(NURSERY_DONE_KEY):
				solved[NURSERY_DONE_KEY] = true
				_save()
			world.region.notice("Сад под снегом завершён\nВода дошла до грядок. Белые зимники пережили мороз.", 5.5)
		"seeds":
			world.region.notice("Зимники Вельды. Из этих цветов в лечебнице сварят жаропонижающий отвар.", 4.2)
		_:
			return
	detect_cooldown = 0.0
	prompt_key = ""
	prompt_id = ""
	action.hide()
