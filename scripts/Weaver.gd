extends Node3D
var legs := []
var clock := 0.
var silk := StandardMaterial3D.new()
func _ready() -> void:
	silk.albedo_texture = preload("res://art/pass/bark_diffuse.jpg")
	silk.albedo_color = Color(.22,.15,.13)
	silk.roughness = .36
	silk.uv1_triplanar = true
	silk.uv1_scale = Vector3.ONE*1.6
	var eyes := StandardMaterial3D.new()
	eyes.emission_enabled = true
	eyes.emission = Color(1.,.13,.027)
	segment(Vector3(0,.41,-.29),Vector3(.68,.66,.85),silk)
	segment(Vector3(0,.34,.19),Vector3(.58,.46,.54),silk)
	for sign_x in [-1,1]:
		for i in 3: segment(Vector3(sign_x*(.043+i*.054),.41+i*.022,.43-i*.025),Vector3.ONE*.064,eyes)
		for j in 4:
			var hip := Vector3(sign_x*.17,.32,.28-j*.144)
			var knee := Vector3(sign_x*(.76-.14*absf(j-1.5)),.67-absf(j-1.5)*.084,.72-j*.48)
			var foot := knee*Vector3(1.38,0,1.39)
			legs.append([hip,knee,foot,segment(hip,Vector3.ONE,silk),segment(knee,Vector3.ONE,silk)])
	animate(0.,0.)

func segment(p: Vector3,s: Vector3,mat: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var shape := SphereMesh.new()
	shape.radial_segments = 12
	shape.rings = 6
	part.mesh = shape
	part.material_override = mat
	part.position = p
	part.scale = s
	add_child(part)
	return part

func bone(part: MeshInstance3D,a: Vector3,b: Vector3,w: float) -> void:
	part.position = (a+b)*.5
	part.basis = Basis(Quaternion(Vector3.UP,a.direction_to(b))).scaled_local(Vector3(w,a.distance_to(b)*1.13,w))

func animate(dt: float,speed: float) -> void:
	clock += dt*(4.+speed*5.)
	for i in legs.size():
		var pair: Array = legs[i]
		var phase := clock+i*PI+int(i/4)*PI
		var knee: Vector3 = pair[1]+Vector3(0,sin(phase)*.07,cos(phase)*.08)
		var foot: Vector3 = pair[2]+Vector3(0,maxf(0.,sin(phase))*.24,cos(phase)*.19)*minf(speed,1.)
		bone(pair[3],pair[0],knee,.112)
		bone(pair[4],knee,foot,.079)
