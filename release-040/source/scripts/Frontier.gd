extends "res://scripts/FrontierBase.gd"
## Add an optional place without altering the frontier's existing main quests,
## travel logic, or save format.
const BeaconShrine = preload("res://scripts/BeaconShrine.gd")
const BEACON_ID := "duskbeacon"
const BEACON_POSITION := Vector2(-49.0, 535.0)
const BEACON_REWARD := 18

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
	super.setup(land, data)

func _build(s: Dictionary) -> void:
	if s.id != BEACON_ID:
		super._build(s)
		return
	if objects.has(BEACON_ID):
		return
	var shrine := BeaconShrine.new()
	add_child(shrine)
	shrine.install(world, hero, s, solved.has(BEACON_ID), claimed.has(BEACON_ID))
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
	prompt_key = ""
	prompt_id = ""
	action.hide()
