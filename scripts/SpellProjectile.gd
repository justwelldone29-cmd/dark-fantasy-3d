extends MeshInstance3D
## Reusable projectile skin; the swept collision and damage stay in PassMagic.
const Permafrost = preload("res://scripts/Permafrost.gd")
const FIRE = preload("res://shaders/firebrand.gdshader")
static var fire_material: ShaderMaterial
static var ember: SphereMesh
static var crystal: ArrayMesh
var frozen := false
var heavy := false
var spear := false
var visual_offset := Vector3.ZERO
var speed := Vector3.ZERO
var trail_clock := 0.0

func configure(spell: Dictionary,direction: Vector3) -> void:
	frozen = spell.element=="frost"
	heavy = spell.get("weight",1.)>1.
	spear = spell.name=="Icy Spear"
	speed = direction*float(spell.speed)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if spear:
		mesh=Permafrost.mesh()
		quaternion=Quaternion(Vector3.UP,direction)
		scale=Vector3(.222,1.42,.222)
	elif frozen:
		if crystal==null: crystal = _crystal()
		mesh = crystal
		quaternion = Quaternion(Vector3.UP,direction)
		scale = Vector3(.158,1.22,.158) if heavy else Vector3(.09,.67,.09)
	else:
		if ember==null:
			ember = SphereMesh.new()
			ember.radius = 1.
			ember.height = 2.
			ember.radial_segments = 15
			ember.rings = 8
			fire_material = ShaderMaterial.new()
			fire_material.shader = FIRE
			ember.material = fire_material
		mesh = ember
		scale = Vector3.ONE*(.28 if heavy else .123)

func travel(dt: float,from: Vector3,to: Vector3,fx: Node3D) -> void:
	# Fade the difference between the on-screen palm and the unchanged
	# collision path in the first few frames, not by steering the spell.
	from+=visual_offset
	visual_offset=visual_offset.move_toward(Vector3.ZERO,dt*8.4)
	to+=visual_offset
	global_position = to
	if frozen: rotate_object_local(Vector3.UP,dt*(2.9 if spear else 13.))
	trail_clock -= dt
	if trail_clock>0: return
	trail_clock += .032
	var tail := from-speed*.018
	if spear:
		fx.arc(tail,to,Color(.38,.87,1.,.85),.087,1,.142)
		fx.vapor(from,Vector3.UP*.21,Color(.37,.68,.88,.77),.68,.40,-.63)
		for j in 4:
			var drift := Vector3(sin(j*4.2+trail_clock),cos(j*1.7+trail_clock),sin(j*2.7))*.22
			fx.arc(tail+drift,to+drift*.56,Color(.81,.97,1.,.68),.014,1,.18)
			fx.mote(to+drift,drift*3.0+Vector3.DOWN*.49,Color(.46,.85,1.),.19,.26)
	elif frozen:
		fx.arc(tail,to,Color(.65,.94,1.,.93),.051 if heavy else .025,1,.105)
		fx.vapor(from,Vector3.UP*.15,Color(.41,.78,.97,.65),.59 if heavy else .34,.31,-.54)
		for j in (3 if heavy else 1):
			var drift := Vector3(randf_range(-.10,.10),randf_range(-.13,.13),randf_range(-.10,.10))
			fx.arc(tail+drift,to+drift*.5,Color(.86,.99,1.,.71),.010,1,.16)
	else:
		fx.arc(tail,to,Color(1.,.48,.06,.85),.135 if heavy else .054,1,.117)
		for j in (7 if heavy else 4):
			var eddy := Vector3(randf_range(-1,1),.85,randf_range(-1,1))
			var c := Color(1.,.24,.018).lerp(Color(1.,.87,.42),randf()*.84)
			fx.mote(tail.lerp(to,randf()),eddy,c,.66 if heavy else .34,.28)
		fx.vapor(from,Vector3.UP*.67,Color(.68,.21,.036,.44),.76 if heavy else .34,.35,1.3)

func _crystal() -> ArrayMesh:
	# Hand-cut double taper, with a different value on each refracting face.
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(.15,.55,-.03)
	var heel := Vector3(-.25,-.45,.16)
	var colours := [Color(.22,.55,.81),Color(.61,.91,1.),Color(.83,.98,1.),Color(.29,.64,.85)]
	for i in 7:
		var a := i*TAU/7.
		var b := (i+1)*TAU/7.
		var x := Vector3(cos(a),-.21+.045*sin(a*3.),sin(a))
		var y := Vector3(cos(b),-.21+.045*sin(b*3.),sin(b))
		for p in [x,tip,y,heel,x,y]:
			builder.set_color(Color(.92,1.,1.) if p==tip else colours[i%4])
			builder.add_vertex(p)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	builder.set_material(mat)
	return builder.commit()
