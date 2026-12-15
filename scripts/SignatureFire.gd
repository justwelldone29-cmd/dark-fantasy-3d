extends Node3D
## Two bounded, visual-only bursts. The collision and AOE remain with PassMagic.
const GroundShader = preload("res://shaders/storm_front.gdshader")
const BloomShader = preload("res://shaders/impact_bloom.gdshader")
const LOBES := 5
const BANKS := 2
const ANGLES := 40
const HEIGHTS := 24
const GROUND_LIFT := .116
var storm := MeshInstance3D.new()
var surface := ShaderMaterial.new()
var jets := ShaderMaterial.new()
var front := ImmediateMesh.new()
var samples := PackedFloat32Array()
var dirs := PackedVector3Array()
var crests := PackedFloat32Array()
var bloom_panels: Array[MeshInstance3D] = []
var bloom_data: Array[Dictionary] = []
var bloom_index := 0
var center := Vector3.ZERO
var reach := 0.0
var age := 1.0
var dust_tick := 0.0
var waves := 0
const SPREAD := 1.05

func _ready() -> void:
	storm.mesh=front
	storm.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mat in [surface,jets]: mat.shader=GroundShader
	surface.set_shader_parameter("surface",true)
	jets.set_shader_parameter("surface",false)
	add_child(storm)
	storm.hide()
	var quad := QuadMesh.new()
	for i in BANKS*LOBES:
		var panel := MeshInstance3D.new()
		var mat := ShaderMaterial.new()
		mat.shader=BloomShader
		panel.mesh=quad
		panel.material_override=mat
		panel.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(panel)
		panel.hide()
		bloom_panels.append(panel)
	for i in BANKS: bloom_data.append({})

func clear() -> void:
	_stop_storm()
	for panel in bloom_panels: panel.hide()
	for i in bloom_data.size(): bloom_data[i]={}

func _stop_storm() -> void:
	age=1.
	front.clear_surfaces()
	storm.hide()

func nova(at: Vector3,radius: float,world: Node3D) -> void:
	center=at
	reach=radius*1.06
	samples.resize(ANGLES*HEIGHTS)
	dirs.resize(ANGLES)
	crests.resize(ANGLES)
	for k in ANGLES:
		var phi := TAU*float(k)/ANGLES
		var dir := Vector3(cos(phi),0.,sin(phi))
		dirs[k] = dir
		crests[k] = .87+.072*sin(3.*phi+.55)+.074*cos(7.*phi+1.1)+.032*sin(13.*phi)
		for q in HEIGHTS:
			var p := center + dir*(float(q)/(HEIGHTS-1)*reach)
			samples[k*HEIGHTS+q] = world.altitude(p.x,p.z)
	age=0.
	dust_tick=0.
	waves=0
	storm.show()

func _height(k: int,radius: float) -> float:
	var at := clampf(radius/reach*(HEIGHTS-1),0.,HEIGHTS-1.0001)
	var lo := floori(at)
	return lerpf(samples[k*HEIGHTS+lo],samples[k*HEIGHTS+lo+1],at-lo)

func _v(k: int,radius: float,lift: float,x: float,y: float) -> void:
	var vertex := center+dirs[k]*radius
	vertex.y = _height(k,radius)+GROUND_LIFT+lift
	front.surface_set_uv(Vector2(x,y))
	front.surface_add_vertex(vertex)

func _distance(k: int,u: float) -> float:
	# Local advance varies by azimuth so the seeking arcs run around each
	# other, not as one rigid ring. These are effects only, no damage traces.
	var phi := TAU*float(k)/ANGLES
	return reach*crests[k]*(.038+.962*(1.-pow(1.-clampf(u,0.0,1.0),2.6))) + .38*sin(phi*8.-u*9.)*u

func _slice(g: bool,u: float) -> void:
	front.surface_begin(Mesh.PRIMITIVE_TRIANGLES,surface if g else jets)
	var width := (.7+1.66*sin(PI*pow(u,.56))) if g else (.44+.10*sin(9.*u))
	for k in ANGLES:
		var j := (k+1)%ANGLES
		var x := float(k)/ANGLES
		var xx := float(k+1)/ANGLES
		var a := _distance(k,u)
		var b := _distance(j,u)
		var top_a := (.22+.92*sin(PI*pow(u,.72)))*(.62+.62*sin(x*TAU*5.+u*7.)*.5)
		var top_b := (.22+.92*sin(PI*pow(u,.72)))*(.62+.62*sin(xx*TAU*5.+u*7.)*.5)
		var a0 := maxf(0.,a-width)
		var b0 := maxf(0.,b-width)
		var a1 := a if g else a+.16
		var b1 := b if g else b+.16
		var ah := .01 if g else top_a
		var bh := .01 if g else top_b
		_v(k,a0,.01,x,0.)
		_v(j,b0,.01,xx,0.)
		_v(j,b1,bh,xx,1.)
		_v(k,a0,.01,x,0.)
		_v(j,b1,bh,xx,1.)
		_v(k,a1,ah,x,1.)
	front.surface_end()

func update(dt: float,fx: Node3D) -> void:
	_update_bloom(dt,fx)
	if age>=1.: return
	age=minf(1.,age+dt/SPREAD)
	if age>=1.:
		_stop_storm()
		return
	surface.set_shader_parameter("age",age)
	jets.set_shader_parameter("age",age)
	front.clear_surfaces()
	_slice(true,age)
	_slice(false,age)
	dust_tick-=dt
	if dust_tick>0.0 or age>.82: return
	dust_tick=.067
	waves+=1
	for i in 7:
		var arc := (i*6+waves*7)%ANGLES
		var dir := dirs[arc]
		var r := _distance(arc,age)-.23
		var p := center+dir*r
		p.y=_height(arc,r)+.22
		var power := .92+.31*sin(float(7*arc+waves))
		var velocity := dir*(2.8*(1.-age)+.5)+Vector3.UP*power
		fx.mote(p,velocity,Color(1.,.45+.24*power,.075),.20*power,.27+power*.14,2.0,.55)
		if i%2==0:
			fx.vapor(p-dir*.35,velocity*.41,Color(.33,.16,.093,.53),.82*power,.55,.71)

func fireball(at: Vector3,direction: Vector3,radius: float,normal: Vector3,fx: Node3D) -> void:
	# Throw the first hot billow back out of the impact surface, then peel
	# sideways into lower and delayed tongues.
	var side := direction.cross(Vector3.UP).normalized()
	if side.length_squared()<.02: side = Vector3.RIGHT
	var away := -direction
	if normal.length_squared()>.08:
		away = (normal*.72+direction.bounce(normal)*.49).normalized()
	var upward := (Vector3.UP*.59+away*.77).normalized()
	bloom_data[bloom_index]={"at":at,"side":side,"rise":upward,"away":away,
		"time":0.0,"scale":radius/4.4,"seed":float(bloom_index)*3.21,"flecks":0}
	bloom_index=(bloom_index+1)%BANKS
	fx.flash(at,Color(1.,.4,.087),4.8)

func _update_bloom(dt: float,fx: Node3D) -> void:
	var cam := get_viewport().get_camera_3d()
	if not cam: return
	for bank in BANKS:
		var puff := bloom_data[bank]
		if puff.is_empty(): continue
		puff.time+=dt
		var at: Vector3 = puff.at
		var axis: Vector3 = puff.rise
		var away: Vector3 = puff.away
		var side: Vector3 = puff.side
		var swell: float = puff.scale
		var t: float = puff.time
		if t<.35 and puff.flecks<floori(t/.049)+1:
			puff.flecks+=1
			for i in 7:
				var phase: float = i*2.3999+puff.flecks*1.736
				var fan := (axis*.73+away*.49+side*sin(phase)*.65+Vector3.UP*.33*cos(phase)).normalized()
				var birth := at+axis*(.29+t*2.2)*swell+side*sin(phase)*t*1.3*swell
				fx.mote(birth,fan*(4.9+i*.54)*swell,Color(1.,.48+.053*i,.14),
					(.17+i*.086)*swell,.32+.043*i,3.4,2.0)
				if i%2==0: fx.vapor(birth,fan*(1.7+i*.24),Color(.35,.15,.071,.44),.9*swell,.62,1.37)
		for i in LOBES:
			var panel := bloom_panels[bank*LOBES+i]
			var u := clampf((t-.033*i)/(.53+i*.052),0.,1.)
			if u<=0.0 or u>=1.:
				panel.hide()
				continue
			var phase: float = i*2.3999+puff.seed
			var drift := (away*.48 + side*sin(phase)*.7 + axis*(.65+.29*cos(phase))).normalized()
			var pos := at+drift*(.09+(1.-exp(-5.8*u))*(.49+i*.28))*swell+Vector3.UP*(u*.84*swell)
			var incline := cam.global_basis.y*.89+cam.global_basis.x*sin(phase+u*1.7)*.37
			var across := incline.cross(cam.global_basis.z).normalized()
			var height := cam.global_basis.z.cross(across).normalized()
			var extent := (.26+(1.-exp(-5.9*u))*(1.17+i*.34))*swell
			panel.global_transform = Transform3D(Basis(across*extent,height*extent*(1.08+.30*sin(phase)),cam.global_basis.z),pos)
			(panel.material_override as ShaderMaterial).set_shader_parameter("age",u)
			(panel.material_override as ShaderMaterial).set_shader_parameter("phase",phase)
			panel.show()
		if t>.89: bloom_data[bank]={}
