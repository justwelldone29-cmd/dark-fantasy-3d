extends RefCounted

const BODY = preload("res://art/rot/bloom.glb")
const FABRIC = preload("res://shaders/regalia.gdshader")
const ATLAS = {
	"body": [preload("res://art/rot/body_a.png"),preload("res://art/rot/body_n.png"),preload("res://art/rot/body_m.png")],
	"helm": [preload("res://art/rot/HD_a.png"),preload("res://art/rot/HD_n.png"),preload("res://art/rot/HD_m.png")],
	"wing": [preload("res://art/rot/wing_color_a.png"),preload("res://art/rot/wing_color_n.png")],
	"scales": [preload("res://art/rot/butterfly_a.png"),preload("res://art/rot/butterfly_n.png")],
	"tips": [preload("res://art/rot/butterfly_color_a.png"),preload("res://art/rot/butterfly_color_n.png")],
}
const SETS = {26:"helm",29:"wing",30:"scales",31:"tips"}
var materials := {}

func surface(part: int) -> ShaderMaterial:
	if materials.has(part): return materials[part]
	var mat := ShaderMaterial.new()
	mat.shader = FABRIC
	var maps: Array = ATLAS[SETS.get(part,"body")]
	mat.set_shader_parameter("part",part)
	mat.set_shader_parameter("diffuse",maps[0])
	mat.set_shader_parameter("relief",maps[1])
	if maps.size()>2: mat.set_shader_parameter("metal",maps[2])
	match part:
		10,33:
			mat.set_shader_parameter("strands",preload("res://art/rot/hairAll_1m.png"))
			mat.set_shader_parameter("relief",preload("res://art/rot/hairAll_n.png"))
			mat.set_shader_parameter("metal",preload("res://art/rot/hair_shadow_1m.png"))
		8: mat.set_shader_parameter("fur",preload("res://art/rot/fur.png"))
		20: mat.set_shader_parameter("print_map",preload("res://art/rot/pattern_01_a.png"))
		30,31: mat.set_shader_parameter("hue",preload("res://art/rot/butterfly_baseColor_a.png"))
	materials[part] = mat
	return mat

func create(winged: bool) -> Node3D:
	var actor: Node3D = BODY.instantiate()
	for piece in actor.find_children("*","MeshInstance3D",true,false):
		if piece.name.begins_with("Wing"): piece.visible = winged
		if piece.name=="Mantle": piece.visible = not winged
		for i in piece.mesh.get_surface_count():
			var tag: String = piece.mesh.surface_get_material(i).resource_name
			piece.set_surface_override_material(i,surface(int(tag.trim_prefix("Part"))))
	return actor
