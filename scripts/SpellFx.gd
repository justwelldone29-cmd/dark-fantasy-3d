extends Node3D
## Bounded mobile effects: two MultiMesh particle layers, one batched ribbon
## draw, two live hand coronas, a plume and two short-lived blast shells.
const Ribbons = preload("res://scripts/SpellRibbons.gd")
const Aura = preload("res://shaders/palm.gdshader")
const Front = preload("res://shaders/fire_front.gdshader")
const Plume = preload("res://shaders/spell_stream.gdshader")
const SignatureFire = preload("res://scripts/SignatureFire.gd")
const MasterBeam = preload("res://scripts/MasterBeam.gd")
const Permafrost = preload("res://scripts/Permafrost.gd")
const LIMIT := 176
const SMOKE := 46
var field := MultiMesh.new()
var smoke := MultiMesh.new()
var slots: Array[Dictionary] = []
var haze: Array[Dictionary] = []
var cursor := 0
var haze_cursor := 0
var strokes := Ribbons.new()
var fire_signatures := SignatureFire.new()
var master_beam := MasterBeam.new()
var ice_focus := MeshInstance3D.new()
var signature := ""
var palms: Array[MeshInstance3D] = []
var shells: Array[MeshInstance3D] = []
var impacts: Array[Dictionary] = []
var wave_index := 0
var light := OmniLight3D.new()
var flash_left := 0.0
var time := 0.0
var stream_core: MeshInstance3D
var channelling := false
var freezing := false
var charging := false
var hue := Color.WHITE
var school := ""
var twin := false
var last_hand := Vector3.ZERO
var last_off := Vector3.ZERO
var strength := 0.0
var stream_end := Vector3.ZERO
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

func _surface(mesh: Mesh,shader: Shader) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = shader
	node.material_override = mat
	node.hide()
	add_child(node)
	return node

func _ready() -> void:
	_batch(smoke,SMOKE,true)
	_batch(field,LIMIT,false)
	add_child(strokes)
	add_child(fire_signatures)
	add_child(master_beam)
	ice_focus.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ice_focus)
	ice_focus.hide()
	var sheet := QuadMesh.new()
	var jet := QuadMesh.new()
	jet.subdivide_depth = 18
	jet.subdivide_width = 3
	stream_core = _surface(jet,Plume)
	var shell := CylinderMesh.new()
	shell.top_radius = 1.0
	shell.bottom_radius = 1.0
	shell.radial_segments = 42
	shell.rings = 6
	shell.height = 1.0
	shell.cap_bottom = false
	shell.cap_top = false
	for i in 2:
		palms.append(_surface(sheet,Aura))
		shells.append(_surface(shell,Front))
		impacts.append({})
	light.omni_range = 4.5
	light.light_energy = 0
	add_child(light)
	if DisplayServer.get_name() != "headless":
		for i in 7:
			var voice := AudioStreamPlayer3D.new()
			voice.max_distance = 38
			add_child(voice)
			sounds.append(voice)

func sound(path: String, at: Vector3, pitch: float = 1.0, level := 0.0) -> void:
	var clip := path.get_file().get_basename()
	if sounds.is_empty() or not AUDIO.has(clip): return
	var voice := sounds[voice_cursor % sounds.size()]
	voice_cursor += 1
	voice.global_position = at
	voice.stream = AUDIO[clip]
	voice.pitch_scale = pitch
	voice.volume_db = level+float({"hit":-8.5,"shock":-10.0,"frost":-4.0,"fire":-10.5}[clip])
	voice.play()

func prepare(element: String, colour: Color, dual: bool, spell_name := "") -> void:
	stop()
	charging = true
	signature = spell_name
	if signature=="Icy Spear" and ice_focus.mesh==null: ice_focus.mesh=Permafrost.mesh()
	strokes.master = signature=="Lightning Storm"
	school = element
	hue = colour
	twin = dual
	for palm in palms:
		var mat := palm.material_override as ShaderMaterial
		mat.set_shader_parameter("tint",colour)
		mat.set_shader_parameter("element",["fire","frost","shock"].find(element))

func stop() -> void:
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

func clear() -> void:
	stop()
	strokes.reset()
	fire_signatures.clear()
	for node in shells: node.hide()
	for voice in sounds: voice.stop()
	for bank in 2:
		var data := slots if bank==0 else haze
		for i in data.size():
			if data[i].is_empty(): continue
			var layer := field if bank==0 else smoke
			layer.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ZERO),Vector3.ZERO))
			data[i] = {}
	flash_left = 0
	light.light_energy = 0

func _corona(node: MeshInstance3D,pos: Vector3,last: Vector3) -> void:
	node.global_position = pos
	var size := (.20+.29*strength)*(1.13 if twin else 1.0)
	node.scale = Vector3.ONE*size*(1.+.054*sin(time*31.))
	var mat := node.material_override as ShaderMaterial
	mat.set_shader_parameter("phase",time)
	mat.set_shader_parameter("gain",.50+.47*strength)
	node.show()
	if last!=Vector3.ZERO and pos.distance_squared_to(last)<.24 and not channelling:
		strokes.add(last,pos,Color(hue.lightened(.19),.73),.016+.015*strength,1,.10,.0)
		if pos.distance_squared_to(last)>.002:
			mote(last,Vector3.UP*.43,hue,.17*strength,.16)

func attach(right: Vector3,left: Vector3) -> void:
	if not charging and not channelling: return
	_corona(palms[0],right,last_hand)
	if twin: _corona(palms[1],left,last_off)
	if signature=="Icy Spear" and strength>.16 and charging:
		var dir := (right-left).normalized()
		if dir.length_squared()<.01: dir = Vector3.FORWARD
		var scale_i := smoothstep(.15,.94,strength)
		ice_focus.global_position = right.lerp(left,.30)+Vector3.UP*(.11+.09*scale_i)
		ice_focus.quaternion = Quaternion(Vector3.UP,(dir+.17*Vector3.UP).normalized())
		ice_focus.scale = Vector3(.11,.66,.11)*maxf(.08,scale_i)
		ice_focus.show()
	if signature=="Lightning Storm":
		master_beam.palm = right
		master_beam.other_palm = left
	last_hand = right
	last_off = left
	strokes.source = right
	strokes.support = left
	strokes.charging = charging and twin and school=="shock" and strength>.25
	if channelling and school!="shock": _plume(right,stream_end)

func release(at: Vector3,colour: Color,element: String,master: bool) -> void:
	# Leave the travelling particles behind, never an old hand-locked effect.
	stop()
	flash(at,colour,3.8 if master else 2.4)
	for i in (12 if master else 7):
		var dir := _spray().normalized()
		mote(at,dir*randf_range(1.0,3.1),colour.lightened(.46),randf_range(.07,.20),.21,4.,1.4)
		if element=="shock": strokes.add(at,at+.39*dir,colour,.008,3,.12,.08,true)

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
		var t := time*10.+2.09*i
		var q := Vector3(sin(t),cos(t),sin(t*1.27))
		mote(at+q*(.20-.08*power),-q*.81+Vector3.UP*.15,colour.lightened(power*.27),.06+power*.11,.18,3.,.46)
	if element=="shock":
		strokes.add(at,at+_spray()*(.13+.14*power),colour,.007,4,.083,.061,true)
	elif element=="frost" and randf()<power:
		vapor(at,_spray()*.5,Color(.54,.77,.94,.46),.22,.33,-.4)
	flash(at,colour,.39+power*1.06)

func burst(at: Vector3, colour: Color, radius: float, element: String) -> void:
	flash(at,colour,clampf(radius*1.3,1.05,4.6))
	var power := sqrt(radius)
	for i in mini(32,7+int(radius*4)):
		var direction := (_spray()+Vector3.UP*.24).normalized()
		mote(at,direction*randf_range(1.4,6.)*power,colour.lightened(randf()*.65),
			randf_range(.10,.39)*power,randf_range(.19,.62),3.7,1.9 if element=="fire" else -2.)
		if i<4 and element=="shock":
			strokes.add(at,at+direction*power*.6,colour,.011,4,.157,.093,true)

func impact(at: Vector3, colour: Color, element: String, radius: float, direction: Vector3) -> void:
	burst(at,colour,radius,element)
	if element=="fire":
		var wide := radius>1.0
		# A direct bolt splashes against its contact. Reserve expanding
		# fire fronts for the spells which actually have an area radius.
		if wide:
			var wave := shells[wave_index]
			var material := wave.material_override as ShaderMaterial
			material.set_shader_parameter("age",0.)
			material.set_shader_parameter("seed",randf()*42.)
			material.set_shader_parameter("span",maxf(9.,radius*7.3))
			wave.global_position = at
			wave.show()
			impacts[wave_index] = {"age":0.0,"duration":.84 if radius>6. else .61,"radius":radius,"at":at}
			wave_index = (wave_index+1)%shells.size()
		else:
			for i in 8:
				var jet := (_spray(.75)-direction*.61+Vector3.UP*.55).normalized()
				mote(at,jet*randf_range(1.4,3.6),Color(1.,.56,.13),.48,.31,4.,2.)
				vapor(at+jet*.09,jet*1.24,Color(.82,.21,.03,.61),.47,.43,2.35)
		var count := 34 if wide else 9
		for i in count:
			var angle := TAU*float(i)/count
			var radial := Vector3(cos(angle),0,sin(angle))
			var origin := at+radial*(.42 if wide else .05)
			var velocity := radial*sqrt(radius)*randf_range(3.,7.)+Vector3.UP*randf_range(.8,3.9)
			mote(origin,velocity,colour.lerp(Color(1,.83,.44),randf()),.41*sqrt(radius),randf_range(.39,.75),2.6,2.4)
			if i%2==0:
				vapor(origin+radial*sqrt(radius)*.48,velocity*.52,Color(.44,.19,.087,.33),.75*sqrt(radius),.71,1.8)
			if not wide and i%3==0: strokes.add(origin,origin+.064*velocity,Color(1,.68,.26,.78),.012,1,.16,0.)
	elif element=="frost":
		for i in 10:
			var drift := _spray(.75)-direction*.49
			strokes.add(at,at+drift*randf_range(.28,.92),Color(.61,.91,1),.027,1,.24,0.)
			vapor(at,drift*1.6,Color(.52,.81,.94,.68),.58,.62,-1.05)

func _plume(a: Vector3,b: Vector3) -> void:
	var length_m := a.distance_to(b)
	var view := get_viewport().get_camera_3d()
	if length_m<.06 or view==null:
		stream_core.hide()
		return
	var dir := (b-a)/length_m
	var side := dir.cross(view.global_position-a)
	if side.length_squared()<.0001: side = view.global_basis.x
	side = side.normalized()
	var width := minf(2.07 if freezing else 1.92,length_m*.59+.20)
	var basis := Basis(side*width,dir*length_m,side.cross(dir))
	stream_core.global_transform = Transform3D(basis,(a+b)*.5)
	var mat := stream_core.material_override as ShaderMaterial
	mat.set_shader_parameter("phase",time)
	mat.set_shader_parameter("length_m",length_m)
	mat.set_shader_parameter("gain",.93)
	mat.set_shader_parameter("cold",freezing)
	stream_core.show()

func stream(a: Vector3,b: Vector3,colour: Color,element: String,intensity := 1.0) -> void:
	charging = false
	channelling = true
	strength = .84 if intensity>1 else .58
	stream_end = b
	if element=="shock":
		strokes.electric = true
		strokes.charging = false
		strokes.joined = intensity>1
		strokes.target = b
		strokes.source = a if last_hand==Vector3.ZERO else last_hand
		strokes.support = a if last_off==Vector3.ZERO else last_off
		if signature=="Lightning Storm":
			var view := get_viewport().get_camera_3d()
			master_beam.contact=b
			master_beam.palm=strokes.source
			master_beam.other_palm=strokes.support
			if last_off==Vector3.ZERO and view: master_beam.other_palm=a-view.global_basis.x*.48
			master_beam.show()
			flash(a,Color(.53,.71,1.),2.28)
		else: flash(a,colour,intensity)
		mote(b,_spray(),colour.lightened(.62),.38*intensity,.13)
		return
	freezing = element=="frost"
	_plume(a,b)
	var dir := (b-a).normalized()
	var count := 11 if freezing else 16
	for i in count:
		var t := (float(i)+randf())/count
		var offset := _spray(.7)
		var origin := a.lerp(b,t)+offset*t*(.38 if freezing else .48)
		var tone := colour.lerp(Color(.79,.96,1.) if freezing else Color(1.,.72,.23),randf()*.53)
		mote(origin,dir*randf_range(1.6,4.6)+offset*.93,tone,.14+t*(.4 if freezing else .65),
			randf_range(.15,.26),5.0,-.8 if freezing else 2.6)
		if i%3==0:
			vapor(origin,dir*1.45+offset*.57,
				Color(.51,.77,.92,.62) if freezing else Color(.81,.26,.048,.41),
				.22+t*.66,.39,-.5 if freezing else 1.25)
		if freezing and i%3==0: strokes.add(origin,origin+dir*.32+offset*.08,Color(.73,.93,.97),.012,1,.11,0.)
	flash(a,colour,1.0 if freezing else 1.55)

func lightning(a: Vector3,b: Vector3,c: Color,intensity: float) -> void:
	var span := minf(a.distance_to(b)*.056,.51)
	strokes.add(a,b,c,.028*intensity,12,.21,span,true)
	strokes.add(a,b,Color(c,.7),.010*intensity,11,.16,span*1.32,true)
	for k in 3:
		var root := a.lerp(b,randf_range(.27,.78))
		var tail := root.lerp(b,.40)+_spray()*(span+.21)
		strokes.add(root,tail,c,.012*intensity,5,.164,span*.48,true)
		mote(root,_spray()*1.7,c.lightened(.38),.19*intensity,.12)

func arc(a: Vector3,b: Vector3,colour: Color,width: float,segments := 6,ttl := .10,jagged := .24) -> void:
	strokes.add(a,b,colour,width,segments,ttl,jagged)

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
	fire_signatures.update(dt,self)
	flash_left = maxf(0,flash_left-dt)
	light.light_energy = minf(light.light_energy,flash_left*22.)
	for i in shells.size():
		var wave := shells[i]
		if not wave.visible: continue
		var p := impacts[i]
		p.age += dt
		var t: float = p.age/p.duration
		if t>=1:
			wave.hide()
			continue
		var extent: float = p.radius
		var radius := extent*(.056+.944*(1.-pow(1.-t,2.4)))
		var height := (.48+sqrt(extent)*1.21)*(.42+.64*sin(PI*t))
		wave.scale = Vector3(radius,height,radius)
		wave.global_position = p.at+Vector3.UP*(height*.19-.17)
		(wave.material_override as ShaderMaterial).set_shader_parameter("age",t)
	_advance_batch(field,slots,dt,false)
	_advance_batch(smoke,haze,dt,true)
