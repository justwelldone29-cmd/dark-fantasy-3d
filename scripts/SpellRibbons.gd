extends MeshInstance3D
## Shared camera-facing strips. One draw call for every stroke, fork, charge
## trail and ice splinter, even when a chain jumps between several enemies.
const MAX_LINES := 38
const VIOLET := Color(.56,.39,1)
var geometry := ImmediateMesh.new()
var lines: Array[Dictionary] = []
var eye := Vector3.ZERO
var source := Vector3.ZERO
var support := Vector3.ZERO
var target := Vector3.ZERO
var electric := false
var joined := false
var master := false
var clock := 0.0
var dirty := false
var charging := false

func _ready() -> void:
	mesh = geometry
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = mat
	custom_aabb = AABB(Vector3(-110,-20,-130),Vector3(220,120,240))

func reset() -> void:
	lines.clear()
	geometry.clear_surfaces()
	electric = false
	charging = false

func add(a: Vector3,b: Vector3,c: Color,width: float,count: int,life: float,scatter: float,hot := false) -> void:
	if a.distance_squared_to(b)<.00001: return
	if lines.size()>=MAX_LINES: lines.pop_front()
	var points := _jag(a,b,count,scatter,randf()*70.)
	lines.append({"path":points,"c":c,"width":width,"age":0.0,"life":life,"hot":hot})
	dirty = true

func _jag(a: Vector3,b: Vector3,count: int,noise: float,seed_value: float) -> PackedVector3Array:
	var pts := PackedVector3Array([a])
	for j in range(1,count):
		var s := seed_value+float(j)*19.38
		var variation := Vector3(sin(s*1.71),sin(s*2.83),sin(s*3.58))
		var t := float(j)/float(count)
		pts.append(a.lerp(b,t)+noise*variation*sin(PI*t))
	pts.append(b)
	return pts

func _tri(a: Vector3,b: Vector3,c: Vector3) -> void:
	geometry.surface_add_vertex(a)
	geometry.surface_add_vertex(b)
	geometry.surface_add_vertex(c)

func _stroke(points: PackedVector3Array,colour: Color,width: float,tail: float) -> void:
	geometry.surface_set_color(colour)
	var prev := Vector3.ZERO
	var end := points.size()-1
	for j in points.size():
		var p := points[j]
		var along := points[mini(j+1,end)]-points[maxi(j-1,0)]
		var side := along.cross(eye-p).normalized()
		if side.dot(prev)<0.0: side = -side
		side *= width*lerpf(1.0,tail,float(j)/end)
		if j>0:
			var a := points[j-1]
			_tri(a+prev,a-prev,p+side)
			_tri(a-prev,p-side,p+side)
		prev = side

func _arc(path: PackedVector3Array,c: Color,width: float) -> void:
	_stroke(path,Color(c,.18*c.a),width*3.9,.78)
	_stroke(path,Color(c,.61*c.a),width*1.8,.80)
	_stroke(path,Color(c.lightened(.9),c.a),width*.68,.66)

func _current() -> void:
	var tick := floorf(clock*22.)*5.45
	var span := source.distance_to(target)
	var reach := minf(span*.065,.45)
	if master:
		_master_forks(tick,span)
		return
	var core := source
	if joined:
		core = source.lerp(support,.5).lerp(target,minf(.5,.46/maxf(span,.01)))
		_arc(_jag(source,core,5,.036,tick),VIOLET,.024)
		_arc(_jag(support,core,5,.036,tick+2.),VIOLET,.024)
	var cable := _jag(core,target,12,reach*(.15 if joined else .71),tick)
	_arc(cable,VIOLET,.052 if joined else .021)
	for i in (3 if joined else 1):
		var coil := _jag(core,target,15,reach*(1.+i*.15),tick+9.3*i+2.6)
		_arc(coil,Color(.61,.45,1,.81),.009 if joined else .006)
	for i in (4 if joined else 2):
		var start := cable[2+i*2]
		var s := tick+i*8.46
		var finish := start.lerp(target,.22)+Vector3(cos(s),sin(s*1.6),sin(s))*reach*1.8
		_arc(_jag(start,finish,5,reach*.49,s),Color(.66,.5,1,.88),.007)

func _master_forks(tick: float,span: float) -> void:
	var spread := minf(span*.11,.66)
	var gather := source.lerp(support,.5).lerp(target,minf(.48,.30/maxf(.01,span)))
	var blue := Color(.56,.69,1.,.91)
	_arc(_jag(source,gather,5,.051,tick),blue,.019)
	_arc(_jag(support,gather,5,.051,tick+3.3),blue,.019)
	for i in 2:
		_arc(_jag(gather,target,17,spread*.59,tick+1.5+i*9.1),Color(.45,.46,1.,.83),.011)
	for i in 4:
		var t := float(i+1)/6.
		var at := gather.lerp(target,t)
		var phase := tick+i*5.394
		var branch := at.lerp(target,.19)+Vector3(cos(phase),sin(phase*.78),cos(phase*1.42))*spread
		_arc(_jag(at,branch,7,spread*.38,phase),blue,.008)

func _process(dt: float) -> void:
	if lines.is_empty() and not electric and not charging and not dirty: return
	clock += dt
	geometry.clear_surfaces()
	dirty = false
	for i in range(lines.size()-1,-1,-1):
		lines[i].age += dt
		if lines[i].age>lines[i].life: lines.remove_at(i)
	var camera := get_viewport().get_camera_3d()
	if camera==null or (lines.is_empty() and not electric and not charging): return
	eye = camera.global_position
	geometry.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for l in lines:
		var life: float = 1.-l.age/l.life
		var c: Color = l.c
		c.a *= sqrt(life)
		if l.hot: _arc(l.path,c,l.width)
		else: _stroke(l.path,c,l.width*sqrt(life),.24)
	if electric: _current()
	elif charging: _arc(_jag(source,support,6,.086,floorf(clock*19.0)),VIOLET,.011)
	geometry.surface_end()
	dirty = true
