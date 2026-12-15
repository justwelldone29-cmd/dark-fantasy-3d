extends MeshInstance3D
const Beam = preload("res://shaders/sovereign_arc.gdshader")
const SLICES := 21
var strip := ImmediateMesh.new()
var plasma := ShaderMaterial.new()
var palm := Vector3.ZERO
var other_palm := Vector3.ZERO
var contact := Vector3.ZERO
var clock := 0.0

func _ready() -> void:
	mesh=strip
	plasma.shader=Beam
	material_override=plasma
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()

func _add(p: Vector3,u: float,v: float) -> void:
	strip.surface_set_uv(Vector2(u,v))
	strip.surface_add_vertex(p)

func _process(dt: float) -> void:
	if not visible: return
	var camera := get_viewport().get_camera_3d()
	if not camera or palm.distance_squared_to(contact)<.028:
		strip.clear_surfaces()
		return
	clock+=dt
	var at := (palm+other_palm)*.5
	var axis := (contact-at).normalized()
	var start := at+axis*.30
	var span := start.distance_to(contact)
	var side := axis.cross(camera.global_position-start).normalized()
	if side.length_squared()<.01: side=camera.global_basis.x
	var up := side.cross(axis).normalized()
	plasma.set_shader_parameter("phase",clock)
	plasma.set_shader_parameter("length_m",span)
	strip.clear_surfaces()
	strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in SLICES+1:
		var t := float(i)/SLICES
		var w := (.21+.12*sin(PI*pow(t,.51))+.047*sin(21.*clock-t*span*7.))*(.84+.16*cos(t*span))
		var whipping := (sin(42.*clock-t*span*4.8)+.42*sin(27.*clock+t*span*3.1))*sin(PI*t)*.105
		var pos := start.lerp(contact,t)+up*whipping+side*sin(t*span*6.4-clock*13.)*whipping*.72
		_add(pos+side*w,1.,t)
		_add(pos-side*w,0.,t)
	strip.surface_end()
