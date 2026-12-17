extends CanvasLayer
## The only nodes using this MultiplayerAPI live below /root/VeiraLAN.
## Nothing under the campaign tree is addressable by the LAN peer.
const PORT := 24618
const REV := 4801
const SKINS := ["miku", "agnes", "blondie"]
var state := "idle"
var net: SceneMultiplayer
var wire: ENetMultiplayerPeer
var host_side := false
var partner := 0
var epoch := 0
var own_skin := 0
var other_skin := 0
var arena
var tx_time := 0.0
var rx_time := 0
var timeout_at := 0
var last_pose_at := 0
var last_cast_at := 0
var last_pos := Vector3.ZERO
var walk_budget := 1.0
var last_correction := 0
var fixture := false

func init_net() -> void:
	fixture = not OS.has_feature("mobile") and DisplayServer.get_name() == "headless" and "--lan-loopback-fixture" in OS.get_cmdline_user_args()
	net = SceneMultiplayer.new()
	net.allow_object_decoding = false
	net.server_relay = false
	get_tree().set_multiplayer(net, get_path())
	net.connected_to_server.connect(_connected)
	net.peer_connected.connect(_peer_up)
	net.peer_disconnected.connect(_peer_down)
	net.connection_failed.connect(_failed)
	net.server_disconnected.connect(_server_down)

func _msg(_s: String) -> void: pass
func _refresh() -> void: pass
func _build_arena() -> void: pass
func _drop_arena() -> void: pass

func _ipv4(s: String) -> bool:
	if s.length() < 7 or s.length() > 15 or not s.is_valid_ip_address() or s.contains(":"): return false
	var p := s.split(".", true)
	if p.size() != 4: return false
	for part in p:
		if part.is_empty() or not part.is_valid_int() or str(int(part)) != part or int(part) not in range(256): return false
	var a := int(p[0]); var b := int(p[1])
	return (a == 10 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) or (a == 169 and b == 254) or (fixture and s == "127.0.0.1"))

func interfaces() -> PackedStringArray:
	var found := PackedStringArray()
	if fixture: found.append("127.0.0.1")
	for ip in IP.get_local_addresses():
		if _ipv4(ip) and not found.has(ip): found.append(ip)
	return found

func _address(text: String) -> Array:
	var fields := text.strip_edges().split(":", true)
	if fields.size() not in [1,2] or not _ipv4(fields[0]): return []
	var port := PORT
	if fields.size() == 2:
		if not fields[1].is_valid_int() or fields[1] != str(int(fields[1])): return []
		port = int(fields[1])
	if port < 1024 or port > 65535: return []
	return [fields[0], port]

func host(addr: String, skin: int) -> void:
	if state != "menu" or not skin in range(SKINS.size()): return
	if not _ipv4(addr) or not interfaces().has(addr):
		_msg("Нет локального IPv4. Включи Wi-Fi или раздай точку доступа и обнови адреса.")
		return
	wire = ENetMultiplayerPeer.new()
	wire.set_bind_ip(addr)
	var err := wire.create_server(PORT, 1, 4, 65536, 65536)
	if err != OK:
		wire = null
		_msg("Не удалось открыть комнату: порт занят или Wi-Fi отключён.")
		return
	host_side = true; own_skin = skin; partner = 0
	epoch = randi_range(1, 2147483646)
	state = "listening"
	net.multiplayer_peer = wire
	_refresh()
	_msg("Комната открыта. Введи на втором телефоне: %s:%d" % [addr, PORT])

func join(addr: String, skin: int) -> void:
	if state != "menu" or not skin in range(SKINS.size()): return
	var parsed := _address(addr)
	if parsed.is_empty():
		_msg("Нужен локальный IPv4 ведущего, например 192.168.43.1:24618.")
		return
	wire = ENetMultiplayerPeer.new()
	var err := wire.create_client(parsed[0], parsed[1], 4, 65536, 65536)
	if err != OK:
		wire = null
		_msg("Не удалось начать соединение. Проверь Wi-Fi и адрес ведущего.")
		return
	host_side = false; own_skin = skin; partner = 1; epoch = 0
	state = "connecting"; timeout_at = Time.get_ticks_msec() + 13000
	net.multiplayer_peer = wire
	_refresh()
	_msg("Подключение к %s:%d…" % parsed)

func _peer_up(id: int) -> void:
	if not host_side or wire == null or id <= 1: return
	var ep := wire.get_peer(id)
	var address := ep.get_remote_address().trim_prefix("::ffff:") if ep != null else ""
	if state != "listening" or partner != 0 or not _ipv4(address):
		wire.disconnect_peer(id, true)
		return
	partner = id; state = "negotiating"; timeout_at = Time.get_ticks_msec() + 25000
	_msg("Напарник подключился. Проверка версии…")

func _connected() -> void:
	if state != "connecting" or host_side: return
	state = "negotiating"; timeout_at = Time.get_ticks_msec() + 25000
	hello.rpc_id(1, REV, own_skin)

@rpc("any_peer","call_remote","reliable",0)
func hello(rev: int, skin: int) -> void:
	if not host_side or state != "negotiating" or partner <= 1 or net.get_remote_sender_id() != partner: return
	if rev != REV or not skin in range(SKINS.size()):
		_quit_to_menu("Версии игры не совпадают. Обновите оба телефона.")
		return
	other_skin = skin
	welcome.rpc_id(partner, REV, epoch, own_skin, other_skin)

@rpc("authority","call_remote","reliable",0)
func welcome(rev: int, ticket: int, hskin: int, gskin: int) -> void:
	if host_side or state != "negotiating" or net.get_remote_sender_id() != 1 or epoch != 0: return
	if rev != REV or ticket <= 0 or gskin != own_skin or not hskin in range(SKINS.size()):
		_quit_to_menu("Несовместимая комната. Нужна одинаковая версия игры.")
		return
	epoch = ticket; other_skin = hskin
	ready_round.rpc_id(1, epoch)

@rpc("any_peer","call_remote","reliable",0)
func ready_round(ticket: int) -> void:
	if not host_side or state != "negotiating" or net.get_remote_sender_id() != partner or ticket != epoch: return
	_start()
	begin_round.rpc_id(partner, epoch)

@rpc("authority","call_remote","reliable",0)
func begin_round(ticket: int) -> void:
	if host_side or state != "negotiating" or net.get_remote_sender_id() != 1 or ticket != epoch: return
	_start()

func _start() -> void:
	state = "playing"
	timeout_at = 0; tx_time = 0
	_build_arena()
	rx_time = Time.get_ticks_msec()
	last_pose_at = rx_time - 100; last_cast_at = 0; last_correction = 0
	last_pos = Vector3(1.6 if host_side else -1.6, 0.94, 5)
	walk_budget = 1.25
	_refresh()

func sync_tick(dt: float) -> void:
	var now := Time.get_ticks_msec()
	if state in ["connecting","negotiating"] and now > timeout_at:
		_quit_to_menu("Нет ответа. Проверь адрес, одинаковую версию и подключение обоих устройств к одной сети без изоляции клиентов.")
		return
	if state != "playing" or not is_instance_valid(arena): return
	if now - rx_time > 16000:
		_quit_to_menu("Связь с напарником потеряна. Можно подключиться снова.")
		return
	tx_time += dt
	if tx_time < 0.0667: return
	tx_time = 0.0
	var p: Array = arena.get_pose()
	if p.size() == 3 and _in_field(p[0]) and is_finite(p[1]) and int(p[2]) in range(4):
		pose.rpc_id(partner, epoch, p[0], p[1], p[2])
	if host_side:
		var snap: PackedFloat32Array = arena.state_snapshot()
		if snap.size() == 30: encounter.rpc_id(partner, epoch, snap)

func _in_field(p: Vector3) -> bool:
	return p.is_finite() and absf(p.x) <= 21.0 and absf(p.z) <= 21.0 and p.y >= -2.0 and p.y <= 8.0

func _paired(ticket: int) -> bool:
	return state == "playing" and ticket == epoch and partner > 0 and net.get_remote_sender_id() == partner and is_instance_valid(arena)

@rpc("any_peer","call_remote","unreliable_ordered",1)
func pose(ticket: int, pos: Vector3, yaw: float, clip: int) -> void:
	if not _paired(ticket) or not _in_field(pos) or not is_finite(yaw) or absf(yaw) > TAU*4.0 or not clip in range(4): return
	var now := Time.get_ticks_msec()
	var age := now - last_pose_at
	if age < 18: return
	rx_time = now
	if host_side:
		walk_budget = minf(5.8, walk_budget + age * 0.010)
		var distance := Vector2(pos.x-last_pos.x,pos.z-last_pos.z).length()
		if distance > walk_budget or absf(pos.y-last_pos.y) > 3.0 + age * 0.014:
			last_pose_at = now
			if now - last_correction > 520:
				last_correction = now
				recenter.rpc_id(partner, epoch, last_pos)
			return
		walk_budget -= distance
	last_pose_at = now; last_pos = pos
	arena.set_remote_pose(pos, wrapf(yaw,-PI,PI), clip)

@rpc("authority","call_remote","reliable",0)
func recenter(ticket: int, pos: Vector3) -> void:
	if host_side or not _paired(ticket) or not _in_field(pos): return
	if arena.has_method("correct_local"): arena.correct_local(pos)

@rpc("authority","call_remote","unreliable_ordered",2)
func encounter(ticket: int, data: PackedFloat32Array) -> void:
	if host_side or not _paired(ticket) or data.size() != 30: return
	for value in data:
		if not is_finite(value) or absf(value) > 10000: return
	rx_time = Time.get_ticks_msec()
	arena.apply_snapshot(data)

func local_spell(spell: int, direction: Vector3) -> void:
	if state != "playing" or not spell in [0,1] or not direction.is_finite(): return
	if host_side: arena.host_cast(0, spell, direction.normalized())
	else: try_spell.rpc_id(1, epoch, spell, direction.normalized())

@rpc("any_peer","call_remote","reliable",3)
func try_spell(ticket: int, spell: int, direction: Vector3) -> void:
	if not host_side or not _paired(ticket) or not spell in [0,1] or not direction.is_finite() or absf(direction.length_squared()-1.0) > 0.04: return
	var now := Time.get_ticks_msec()
	if now-last_cast_at < 130: return
	last_cast_at = now; rx_time = now
	arena.host_cast(1, spell, direction.normalized())

func tell_fx(slot: int, spell: int, start: Vector3, end: Vector3) -> void:
	if host_side and state == "playing": spell_echo.rpc_id(partner, epoch, slot, spell, start, end)

@rpc("authority","call_remote","reliable",3)
func spell_echo(ticket: int, slot: int, spell: int, start: Vector3, end: Vector3) -> void:
	if host_side or not _paired(ticket) or not slot in [0,1] or not spell in [0,1] or not start.is_finite() or not end.is_finite(): return
	if start.length() > 48 or end.length() > 85 or start.distance_to(end) > 60: return
	arena.draw_cast(slot, spell, start, end)

@rpc("any_peer","call_remote","reliable",0)
func farewell(ticket: int) -> void:
	if wire != null and net.get_remote_sender_id() == partner and (ticket == epoch or state == "negotiating"):
		_quit_to_menu.call_deferred("Напарник вышел. Можно создать новую комнату.")

func _peer_down(id: int) -> void:
	if host_side and partner == id: _quit_to_menu.call_deferred("Напарник отключился. Комната закрыта.")

func _server_down() -> void:
	if not host_side and wire != null: _quit_to_menu.call_deferred("Ведущий отключился. Можно подключиться снова.")

func _failed() -> void:
	if state in ["connecting", "negotiating"]: _quit_to_menu.call_deferred("Не удалось подключиться. Проверь IPv4 и общую сеть.")

func _quit_to_menu(message: String) -> void:
	if state in ["idle","menu"]: return
	_stop_transport(false)
	_drop_arena()
	state = "menu"; _refresh(); _msg(message)

func _stop_transport(say_bye: bool) -> void:
	if wire != null:
		if say_bye and partner > 0 and net.get_peers().has(partner):
			farewell.rpc_id(partner, epoch)
			if wire.host != null: wire.host.flush()
		wire.close()
		net.multiplayer_peer = OfflineMultiplayerPeer.new()
	wire = null; partner = 0; timeout_at = 0; epoch = 0; host_side = false

func _exit_tree() -> void:
	if net != null:
		_stop_transport(true)
		get_tree().set_multiplayer(null, get_path())
