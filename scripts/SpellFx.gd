extends Node3D
## Bounded FX pools for the Compatibility renderer. No screen reads, collision
## particles, dynamic shadows or per-enemy lights. Smoke and light are separate
## draws, so blasts have silhouettes even against white snow.
const LIMIT := 176
const SMOKE := 46
const LINKS := 48
const RIPPLE := 4
var field := MultiMesh.new()
var smoke := MultiMesh.new()
var slots: Array[Dictionary] = []
var haze: Array[Dictionary] = []
var cursor := 0
var haze_cursor := 0
var links: Array[MeshInstance3D] = []
var expiry := PackedFloat32Array()
var link_cursor := 0
var ripples: Array[MeshInstance3D] = []
var pulse: Array[Dictionary] = []
var ring_cursor := 0
var light := OmniLight3D.new()
var flash_left := 0.0
var time := 0.0
var stream_core := MeshInstance3D.new()
var core_life := 0.0
var core_strength := 0.0
var sounds: Array[AudioStreamPlayer3D] = []
var voice_cursor := 0
const TEX = preload("res://art/combat/mist.png")
const AUDIO := {
	"fire":preload("res://art/combat/fire.ogg"), "frost":preload("res://art/combat/frost.ogg"),
	"shock":preload("res://art/combat/shock.ogg"), "hit":preload("res://art/combat/hit.ogg"),
}

func _batch(mesh: MultiMesh, limit: int, ash: bool) -> void:
	var particles := MultiMeshInstance3D.new()
	var mote_mesh := QuadMesh.new()
	mote_mesh.size = Vector2(1.0,1.0)
	var mat := StandardMaterial3D.new()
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
	particles.custom_aabb = AABB(Vector3(-110,-20,-130), Vector3(220,120,240))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)
	for i in limit:
		(haze if ash else slots).append({})
		mesh.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ZERO),Vector3.ZERO))

func _ready() -> void:
	_batch(smoke,SMOKE,true)
	_batch(field,LIMIT,false)
	var plume := CylinderMesh.new()
	plume.height = 1.0
	plume.top_radius = .85
	plume.bottom_radius = .11
	plume.radial_segments = 12
	plume.rings = 4
	plume.cap_top = false
	plume.cap_bottom = false
	stream_core.mesh = plume
	var shimmer := ShaderMaterial.new()
	shimmer.shader = preload("res://shaders/spell_stream.gdshader")
	stream_core.material_override = shimmer
	stream_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(stream_core)
	stream_core.hide()
	var tube := CylinderMesh.new()
	tube.radial_segments = 5
	tube.rings = 1
	tube.top_radius = .38
	tube.bottom_radius = 1.0
	tube.height = 1.0
	for i in LINKS:
		var link := MeshInstance3D.new()
		link.mesh = tube
		link.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		link.material_override = m
		link.hide()
		add_child(link)
		links.append(link)
		expiry.append(0)
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = .94
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 40
	ring_mesh.ring_segments = 5
	for i in RIPPLE:
		var ring := MeshInstance3D.new()
		ring.mesh = ring_mesh
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring.material_override = mat
		add_child(ring)
		ring.hide()
		ripples.append(ring)
		pulse.append({})
	light.omni_range = 4.5
	light.light_energy = 0
	add_child(light)
	if DisplayServer.get_name() != "headless":
		for i in 6:
			var voice := AudioStreamPlayer3D.new()
			voice.max_distance = 38
			add_child(voice)
			sounds.append(voice)

func sound(path: String, at: Vector3, pitch: float = 1.0) -> void:
	var clip := path.get_file().get_basename()
	if sounds.is_empty() or not AUDIO.has(clip): return
	var voice := sounds[voice_cursor % sounds.size()]
	voice_cursor += 1
	voice.global_position = at
	voice.stream = AUDIO[clip]
	voice.pitch_scale = pitch
	voice.volume_db = -11.0 if clip=="hit" else (-21.0 if clip=="shock" else -16.0)
	voice.play()

func flash(at: Vector3, colour: Color, strength: float = 2.0) -> void:
	if flash_left>.11 and light.light_energy>strength*1.35: return
	light.global_position = at
	light.light_color = colour
	light.light_energy = strength
	flash_left = .19

func mote(at: Vector3, speed: Vector3, colour: Color, size: float, ttl: float, drag := 4.0, lift := 0.0) -> void:
	slots[cursor] = {"p":to_local(at),"v":speed,"c":colour,"s":size,"left":ttl,"ttl":ttl,"drag":drag,"lift":lift}
	cursor = (cursor+1)%LIMIT

func vapor(at: Vector3, speed: Vector3, colour: Color, size: float, ttl: float, lift := 0.5) -> void:
	haze[haze_cursor] = {"p":to_local(at),"v":speed,"c":colour,"s":size,"left":ttl,"ttl":ttl,"drag":2.5,"lift":lift}
	haze_cursor = (haze_cursor+1)%SMOKE

func _spray(vertical := 1.0) -> Vector3:
	return Vector3(randf_range(-1,1),randf_range(-vertical,vertical),randf_range(-1,1))

func prime(at: Vector3, colour: Color, element: String, power: float) -> void:
	for i in 3:
		var q := _spray()
		mote(at+q*(.20-power*.12),-q*.45+Vector3.UP*.15,colour.lerp(Color.WHITE,power*.46),.08+power*.22,.15,3.8,.65)
	if element=="shock":
		arc(at+_spray()*.07,at+_spray()*(.13+.16*power),colour,.007,3,.073)
	elif element=="frost" and randf()<power:
		vapor(at,_spray()*.5,Color(.64,.82,.86,.46),.23,.32,-.4)
	flash(at,colour,.25+power*.66)

func burst(at: Vector3, colour: Color, radius: float, element: String) -> void:
	flash(at,colour,clampf(radius,1.05,3.8))
	for i in mini(32, 7+int(radius*4)):
		var direction := (_spray()+Vector3.UP*.24).normalized()
		mote(at, direction*randf_range(1.4,6.0)*sqrt(radius),colour.lerp(Color.WHITE,randf()*.65),
			randf_range(.07,.34)*sqrt(radius),randf_range(.18,.58),3.7,1.9 if element=="fire" else -2.0)

func impact(at: Vector3, colour: Color, element: String, radius: float, direction: Vector3) -> void:
	burst(at,colour,radius,element)
	if element=="fire":
		var wide := radius > 1.0
		if wide:
			var ring := ripples[ring_cursor]
			ring.global_position = at+Vector3.UP*.18
			(ring.material_override as StandardMaterial3D).albedo_color = Color(1,.58,.23,.70)
			ring.show()
			pulse[ring_cursor] = {"age":0.0,"life":.47 if radius<6 else .69,"size":radius,"at":at}
			ring_cursor = (ring_cursor+1)%RIPPLE
		for i in (27 if wide else 5):
			var angle := TAU*float(i)/(27.0 if wide else 5.0)
			var radial := Vector3(cos(angle),0,sin(angle))
			var origin := at+radial*(.1 if wide else .03)
			mote(origin,radial*sqrt(radius)*randf_range(2.4,5.1)+Vector3.UP*randf_range(.7,3.4),
				colour.lerp(Color(.99,.88,.57),randf()),.28*sqrt(radius),randf_range(.38,.64),2.6,2.4)
			vapor(origin,radial*sqrt(radius)*2.1+Vector3.UP*randf_range(.5,2.1),
				Color(.14,.099,.085,.68),.85*sqrt(radius),.88,1.2)
	elif element=="frost":
		for i in 7:
			var drift := _spray(.75)-direction*.49
			arc(at,at+drift*randf_range(.24,.67),Color(.74,.96,1),.027,1,.19)
			vapor(at,drift*1.6,Color(.66,.88,.96,.62),.44,.52,-1.05)
	else:
		for i in 4: arc(at,at+_spray()*.51,colour.lightened(.48),.013,3,.11)

func stream(a: Vector3, b: Vector3, colour: Color, element: String, intensity := 1.0) -> void:
	if element == "shock":
		lightning(a,b,colour,intensity)
		if intensity > 1.0: flash(a,colour,1.6)
		return
	var dir := (b-a).normalized()
	var length := a.distance_to(b)
	var icy := element=="frost"
	if length>.12:
		var period := (stream_core.material_override as ShaderMaterial)
		period.set_shader_parameter("hot",colour)
		period.set_shader_parameter("pale",Color(.87,.99,1) if icy else Color(1,.82,.39))
		period.set_shader_parameter("noise_rate",17.0 if icy else 29.0)
		var facing := Basis(Quaternion(Vector3.UP,dir))
		var density := minf(length*.43,.48 if icy else .64)
		stream_core.global_transform = Transform3D(facing.scaled_local(Vector3(density,length,density)),(a+b)*.5)
		core_strength = .26 if icy else .58
		core_life = .138
		stream_core.show()
	for i in (11 if icy else 16):
		var t := (float(i)+randf())/(11.0 if icy else 16.0)
		var offset := _spray(.7)
		var origin := a+dir*length*t+offset*t*(.28 if icy else .56)
		var tone := colour.lerp(Color(.87,.98,1) if icy else Color(1,.84,.44),randf()*(.47 if icy else .76))
		mote(origin,dir*randf_range(1.6,6.2)+offset*.93,tone,.14+t*(.42 if icy else .69),
			randf_range(.15,.26),5.0,-.8 if icy else 2.6)
		if i%3==0:
			vapor(origin,dir*1.45+offset*.57,
				Color(.66,.83,.88,.54) if icy else Color(.22,.14,.12,.43),
				.19+t*.64,.43,-.5 if icy else 1.25)
		if icy and i%3==0: arc(origin,origin+dir*.27+offset*.08,Color(.73,.93,.97),.009,1,.11)
	flash(a,colour,1.0 if icy else 1.55)

func lightning(a: Vector3, b: Vector3, c: Color, intensity: float) -> void:
	var span := minf(a.distance_to(b)*.073,.82)
	arc(a,b,Color(.21,.11,.69,.65),.058*intensity,8,.098,span)
	arc(a,b,c.lightened(.66),.018*intensity,9,.087,span*.53)
	for k in (3 if intensity>1.3 else 2):
		var root := a.lerp(b,randf_range(.27,.78))
		var tail := root.lerp(b,.40)+_spray()*(span+.21)
		arc(root,tail,c,.0105*intensity,4,.075,span*.48)
		mote(root,_spray()*1.7,c.lightened(.38),.19*intensity,.12)

func arc(a: Vector3, b: Vector3, colour: Color, width: float, segments := 6, ttl := .10, jagged := .24) -> void:
	var last := a
	var count := mini(segments,maxi(1,ceili(a.distance_to(b)*4.0)))
	for i in range(1,count+1):
		var t := float(i)/float(count)
		var next := a.lerp(b,t)
		if i<count: next += _spray()*jagged*sin(t*PI)
		var node := links[link_cursor]
		var direction := next-last
		if direction.length_squared() < .0001: continue
		var vertical := direction.normalized()
		var right := vertical.cross(Vector3.FORWARD if absf(vertical.z)<.95 else Vector3.RIGHT).normalized()
		var basis := Basis(right,vertical,right.cross(vertical)).scaled_local(Vector3(width,direction.length(),width))
		node.global_transform = Transform3D(basis,(last+next)*.5)
		(node.material_override as StandardMaterial3D).albedo_color = colour
		node.show()
		expiry[link_cursor] = time+ttl
		link_cursor = (link_cursor+1)%LINKS
		last = next

func _advance_batch(mesh: MultiMesh, data: Array[Dictionary], dt: float, ash: bool) -> void:
	for i in data.size():
		var p := data[i]
		if p.is_empty(): continue
		p.left -= dt
		if p.left <= 0.0:
			mesh.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ZERO),Vector3.ZERO))
			data[i] = {}
			continue
		p.p += p.v*dt
		p.v = p.v*exp(-p.drag*dt)+Vector3.UP*p.lift*dt
		var t: float = p.left/p.ttl
		var s: float = p.s*(1.60-.78*t)*(1.0 if ash else sqrt(t))
		var c: Color = p.c
		c.a *= smoothstep(0,.66,t)*(1.0-smoothstep(.90,1.01,t))
		mesh.set_instance_color(i,c)
		mesh.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ONE*s),p.p))

func update_battle_visuals(dt: float) -> void:
	time += dt
	if stream_core.visible:
		core_life -= dt
		if core_life<=0.0: stream_core.hide()
		else:
			var mat := stream_core.material_override as ShaderMaterial
			mat.set_shader_parameter("visual_time",time)
			mat.set_shader_parameter("opacity",core_strength*clampf(core_life/.06,0.0,1.0))
	flash_left = maxf(0,flash_left-dt)
	light.light_energy = minf(light.light_energy,flash_left*15.0)
	for i in LINKS:
		if links[i].visible and expiry[i]<time: links[i].hide()
	for i in RIPPLE:
		var ring := ripples[i]
		if not ring.visible: continue
		var p := pulse[i]
		p.age += dt
		var t: float = p.age/p.life
		if t>=1:
			ring.hide()
			continue
		var k: float = p.size*lerpf(.10,1.2,ease(t,.49))
		ring.scale = Vector3(k,.25+sin(PI*t)*1.6,k)
		(ring.material_override as StandardMaterial3D).albedo_color.a = .71*(1.0-t)
	_advance_batch(field,slots,dt,false)
	_advance_batch(smoke,haze,dt,true)
