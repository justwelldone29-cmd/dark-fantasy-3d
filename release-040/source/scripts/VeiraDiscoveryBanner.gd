extends Control
## Thin, input-transparent expedition placard beneath the original compass.
const Marks = preload("res://scripts/TravelMarks.gd")
const BORDER := Color("#a68d6488")
const INK := Color("#f9e9c8")
const SOFT := Color("#e2bc82")
const NIGHT := Color("#0c171def")
var queue: Array[Dictionary] = []
var revealed: Dictionary = {}
var current: Dictionary = {}
var age := 0.0
var world: Node3D
var battle: Node3D

func setup(owner_world: Node3D, owner_battle: Node3D) -> void:
	world = owner_world
	battle = owner_battle
	name = "LocationDiscoveryBanner"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	battle._at(self, Vector2(0.5, 0.0), Rect2(-230.0, 77.0, 460.0, 130.0))
	set_process(false)
	hide()

func announce(place_name: String, quest_hint: String, site: Dictionary, seconds: float) -> void:
	# Two original notifiers can fire for a highland landmark. Only show it once.
	if revealed.has(place_name):
		return
	revealed[place_name] = true
	if queue.size() >= 4:
		queue.pop_front()
	queue.append({"title": place_name, "hint": quest_hint, "kind": Marks.kind(site), "type": Marks.describe(site) if not site.is_empty() else "", "duration": clampf(seconds + 0.3, 3.2, 6.0)})
	if current.is_empty():
		_next()
	set_process(true)

func _next() -> void:
	age = 0.0
	if queue.is_empty():
		current.clear()
		hide()
		set_process(false)
	else:
		current = queue.pop_front()
		queue_redraw()

func _process(delta: float) -> void:
	if not is_instance_valid(battle) or not is_instance_valid(world):
		queue_free()
		return
	if current.is_empty():
		_next()
		return
	var blocked: bool = battle.menu_open or battle.dead or world.arrival_active or not battle.hud.is_visible_in_tree()
	if is_instance_valid(world.frontier):
		var f: Node3D = world.frontier
		blocked = blocked or (is_instance_valid(f.map_ui) and f.map_ui.is_open()) or (is_instance_valid(f.waystones) and f.waystones.is_open())
	if blocked:
		hide()
		return
	age += delta
	if age >= float(current.duration):
		_next()
		return
	show()
	queue_redraw()

func _center_line(font: Font, value: String, center: Vector2, width: float, preferred: int, color: Color) -> void:
	var px := preferred
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
	if measured > width:
		px = maxi(12, floori(float(px) * width / measured))
		measured = font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
	var at := Vector2(center.x - 0.5 * measured, center.y)
	draw_string(font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, color)

func _draw() -> void:
	if current.is_empty() or not is_instance_valid(world):
		return
	var alpha := smoothstep(0.0, 0.30, age) * (1.0 - smoothstep(float(current.duration) - 0.50, float(current.duration), age))
	var raised := lerpf(-7.0, 0.0, smoothstep(0.0, 0.40, age))
	var w := minf(398.0, get_viewport_rect().size.x - 38.0)
	var x := 0.5 * size.x
	var hint: String = current.hint
	var detail: String = current.type if hint.is_empty() else hint
	var h := 89.0 if detail.is_empty() else 110.0
	var l := x - w * 0.5
	var r := x + w * 0.5
	var p := PackedVector2Array([Vector2(l+13,raised), Vector2(r-13,raised), Vector2(r,raised+14), Vector2(r,raised+h-13), Vector2(r-13,raised+h), Vector2(l+13,raised+h), Vector2(l,raised+h-13), Vector2(l,raised+14)])
	draw_colored_polygon(p, Color(NIGHT, NIGHT.a * alpha))
	var outline := p.duplicate()
	outline.append(p[0])
	draw_polyline(outline, Color(BORDER, BORDER.a * alpha), 1.0, true)
	var emblem := Vector2(x, 21.0 + raised)
	Marks.icon(self, emblem, 11.0, current.kind, Color(SOFT, alpha))
	draw_line(emblem - Vector2(49, 0), emblem - Vector2(20, 0), Color(BORDER, BORDER.a * alpha), 1.0, true)
	draw_line(emblem + Vector2(20, 0), emblem + Vector2(49, 0), Color(BORDER, BORDER.a * alpha), 1.0, true)
	_center_line(ThemeDB.fallback_font, "МЕСТО ОТКРЫТО", Vector2(x, raised + 48.0), w - 24.0, 13, Color(SOFT, alpha))
	_center_line(Marks.RUS, current.title, Vector2(x, raised + 78.0), w - 28.0, 30, Color(INK, alpha))
	if not detail.is_empty():
		_center_line(ThemeDB.fallback_font, detail, Vector2(x, raised + 99.0), w - 28.0, 14, Color(SOFT, alpha))
