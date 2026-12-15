extends Node3D
# One shared particle draw, 24 reusable ribbon segments, one unshadowed light.
const LIMIT := 160
const LINKS := 24
var field := MultiMesh.new()
var slots: Array[Dictionary] = []
var cursor := 0
var links: Array[MeshInstance3D] = []
var expiry := PackedFloat32Array()
var link_cursor := 0
var light := OmniLight3D.new()
var flash_left := 0.0
var time := 0.0
var sounds: Array[AudioStreamPlayer3D] = []
var voice_cursor := 0

func _ready() -> void:
	var particles := MultiMeshInstance3D.new()
	var mote := QuadMesh.new()
	mote.size = Vector2(1.6,1.6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = preload("res://art/combat/mist.png")
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mote.material = mat
	field.transform_format = MultiMesh.TRANSFORM_3D
	field.use_colors = true
	field.mesh = mote
	field.instance_count = LIMIT
	particles.multimesh = field
	particles.custom_aabb = AABB(Vector3(-110,-20,-130), Vector3(220,120,240))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)
	for i in LIMIT:
		slots.append({})
		field.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	var tube := CylinderMesh.new()
	tube.radial_segments = 5
	tube.rings = 1
	tube.top_radius = .65
	tube.bottom_radius = 1.0
	tube.height = 1.0
	for i in LINKS:
		var link := MeshInstance3D.new()
		link.mesh = tube
		link.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		link.material_override = m
		link.hide()
		add_child(link)
		links.append(link)
		expiry.append(0)
	light.omni_range = 4.5
	light.light_energy = 0
	add_child(light)
	if DisplayServer.get_name() != "headless":
		for i in 4:
			var voice := AudioStreamPlayer3D.new()
			voice.max_distance = 36
			voice.volume_db = -15
			add_child(voice)
			sounds.append(voice)

func sound(path: String, at: Vector3, pitch: float = 1.0) -> void:
	if sounds.is_empty() or not ResourceLoader.exists(path): return
	var voice := sounds[voice_cursor % sounds.size()]
	voice_cursor += 1
	voice.global_position = at
	voice.stream = load(path) as AudioStream
	voice.pitch_scale = pitch
	voice.play()

func flash(at: Vector3, colour: Color, strength: float = 2.0) -> void:
	light.global_position = at
	light.light_color = colour
	light.light_energy = strength
	flash_left = .22

func mote(at: Vector3, speed: Vector3, colour: Color, size: float, ttl: float, drag := 4.0, lift := 0.0) -> void:
	slots[cursor] = {"p":to_local(at),"v":speed,"c":colour,"s":size,"left":ttl,"ttl":ttl,"drag":drag,"lift":lift}
	cursor = (cursor+1)%LIMIT

func burst(at: Vector3, colour: Color, radius: float, element: String) -> void:
	flash(at,colour,clampf(radius,1.3,4.0))
	for i in mini(32, 8+int(radius*4)):
		var direction := Vector3(randf_range(-1,1),randf_range(-.3,1),randf_range(-1,1)).normalized()
		mote(at, direction*randf_range(1.0,4.4)*sqrt(radius), colour.lerp(Color.WHITE,randf()*.65),
			randf_range(.09,.24)*sqrt(radius), randf_range(.18,.67), 3.2, 1.4 if element=="fire" else -2.0)

func stream(a: Vector3, b: Vector3, colour: Color, element: String, intensity := 1.0) -> void:
	if element == "shock":
		arc(a,b,colour,.025*intensity)
		if intensity > 1.0: arc(a,b,Color(.86,.95,1),.012*intensity)
		return
	var dir := (b-a).normalized()
	var length := a.distance_to(b)
	for i in 9:
		var offset := Vector3(randf_range(-1,1),randf_range(-1,1),randf_range(-1,1))
		var t := randf()
		var tone := colour.lerp(Color(1,.83,.47) if element=="fire" else Color.WHITE,randf()*.72)
		mote(a+dir*length*t+offset*t*.48, dir*randf_range(3,8)+offset*1.6,
			tone, (.10+t*.48)*intensity, randf_range(.13,.31), 7.0, 3.0 if element=="fire" else -.5)
	flash(a,colour,1.3)

func arc(a: Vector3, b: Vector3, colour: Color, width: float) -> void:
	var last := a
	var count := clampi(ceili(a.distance_to(b)*.6),3,8)
	for i in range(1,count+1):
		var next := a.lerp(b,float(i)/float(count))
		if i<count: next += Vector3(randf_range(-1,1),randf_range(-1,1),randf_range(-1,1))*.32
		var node := links[link_cursor]
		var direction := next-last
		if direction.length_squared() < .0001: continue
		var vertical := direction.normalized()
		var right := vertical.cross(Vector3.FORWARD if absf(vertical.z)<.95 else Vector3.RIGHT).normalized()
		var basis := Basis(right,vertical,right.cross(vertical)).scaled_local(Vector3(width,direction.length(),width))
		node.global_transform = Transform3D(basis,(last+next)*.5)
		(node.material_override as StandardMaterial3D).albedo_color = colour
		node.show()
		expiry[link_cursor] = time+.095
		link_cursor = (link_cursor+1)%LINKS
		last = next

func _process(dt: float) -> void:
	time += dt
	flash_left = maxf(0,flash_left-dt)
	light.light_energy = minf(light.light_energy,flash_left*15.0)
	for i in LINKS:
		if links[i].visible and expiry[i]<time: links[i].hide()
	for i in LIMIT:
		var p := slots[i]
		if p.is_empty(): continue
		p.left -= dt
		if p.left <= 0:
			field.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ZERO),Vector3.ZERO))
			slots[i] = {}
			continue
		p.p += p.v*dt
		p.v = p.v*exp(-p.drag*dt)+Vector3.UP*p.lift*dt
		var t: float = p.left/p.ttl
		var s: float = p.s*(1.28-.54*t)*sqrt(t)
		var c: Color = p.c
		c.a = t*.76
		field.set_instance_color(i,c)
		field.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ONE*s),p.p))
