extends RefCounted
## Faceted asymmetric ice body with smaller independent growth planes.
const Surface = preload("res://shaders/permafrost.gdshader")
static var sculpt: ArrayMesh
static func mesh() -> ArrayMesh:
	if sculpt: return sculpt
	var b := SurfaceTool.new()
	b.begin(Mesh.PRIMITIVE_TRIANGLES)
	b.set_smooth_group(-1)
	_crystal(b,Vector3.ZERO,Vector3.UP,Vector3(1.,1.,1.),6,.11)
	_crystal(b,Vector3(.29,-.24,.12),Vector3(.46,1.0,.25),Vector3(.39,.76,.43),5,1.18)
	_crystal(b,Vector3(-.34,-.31,.20),Vector3(-.57,.87,.46),Vector3(.31,.62,.36),5,.83)
	_crystal(b,Vector3(-.19,-.30,-.25),Vector3(-.34,.93,-.48),Vector3(.42,.71,.39),5,.42)
	b.generate_normals()
	var mat := ShaderMaterial.new()
	mat.shader=Surface
	b.set_material(mat)
	sculpt=b.commit()
	return sculpt

static func _crystal(b: SurfaceTool,c: Vector3,axis: Vector3,s: Vector3,n: int,phase: float) -> void:
	var orient := Basis(Quaternion(Vector3.UP,axis.normalized()))
	for i in n:
		var r := TAU*float(i)/n+phase
		var q := TAU*float(i+1)/n+phase
		var a := Vector3(cos(r),0.,sin(r))
		var z := Vector3(cos(q),0.,sin(q))
		var waist := -.16
		var v0 := (a*1.03+Vector3.UP*(waist-.045*sin(r*3.)))*s
		var v1 := (z*1.03+Vector3.UP*(waist-.045*sin(q*3.)))*s
		var cap0 := (a*.56+Vector3(.10,.27,.032))*s
		var cap1 := (z*.56+Vector3(.10,.27,.032))*s
		var tip := Vector3(.15,.84,-.11)*s
		var root := Vector3(-.21,-.62,.09)*s
		for v in [v0,root,v1,v0,v1,cap0,v1,cap1,cap0,cap0,cap1,tip]:
			b.add_vertex(orient*v+c)
