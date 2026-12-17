extends "res://scripts/FrontierBase.gd"
## Add an optional place without altering the frontier's existing main quests,
## travel logic, or save format.
const BeaconShrine = preload("res://scripts/BeaconShrine.gd")
const BEACON_ID := "duskbeacon"
const BEACON_POSITION := Vector2(-49.0, 535.0)
const BEACON_REWARD := 18
const BELL_TONGUE_KEY := "duskbeacon:bell_tongue"
const BELL_DONE_KEY := "duskbeacon:bell_restored"

func setup(land: Node3D, data: Landscape) -> void:
	var road: Vector2 = data._nearest_backbone(BEACON_POSITION, 6)
	var approach := BEACON_POSITION.direction_to(road)
	var spec := {
		"id": BEACON_ID,
		"title": "Погасший маяк",
		"kind": "temple",
		"style": "plains",
		"pos": BEACON_POSITION,
		"yaw": atan2(-approach.x, -approach.y),
		"radius": 7.6,
		"hidden": true,
	}
	# Register before the base reads its profile or requests terrain jobs.
	# Nearby foliage respects the same building clearing as every other site.
	data.sites.append(spec)
	data._put(data.pads, BEACON_POSITION - Vector2.ONE * 35.0, BEACON_POSITION + Vector2.ONE * 35.0, spec)
	# A small clearing for the pack shelter, not another map destination.
	var shelter_center := BEACON_POSITION + BeaconShrine.BellTrail.SHED_LOCAL.rotated(-float(spec.yaw))
	var shelter := {"id": "duskbeacon_shelter", "kind": "camp", "style": "plains",
		"pos": shelter_center, "yaw": spec.yaw, "radius": 4.25}
	data._put(data.pads,shelter_center-Vector2.ONE*31.0,shelter_center+Vector2.ONE*31.0,shelter)
	super.setup(land, data)

func _read() -> void:
	super._read()
	if not ready_to_save or unreadable_profile == profile_path: return
	# FrontierBase validates the base keys and intentionally drops non-site
	# flags. Validate precisely the two optional trail bits in solved only.
	var saved: ConfigFile = Store.load_config(profile_path)
	if not saved or not saved.has_section("Progress"): return
	var trail: Variant = saved.get_value("Progress", "solved", {})
	if not trail is Dictionary: return
	for key: String in [BELL_TONGUE_KEY,BELL_DONE_KEY]:
		var value: Variant = trail.get(key,false)
		if value is bool and value: solved[key] = true
	if solved.has(BELL_DONE_KEY): solved[BELL_TONGUE_KEY] = true

func _build(s: Dictionary) -> void:
	if s.id != BEACON_ID:
		super._build(s)
		return
	if objects.has(BEACON_ID):
		return
	var shrine := BeaconShrine.new()
	add_child(shrine)
	shrine.install(world, hero, s, solved.has(BEACON_ID), claimed.has(BEACON_ID))
	shrine.install_bell_trail(solved.has(BELL_TONGUE_KEY),solved.has(BELL_DONE_KEY))
	objects[BEACON_ID] = shrine

func _points(n: Node3D, id: String, list: Array) -> void:
	if id != BEACON_ID:
		super._points(n, id, list)
		return
	n.append_beacon_points(list)

func interact() -> void:
	if prompt_id != BEACON_ID or not prompt_key.begins_with("beacon_"):
		super.interact()
		return
	if world.magic.dead or world.magic.menu_open or world.arrival_active or world.region.below or not inside_id.is_empty() or get_tree().paused:
		return
	if is_instance_valid(map_ui) and map_ui.is_open():
		return
	if is_instance_valid(waystones) and waystones.is_open():
		return
	var shrine: Node3D = objects.get(BEACON_ID)
	if not is_instance_valid(shrine):
		return
	var prompt: String = prompt_key
	var point: Vector3 = shrine.beacon_point(prompt)
	if not point.is_finite() or hero.global_position.distance_to(point + Vector3.UP * 0.9) >= 2.8:
		return
	var result: String = shrine.use_beacon(prompt)
	match result:
		"read":
			world.region.notice("Надпись смотрителя\nСначала Луна, провожающая ночь. Затем Солнце, встречающее утро.", 6.0)
		"moon":
			world.region.notice("Огонь Луны вернулся. Теперь зажги чашу Солнца.", 3.5)
		"wrong":
			world.region.notice("Чаша Солнца не разгорелась. Загляни на плиту у входа.", 3.8)
		"solved":
			solved[BEACON_ID] = true
			_save()
			world.region.notice("Маяк снова горит. Печать сундука рассеялась.", 4.0)
		"locked":
			world.region.notice("Маяк не горит. Замок держит печать двух чаш.", 3.4)
		"reward":
			if not claimed.has(BEACON_ID):
				claimed[BEACON_ID] = true
				coins += BEACON_REWARD
				_save()
				world.region.notice("Награда смотрителя · +%d монет" % BEACON_REWARD, 4.0)
		"bell_hint":
			world.region.notice("У колокола нет языка. Смотритель носил его в навес. Ищи сложенные камни с медными метками.", 6.5)
		"bell_find":
			solved[BELL_TONGUE_KEY] = true
			_save()
			world.region.notice("Найден язык колокола. Отнеси его к маяку по каменным меткам.", 5.0)
		"bell_restore":
			solved[BELL_TONGUE_KEY] = true
			solved[BELL_DONE_KEY] = true
			_save()
			world.region.notice("Колокол снова звучит. Огонь вернулся в дорожные фонари.", 4.8)
		"bell_ring":
			world.region.notice("Звон долетел до тропы. Теперь путники знают, где искать свет.", 3.9)
	prompt_key = ""
	prompt_id = ""
	action.hide()
