extends "res://scripts/VeiraLanNetwork.gd"
## Menu/kernel stays outside the original Veira scene. No campaign save, camera
## or world is reconstructed on return from the isolated LAN expedition.
var solo
var launcher: Button
var host_button: Button
var join_button: Button
var leave_button: Button
var fire_button: Button
var ice_button: Button
var view_button: Button
var renew: Button
var address_input: LineEdit
var skin_pick: OptionButton
var bind_pick: OptionButton
var status: Label
var badge: Label
var menu: ColorRect
var viewport_box: TextureRect
var playfield: SubViewport
var hud: Control
var held := {}
var frozen: Array = []
var prior_pause := false
var lobby_focus: WeakRef
var was_solo_visible := true
var host_ips := PackedStringArray()

func _ready() -> void:
	layer = 110
	process_mode = Node.PROCESS_MODE_ALWAYS
	init_net()
	launcher = _button("Локальная игра", open_menu)
	add_child(launcher)
	_pin(launcher,Vector2(0,0),Rect2(23,174,175,48))
	menu = ColorRect.new()
	menu.color = Color("#101b25")
	add_child(menu); menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	menu.add_child(center); center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var skin := StyleBoxFlat.new()
	skin.bg_color = Color("#1c2a32"); skin.border_color = Color("#8d7957")
	skin.set_border_width_all(2); skin.set_corner_radius_all(13)
	for side in [SIDE_LEFT,SIDE_RIGHT]: skin.set_content_margin(side,23)
	for side in [SIDE_TOP,SIDE_BOTTOM]: skin.set_content_margin(side,16)
	panel.add_theme_stylebox_override("panel",skin)
	center.add_child(panel)
	var layout := VBoxContainer.new()
	layout.custom_minimum_size.x = 655
	layout.add_theme_constant_override("separation",9)
	panel.add_child(layout)
	layout.add_child(_label("В Е Й Р А   /   С Е Т Е В А Я   Э К С П Е Д И Ц И Я",16,Color("#d2b77e")))
	layout.add_child(_label("Каменный Венец",35,Color("#f5ead1")))
	var hint := _label("Два мага против стражей руин. Оба подключитесь к одной сети Wi-Fi или один раздаст точку доступа. Интернет не нужен.",19,Color("#c6d5d8"))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(hint)
	var picks := HBoxContainer.new(); picks.add_theme_constant_override("separation",12)
	layout.add_child(picks)
	var skin_col := VBoxContainer.new(); skin_col.size_flags_horizontal=Control.SIZE_EXPAND_FILL; picks.add_child(skin_col)
	skin_col.add_child(_label("Твоя героиня",16,Color("#d2b77e")))
	skin_pick = OptionButton.new()
	for title in ["Мику","Агнес","Blondie"]: skin_pick.add_item(title)
	skin_pick.custom_minimum_size.y = 52
	skin_col.add_child(skin_pick)
	var ip_col := VBoxContainer.new(); ip_col.size_flags_horizontal=Control.SIZE_EXPAND_FILL; picks.add_child(ip_col)
	ip_col.add_child(_label("Мой адрес для комнаты",16,Color("#d2b77e")))
	var addresses := HBoxContainer.new(); ip_col.add_child(addresses)
	bind_pick = OptionButton.new(); bind_pick.custom_minimum_size = Vector2(177,52); addresses.add_child(bind_pick)
	renew = _button("Обновить",_ips); addresses.add_child(renew)
	host_button = _button("Создать комнату",_make_host); layout.add_child(host_button)
	layout.add_child(_label("Или введи адрес с экрана ведущего",17,Color("#c6d5d8")))
	var connect_row := HBoxContainer.new(); connect_row.add_theme_constant_override("separation",10)
	layout.add_child(connect_row)
	address_input = LineEdit.new()
	address_input.placeholder_text = "Например: 192.168.43.1:24618"
	address_input.max_length=21
	address_input.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	address_input.custom_minimum_size = Vector2(320,54)
	connect_row.add_child(address_input); address_input.text_submitted.connect(_submitted)
	join_button = _button("Подключиться",_make_client); connect_row.add_child(join_button)
	status = _label("",19,Color("#f3d7a3")); status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; status.custom_minimum_size.y=57
	layout.add_child(status)
	layout.add_child(_label("Отдельная вылазка. Сюжет и одиночное сохранение не меняются.",16,Color("#adbcc2")))
	viewport_box = TextureRect.new(); viewport_box.name="ExpeditionScreen"; viewport_box.mouse_filter=Control.MOUSE_FILTER_IGNORE
	viewport_box.expand_mode=TextureRect.EXPAND_IGNORE_SIZE; viewport_box.stretch_mode=TextureRect.STRETCH_SCALE
	add_child(viewport_box); viewport_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud = Control.new(); add_child(hud); hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); hud.mouse_filter=Control.MOUSE_FILTER_IGNORE
	badge = _label("",19,Color("#ffefc9")); badge.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(badge); _pin(badge,Vector2(0.5,0),Rect2(-355,15,710,75))
	var cross := _label("·",32,Color.WHITE); cross.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(cross); _pin(cross,Vector2(0.5,0.5),Rect2(-17,-25,34,50))
	fire_button = _button("Огонь",_cast.bind(0)); hud.add_child(fire_button); _pin(fire_button,Vector2.ONE,Rect2(-172,-115,142,79))
	ice_button = _button("Лёд",_cast.bind(1)); hud.add_child(ice_button); _pin(ice_button,Vector2.ONE,Rect2(-328,-115,140,79))
	view_button = _button("Сменить вид",_change_view); hud.add_child(view_button); _pin(view_button,Vector2(1,0),Rect2(-177,19,152,51))
	leave_button = _button("Вернуться в соло",leave_room); add_child(leave_button)
	_pin(leave_button,Vector2(0,1),Rect2(24,-79,201,55))
	_refresh()

func _label(words: String,font_size:int,color:Color) -> Label:
	var l:=Label.new(); l.text=words; l.mouse_filter=Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size",font_size); l.add_theme_color_override("font_color",color)
	l.add_theme_color_override("font_shadow_color",Color("#171b1f")); l.add_theme_constant_override("shadow_offset_y",1)
	return l

func _button(words:String, action:Callable) -> Button:
	var b:=Button.new(); b.text=words; b.custom_minimum_size.y=50
	b.add_theme_font_size_override("font_size",20); b.pressed.connect(action)
	return b

func _pin(c:Control,anchor:Vector2,r:Rect2) -> void:
	c.anchor_left=anchor.x; c.anchor_right=anchor.x; c.anchor_top=anchor.y; c.anchor_bottom=anchor.y
	c.offset_left=r.position.x; c.offset_right=r.end.x; c.offset_top=r.position.y; c.offset_bottom=r.end.y

func _ips() -> void:
	var old := bind_pick.get_item_text(bind_pick.selected) if bind_pick.selected>=0 else ""
	host_ips=interfaces()
	bind_pick.clear()
	for ip in host_ips: bind_pick.add_item(ip)
	if host_ips.is_empty(): bind_pick.add_item("Адрес не найден")
	if host_ips.has(old): bind_pick.select(host_ips.find(old))

func _make_host() -> void:
	var index := bind_pick.selected
	host(host_ips[index] if index>=0 and index<host_ips.size() else "",skin_pick.selected)

func _make_client() -> void:
	if address_input.has_focus(): address_input.release_focus()
	join(address_input.text,skin_pick.selected)

func _submitted(_words:String) -> void:
	if state=="menu": _make_client()

func _cast(spell:int) -> void:
	if state=="playing" and is_instance_valid(arena): arena.cast_local(spell)

func _change_view() -> void:
	if state=="playing" and is_instance_valid(arena): arena.toggle_view()

func _msg(s:String) -> void:
	if is_instance_valid(status): status.text=s

func _refresh() -> void:
	var active := state=="playing"
	menu.visible = state not in ["idle","playing"]
	launcher.visible = state=="idle"
	leave_button.visible = state!="idle"
	leave_button.text="Выйти из вылазки" if active else "Вернуться в соло"
	if active: _pin(leave_button, Vector2.ZERO, Rect2(22,18,206,52))
	else: _pin(leave_button, Vector2(0,1), Rect2(24,-79,201,55))
	hud.visible=active; viewport_box.visible=active
	for b in [host_button,join_button,renew,skin_pick,bind_pick]: b.disabled = state!="menu"
	address_input.editable=state=="menu"

func open_menu() -> void:
	if state!="idle" or not is_instance_valid(solo) or get_tree().current_scene!=solo: return
	if solo.frontier != null and solo.frontier.rest != null and solo.frontier.rest.busy: return
	prior_pause=get_tree().paused
	lobby_focus = weakref(get_viewport().gui_get_focus_owner()) if get_viewport().gui_get_focus_owner()!=null else null
	var h=solo.get_node_or_null("Pilgrim")
	if is_instance_valid(h):
		var idx:=SKINS.find(h.avatar_id)
		if idx>=0: skin_pick.select(idx)
		h.release_controls()
	if is_instance_valid(solo.magic): solo.magic.release_input()
	was_solo_visible = solo.visible
	# Locally pause every explicit opt-out; children that inherit their
	# process mode or visibility need no per-frame changes.
	frozen.clear()
	frozen.append([weakref(solo),solo.process_mode,-1])
	for n in solo.find_children("*","Node",true,false):
		var is_layer:= n is CanvasLayer
		if is_layer or n.process_mode not in [Node.PROCESS_MODE_INHERIT,Node.PROCESS_MODE_DISABLED]:
			frozen.append([weakref(n),n.process_mode,int(n.visible) if is_layer else -1])
			if is_layer: n.hide()
			n.process_mode=Node.PROCESS_MODE_DISABLED
	solo.hide(); solo.process_mode=Node.PROCESS_MODE_DISABLED
	get_tree().current_scene=self
	get_tree().paused=false
	state="menu"; _ips(); _refresh()
	_msg("Создай комнату или введи адрес друга. Соло продолжится с этого места.")

func leave_room() -> void:
	if state=="idle": return
	held.clear()
	_stop_transport(true); _drop_arena()
	state="idle"
	_refresh()
	if not is_instance_valid(solo): return
	get_tree().paused=prior_pause
	for row in frozen:
		var n=row[0].get_ref()
		if not is_instance_valid(n): continue
		n.process_mode=row[1]
		if row[2]>=0: n.visible=bool(row[2])
	frozen.clear()
	solo.visible=was_solo_visible
	get_tree().current_scene=solo
	if lobby_focus!=null and is_instance_valid(lobby_focus.get_ref()): lobby_focus.get_ref().grab_focus()

func _build_arena() -> void:
	playfield=SubViewport.new()
	playfield.own_world_3d=true
	playfield.audio_listener_enable_3d=true
	playfield.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	playfield.size=Vector2i(viewport_box.size).max(Vector2i(320,180))
	add_child(playfield)
	viewport_box.texture=playfield.get_texture()
	arena=load("res://scripts/VeiraLanArena.gd").new()
	arena.name="StoneCrownExpedition"
	playfield.add_child(arena)
	arena.local_cast.connect(local_spell)
	arena.cast_fx.connect(tell_fx)
	arena.setup(host_side,SKINS[own_skin],SKINS[other_skin])
	badge.text=arena.hud_text()

func _drop_arena() -> void:
	arena=null
	viewport_box.texture=null
	if is_instance_valid(playfield):
		playfield.set_process_input(false)
		remove_child(playfield)
		playfield.queue_free()
	playfield=null

func _process(dt:float) -> void:
	if state=="idle": return
	sync_tick(dt)
	if state=="playing" and is_instance_valid(arena):
		var dims:=Vector2i(viewport_box.size).max(Vector2i(320,180))
		if playfield.size!=dims: playfield.size=dims
		badge.text=arena.hud_text()

func _buttons() -> Array:
	match state:
		"idle": return [launcher]
		"playing": return [fire_button,ice_button,view_button,leave_button]
		"menu": return [host_button,join_button,renew,leave_button]
		_: return [leave_button]

func _input(e:InputEvent) -> void:
	if is_instance_valid(skin_pick) and (skin_pick.get_popup().visible or bind_pick.get_popup().visible): return
	if e is InputEventKey and e.pressed and not e.echo:
		if state!="idle" and e.keycode==KEY_ESCAPE:
			get_viewport().set_input_as_handled(); leave_room.call_deferred(); return
		if state=="playing" and e.keycode in [KEY_1,KEY_2,KEY_SPACE]:
			get_viewport().set_input_as_handled(); _cast(1 if e.keycode==KEY_2 else 0); return
	var touch := e is InputEventScreenTouch
	var mouse: bool = e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT
	if touch or mouse:
		var id: int= e.index if touch else -1
		var target:Button
		for b:Button in _buttons():
			if not b.disabled and b.is_visible_in_tree() and b.get_global_rect().has_point(e.position):
				target=b; break
		if e.pressed and target!=null:
			held[id]=[target,e.position]; get_viewport().set_input_as_handled(); return
		if not e.pressed and held.has(id):
			var saved:Array=held[id]; held.erase(id); get_viewport().set_input_as_handled()
			if not e.canceled and target==saved[0] and e.position.distance_to(saved[1])<32.0:
				target.pressed.emit()
			return
	elif e is InputEventScreenDrag and held.has(e.index):
		get_viewport().set_input_as_handled(); return
	if state=="playing" and is_instance_valid(playfield):
		var forwarded := e.xformed_by(viewport_box.get_global_transform_with_canvas().affine_inverse())
		playfield.push_input(forwarded,true)
		get_viewport().set_input_as_handled()

func _notification(what:int) -> void:
	if what==NOTIFICATION_WM_GO_BACK_REQUEST and state!="idle": leave_room.call_deferred()
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT]: held.clear()
