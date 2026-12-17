extends "res://scripts/FrontierBellCore.gd"
## Salt Catacombs only. All other sites keep the existing constructors.
const SaltCatacombs = preload("res://scripts/VeiraSaltCatacombs.gd")
const SALT_SITE_ID := "salt"

func _build(s: Dictionary) -> void:
	if s.id != SALT_SITE_ID:
		super._build(s)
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

func interact() -> void:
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
