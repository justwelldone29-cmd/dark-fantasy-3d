extends Node3D


const Ribbons = preload("res://scripts/SpellRibbons.gd")
const Aura = preload("res://shaders/palm.gdshader")
const Front = preload("res://shaders/fire_front.gdshader")
const Plume = preload("res://shaders/spell_stream.gdshader")
const SignatureFire = preload("res://scripts/SignatureFire.gd")
const MasterBeam = preload("res://scripts/MasterBeam.gd")
const Permafrost = preload("res://scripts/Permafrost.gd")
const LIMIT: = 176
const SMOKE: = 46
var field: = MultiMesh.new()
var smoke: = MultiMesh.new()
var slots: Array[Dictionary] = []
var haze: Array[Dictionary] = []
var cursor: = 0
var haze_cursor: = 0
var strokes: = Ribbons.new()
var fire_signatures: = SignatureFire.new()
var master_beam: = MasterBeam.new()
var ice_focus: = MeshInstance3D.new()
var signature: = ""
var palms: Array[MeshInstance3D] = []
var shells: Array[MeshInstance3D] = []
var impacts: Array[Dictionary] = []
var wave_index: = 0
var light: = OmniLight3D.new()
var flash_left: = 0.0
var time: = 0.0
var stream_core: MeshInstance3D
var visual_end: Vector3
var plume_start: Vector3
var plume_eye: Vector3
var plume_look: Vector3
var plume_phase: float = 0.0
var channelling: = false
var freezing: = false
var charging: = false
var hue: = Color.WHITE
var school: = ""
var twin: = false
var last_hand: = Vector3.ZERO
var last_off: = Vector3.ZERO
var strength: = 0.0
var stream_end: = Vector3.ZERO
var sounds: Array[AudioStreamPlayer3D] = []
var voice_cursor: = 0
const TEX = preload("res://art/combat/mist.png")
const AUDIO: = {
	"fire": preload("res://art/combat/fire.ogg"), "frost": preload("res://art/combat/frost.ogg"), 
	"shock": preload("res://art/combat/shock.ogg"), "hit": preload("res://art/combat/hit.ogg"), 
}

func _batch(mesh: MultiMesh, limit: int, ash: bool) -> void :
	var particles: = MultiMeshInstance3D.new()
	var mote_mesh: = QuadMesh.new()
	mote_mesh.size = Vector2(1.0, 1.0)
	var mat: = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = TEX
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX if ash else BaseMaterial3D.BLEND_MODE_ADD
	mat.disable_receive_shadows = true
	mote_mesh.material = mat
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = mote_mesh
	mesh.instance_count = limit
	particles.multimesh = mesh
	particles.custom_aabb = AABB(Vector3(-110, -20, -130), Vector3(220, 120, 240))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)
	for i in limit:
		(haze if ash else slots).append({})
		mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))

func _surface(mesh: Mesh, shader: Shader) -> MeshInstance3D:
	var node: = MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat: = ShaderMaterial.new()
	mat.shader = shader
	node.material_override = mat
	node.hide()
	add_child(node)
	return node

func _ready() -> void :
	_batch(smoke, SMOKE, true)
	_batch(field, LIMIT, false)
	add_child(strokes)
	add_child(fire_signatures)
	add_child(master_beam)
	ice_focus.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ice_focus)
	ice_focus.hide()
	var sheet: = QuadMesh.new()
	stream_core = _surface(_plume_mesh(), Plume)
	# Conservative local bounds for the shader-driven cross-section. The
	# axial bound is still [0,1] and world surfaces occlude the sheets.
	stream_core.custom_aabb = AABB(Vector3(-1.25, 0, -1.25), Vector3(2.5, 1.0, 2.5))
	# Follow the live viewmodel palm after its visual animation has run.
	process_priority = 12
	var shell: = CylinderMesh.new()
	shell.top_radius = 1.0
	shell.bottom_radius = 1.0
	shell.radial_segments = 42
	shell.rings = 6
	shell.height = 1.0
	shell.cap_bottom = false
	shell.cap_top = false
	for i in 2:
		palms.append(_surface(sheet, Aura))
		shells.append(_surface(shell, Front))
		impacts.append({})
	light.omni_range = 4.5
	light.light_energy = 0
	add_child(light)



	if DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy":
		for i in 7:
			var voice: = AudioStreamPlayer3D.new()
			voice.max_distance = 38
			add_child(voice)
			sounds.append(voice)

func sound(path: String, at: Vector3, pitch: float = 1.0, level: = 0.0) -> void :
	var clip: = path.get_file().get_basename()
	if sounds.is_empty() or not AUDIO.has(clip): return
	var voice: = sounds[voice_cursor % sounds.size()]
	voice_cursor += 1
	voice.global_position = at
	voice.stream = AUDIO[clip]
	voice.pitch_scale = pitch
	voice.volume_db = level + float({"hit": -8.5, "shock": -10.0, "frost": -4.0, "fire": -10.5}[clip])
	voice.play()

func prepare(element: String, colour: Color, dual: bool, spell_name: = "") -> void :
	stop()
	charging = true
	signature = spell_name
	if signature == "Icy Spear" and ice_focus.mesh == null: ice_focus.mesh = Permafrost.mesh()
	strokes.master = signature == "Lightning Storm"
	school = element
	hue = colour
	twin = dual
	for palm in palms:
		var mat: = palm.material_override as ShaderMaterial
		mat.set_shader_parameter("tint", colour)
		mat.set_shader_parameter("element", ["fire", "frost", "shock"].find(element))

func stop() -> void :
	charging = false
	channelling = false
	strokes.electric = false
	strokes.charging = false
	strokes.master = false
	master_beam.hide()
	ice_focus.hide()
	signature = ""
	last_hand = Vector3.ZERO
	last_off = Vector3.ZERO
	strength = 0
	for palm in palms: palm.hide()
	if stream_core != null: stream_core.hide()
	plume_phase = 0.0

func clear() -> void :
	stop()
	strokes.reset()
	fire_signatures.clear()
	for node in shells: node.hide()
	for voice in sounds: voice.stop()
	for bank in 2:
		var data: = slots if bank == 0 else haze
		for i in data.size():
			if data[i].is_empty(): continue
			var layer: = field if bank == 0 else smoke
			layer.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			data[i] = {}
	flash_left = 0
	light.light_energy = 0

func _corona(node: MeshInstance3D, pos: Vector3, last: Vector3) -> void :
	node.global_position = pos
	var size: = (0.2 + 0.29 * strength) * (1.13 if twin else 1.0)
	node.scale = Vector3.ONE * size * (1.0 + 0.054 * sin(time * 31.0))
	var mat: = node.material_override as ShaderMaterial
	mat.set_shader_parameter("phase", time)
	mat.set_shader_parameter("gain", 0.5 + 0.47 * strength)
	node.show()
	if last != Vector3.ZERO and pos.distance_squared_to(last) < 0.24 and not channelling:
		strokes.add(last, pos, Color(hue.lightened(0.19), 0.73), 0.016 + 0.015 * strength, 1, 0.1, 0.0)
		if pos.distance_squared_to(last) > 0.002:
			mote(last, Vector3.UP * 0.43, hue, 0.17 * strength, 0.16)

func attach(right: Vector3, left: Vector3) -> void :
	if not charging and not channelling: return
	if channelling and school in ["fire", "frost"]:
		# The plume owns the bright launch now. The legacy floating corona
		# would repeatedly draw a flat orange ball over it during the hold.
		for palm in palms: palm.hide()
	else:
		_corona(palms[0], right, last_hand)
		if twin: _corona(palms[1], left, last_off)
	if signature == "Icy Spear" and strength > 0.16 and charging:
		var dir: = (right - left).normalized()
		if dir.length_squared() < 0.01: dir = Vector3.FORWARD
		var scale_i: = smoothstep(0.15, 0.94, strength)
		ice_focus.global_position = right.lerp(left, 0.3) + Vector3.UP * (0.11 + 0.09 * scale_i)
		ice_focus.quaternion = Quaternion(Vector3.UP, (dir + 0.17 * Vector3.UP).normalized())
		ice_focus.scale = Vector3(0.11, 0.66, 0.11) * maxf(0.08, scale_i)
		ice_focus.show()
	if signature == "Lightning Storm":
		master_beam.palm = right
		master_beam.other_palm = left
	last_hand = right
	last_off = left
	strokes.source = right
	strokes.support = left
	strokes.charging = charging and twin and school == "shock" and strength > 0.25
	if channelling and school in ["fire", "frost"]: plume_start = right

func release(at: Vector3, colour: Color, element: String, master: bool) -> void :

	stop()
	flash(at, colour, 3.8 if master else 2.4)
	for i in (12 if master else 7):
		var dir: = _spray().normalized()
		mote(at, dir * randf_range(1.0, 3.1), colour.lightened(0.46), randf_range(0.07, 0.2), 0.21, 4.0, 1.4)
		if element == "shock": strokes.add(at, at + 0.39 * dir, colour, 0.008, 3, 0.12, 0.08, true)

func flash(at: Vector3, colour: Color, strength: float = 2.0) -> void :
	if flash_left > 0.11 and light.light_energy > strength * 1.35: return
	light.global_position = at
	light.light_color = colour
	light.light_energy = strength
	flash_left = 0.19

func mote(at: Vector3, speed: Vector3, colour: Color, size: float, ttl: float, drag: = 4.0, lift: = 0.0) -> void :
	slots[cursor] = {"p": to_local(at), "v": speed, "c": colour, "s": size, "left": ttl, "ttl": ttl, "drag": drag, "lift": lift}
	cursor = (cursor + 1) % LIMIT

func vapor(at: Vector3, speed: Vector3, colour: Color, size: float, ttl: float, lift: = 0.5) -> void :
	haze[haze_cursor] = {"p": to_local(at), "v": speed, "c": colour, "s": size, "left": ttl, "ttl": ttl, "drag": 2.5, "lift": lift}
	haze_cursor = (haze_cursor + 1) % SMOKE

func _spray(vertical: = 1.0) -> Vector3:
	return Vector3(randf_range(-1, 1), randf_range( - vertical, vertical), randf_range(-1, 1))

func prime(at: Vector3, colour: Color, element: String, power: float) -> void :
	for i in 3:
		var t: = time * 10.0 + 2.09 * i
		var q: = Vector3(sin(t), cos(t), sin(t * 1.27))
		mote(at + q * (0.2 - 0.08 * power), - q * 0.81 + Vector3.UP * 0.15, colour.lightened(power * 0.27), 0.06 + power * 0.11, 0.18, 3.0, 0.46)
	if element == "shock":
		strokes.add(at, at + _spray() * (0.13 + 0.14 * power), colour, 0.007, 4, 0.083, 0.061, true)
	elif element == "frost" and randf() < power:
		vapor(at, _spray() * 0.5, Color(0.54, 0.77, 0.94, 0.46), 0.22, 0.33, - 0.4)
	flash(at, colour, 0.39 + power * 1.06)

func burst(at: Vector3, colour: Color, radius: float, element: String) -> void :
	flash(at, colour, clampf(radius * 1.3, 1.05, 4.6))
	var power: = sqrt(radius)
	for i in mini(32, 7 + int(radius * 4)):
		var direction: = (_spray() + Vector3.UP * 0.24).normalized()
		mote(at, direction * randf_range(1.4, 6.0) * power, colour.lightened(randf() * 0.65), 
			randf_range(0.1, 0.39) * power, randf_range(0.19, 0.62), 3.7, 1.9 if element == "fire" else -2.0)
		if i < 4 and element == "shock":
			strokes.add(at, at + direction * power * 0.6, colour, 0.011, 4, 0.157, 0.093, true)

func impact(at: Vector3, colour: Color, element: String, radius: float, direction: Vector3) -> void :
	burst(at, colour, radius, element)
	if element == "fire":
		var wide: = radius > 1.0


		if wide:
			var wave: = shells[wave_index]
			var material: = wave.material_override as ShaderMaterial
			material.set_shader_parameter("age", 0.0)
			material.set_shader_parameter("seed", randf() * 42.0)
			material.set_shader_parameter("span", maxf(9.0, radius * 7.3))
			wave.global_position = at
			wave.show()
			impacts[wave_index] = {"age": 0.0, "duration": 0.84 if radius > 6.0 else 0.61, "radius": radius, "at": at}
			wave_index = (wave_index + 1) % shells.size()
		else:
			for i in 8:
				var jet: = (_spray(0.75) - direction * 0.61 + Vector3.UP * 0.55).normalized()
				mote(at, jet * randf_range(1.4, 3.6), Color(1.0, 0.56, 0.13), 0.48, 0.31, 4.0, 2.0)
				vapor(at + jet * 0.09, jet * 1.24, Color(0.82, 0.21, 0.03, 0.61), 0.47, 0.43, 2.35)
		var count: = 34 if wide else 9
		for i in count:
			var angle: = TAU * float(i) / count
			var radial: = Vector3(cos(angle), 0, sin(angle))
			var origin: = at + radial * (0.42 if wide else 0.05)
			var velocity: = radial * sqrt(radius) * randf_range(3.0, 7.0) + Vector3.UP * randf_range(0.8, 3.9)
			mote(origin, velocity, colour.lerp(Color(1, 0.83, 0.44), randf()), 0.41 * sqrt(radius), randf_range(0.39, 0.75), 2.6, 2.4)
			if i % 2 == 0:
				vapor(origin + radial * sqrt(radius) * 0.48, velocity * 0.52, Color(0.44, 0.19, 0.087, 0.33), 0.75 * sqrt(radius), 0.71, 1.8)
			if not wide and i % 3 == 0: strokes.add(origin, origin + 0.064 * velocity, Color(1, 0.68, 0.26, 0.78), 0.012, 1, 0.16, 0.0)
	elif element == "frost":
		for i in 10:
			var drift: = _spray(0.75) - direction * 0.49
			strokes.add(at, at + drift * randf_range(0.28, 0.92), Color(0.61, 0.91, 1), 0.027, 1, 0.24, 0.0)
			vapor(at, drift * 1.6, Color(0.52, 0.81, 0.94, 0.68), 0.58, 0.62, -1.05)

# Static packet billboards share a single batch. Each quad's COLOR.r
# is the deterministic particle index; no per-frame array rebuild.
static func _plume_mesh() -> ArrayMesh:
	const PACKETS := 34
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for id in PACKETS:
		st.set_color(Color(float(id) / float(PACKETS - 1), 0.0, 0.0, 1.0))
		for p in [Vector2(0,0), Vector2(1,0), Vector2(1,1), Vector2(0,0), Vector2(1,1), Vector2(0,1)]:
			st.set_uv(p)
			st.add_vertex(Vector3(p.x-.5, 0, p.y-.5))
	return st.commit()

func _plume_owner() -> Node3D:
	var host := get_parent() as Node3D
	if host == null or not host.has_method("_visual_hand"): return null
	return host

func _plume_live_contact() -> void:
	var host := _plume_owner()
	var camera := get_viewport().get_camera_3d()
	if camera == null or host == null or not host.player.first: return
	var aim_dir := -camera.global_basis.z
	if camera.global_position.distance_squared_to(plume_eye) < .000064 and aim_dir.dot(plume_look) > .999995: return
	plume_eye = camera.global_position
	plume_look = aim_dir
	var hand := 0 if self == host.left_fx else 1
	var index: int = host.left_spell if hand == 0 else host.active_spell
	var spell: Dictionary = host.spell_catalog[index]
	var reach: float = spell.reach
	# Read the same contact calculation at physics rate on a turning/moving
	# camera. This only feeds the renderer; no damage, timers, or mana calls.
	var contact: Dictionary = host._aim(reach, hand)
	visual_end = contact.point

func _process(dt: float) -> void:
	if not channelling or school not in ["fire", "frost"]: return
	var host := _plume_owner()
	var view := get_viewport().get_camera_3d()
	if view == null: return
	var hand := 0 if host and self == host.left_fx else 1
	if host and host.player.first: plume_start = host._visual_hand(hand)
	var delta := visual_end - plume_start
	var length_m := delta.length()
	if length_m < .055:
		stream_core.hide()
		return
	var dir := delta / length_m
	var side := dir.cross(view.global_position - plume_start)
	if side.length_squared() < .0001: side = dir.cross(view.global_basis.y)
	if side.length_squared() < .0001: side = dir.cross(view.global_basis.x)
	side = side.normalized()
	var up := side.cross(dir)
	stream_core.global_transform = Transform3D(Basis(side, dir * length_m, up), plume_start)
	var mat := stream_core.material_override as ShaderMaterial
	plume_phase = fposmod(plume_phase + dt, 150.0)
	mat.set_shader_parameter("phase", plume_phase)
	mat.set_shader_parameter("length_m", length_m)
	mat.set_shader_parameter("gain", 1.06 if freezing else 1.10)
	mat.set_shader_parameter("cold", freezing)
	mat.set_shader_parameter("seed", 7.31 if hand == 0 else 0.17)
	stream_core.show()

func stream(a: Vector3, b: Vector3, colour: Color, element: String, intensity: = 1.0) -> void :
	charging = false
	channelling = true
	strength = 0.84 if intensity > 1 else 0.58
	stream_end = b
	if element == "shock":
		strokes.electric = true
		strokes.charging = false
		strokes.joined = intensity > 1
		strokes.target = b
		strokes.source = a if last_hand == Vector3.ZERO else last_hand
		strokes.support = a if last_off == Vector3.ZERO else last_off
		if signature == "Lightning Storm":
			var view: = get_viewport().get_camera_3d()
			master_beam.contact = b
			master_beam.palm = strokes.source
			master_beam.other_palm = strokes.support
			if last_off == Vector3.ZERO and view: master_beam.other_palm = a - view.global_basis.x * 0.48
			master_beam.show()
			flash(a, Color(0.53, 0.71, 1.0), 2.28)
		else: flash(a, colour, intensity)
		mote(b, _spray(), colour.lightened(0.62), 0.38 * intensity, 0.13)
		return
	freezing = element == "frost"
	visual_end = b
	plume_start = a
	# The bounded plume owns the active air texture and sparks; no wide
	# multiplicative banks of sprites along the old straight center line.
	# Legacy endpoint hit reactions are deliberately left in PassMagic.
	flash(a, colour, 1.0 if freezing else 1.55)

func lightning(a: Vector3, b: Vector3, c: Color, intensity: float) -> void :
	var span: = minf(a.distance_to(b) * 0.056, 0.51)
	strokes.add(a, b, c, 0.028 * intensity, 12, 0.21, span, true)
	strokes.add(a, b, Color(c, 0.7), 0.01 * intensity, 11, 0.16, span * 1.32, true)
	for k in 3:
		var root: = a.lerp(b, randf_range(0.27, 0.78))
		var tail: = root.lerp(b, 0.4) + _spray() * (span + 0.21)
		strokes.add(root, tail, c, 0.012 * intensity, 5, 0.164, span * 0.48, true)
		mote(root, _spray() * 1.7, c.lightened(0.38), 0.19 * intensity, 0.12)

func arc(a: Vector3, b: Vector3, colour: Color, width: float, segments: = 6, ttl: = 0.1, jagged: = 0.24) -> void :
	strokes.add(a, b, colour, width, segments, ttl, jagged)

func _advance_batch(mesh: MultiMesh, data: Array[Dictionary], dt: float, ash: bool) -> void :
	for i in data.size():
		var p: = data[i]
		if p.is_empty(): continue
		p.left -= dt
		if p.left <= 0.0:
			mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			data[i] = {}
			continue
		p.p += p.v * dt
		p.v = p.v * exp( - p.drag * dt) + Vector3.UP * p.lift * dt
		var t: float = p.left / p.ttl
		var s: float = p.s * (1.6 - 0.78 * t) * (1.0 if ash else sqrt(t))
		var c: Color = p.c
		c.a *= smoothstep(0, 0.66, t) * (1.0 - smoothstep(0.9, 1.01, t))
		mesh.set_instance_color(i, c)
		mesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * s), p.p))

func update_battle_visuals(dt: float) -> void :
	time += dt
	if channelling and school in ["fire", "frost"]: _plume_live_contact()
	fire_signatures.update(dt, self)
	flash_left = maxf(0, flash_left - dt)
	light.light_energy = minf(light.light_energy, flash_left * 22.0)
	for i in shells.size():
		var wave: = shells[i]
		if not wave.visible: continue
		var p: = impacts[i]
		p.age += dt
		var t: float = p.age / p.duration
		if t >= 1:
			wave.hide()
			continue
		var extent: float = p.radius
		var radius: = extent * (0.056 + 0.944 * (1.0 - pow(1.0 - t, 2.4)))
		var height: = (0.48 + sqrt(extent) * 1.21) * (0.42 + 0.64 * sin(PI * t))
		wave.scale = Vector3(radius, height, radius)
		wave.global_position = p.at + Vector3.UP * (height * 0.19 - 0.17)
		(wave.material_override as ShaderMaterial).set_shader_parameter("age", t)
	_advance_batch(field, slots, dt, false)
	_advance_batch(smoke, haze, dt, true)
