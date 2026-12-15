extends RefCounted
## Один набор крон на вариант. Длина, прогиб и угол ветвей зависят от высоты мутовки.
static func generate(index: int, far: bool) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = 733+index
	var bark := SurfaceTool.new()
	var needles := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	needles.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bend := Vector3(r.randf_range(-.55,.55),0,r.randf_range(-.37,.37))
	var sections := 5 if far else 13
	var sides := 6 if far else 12
	for i in sections:
		for j in sides:
			for corner in [0,2,1,1,2,3]:
				var t := float(i+corner/2)/sections
				var u := float(j+corner%2)/sides
				var a := u*TAU
				var radius := (.205+.27*exp(-23*t))*(1.015-t)*(.93+.12*sin(5*a))
				var v := Vector3(cos(a),0,sin(a))
				bark.set_uv(Vector2(u,t*9))
				bark.set_normal(v)
				bark.add_vertex(v*radius+Vector3.UP*(t*15-.62)+bend*t*t)
	bark.generate_tangents()
	var bark_mat := StandardMaterial3D.new()
	bark_mat.albedo_texture = preload("res://art/pass/bark_diffuse.jpg")
	bark_mat.normal_enabled = true
	bark_mat.normal_texture = preload("res://art/pass/bark_nor_gl.jpg")
	bark_mat.roughness_texture = preload("res://art/pass/bark_rough.jpg")
	bark_mat.albedo_color = Color(.64,.62,.58)
	bark.set_material(bark_mat)
	var result := bark.commit()
	var count := 68 if far else 176
	var start := 1.0+index*1.04
	for i in count:
		var ratio := float(i)/count
		var y := lerpf(start,14.4,ratio)+r.randf_range(-.15,.15)
		var root := Vector3.UP*y+bend*pow((y+.62)/15,2)
		var angle := i*2.39996+r.randf_range(-.35,.35)
		var out := Vector3(cos(angle),0,sin(angle))
		var across := out.cross(Vector3.UP)
		var length := (2.65*pow(1-ratio,.7)+.21)*r.randf_range(.62,1.24)
		var tilt := lerpf(-.4,.62,ratio*ratio)+r.randf_range(-.23,.16)
		var tint := r.randf_range(.55,1.)
		var layers := 1 if far else 2
		for layer in layers:
			var twist := r.randf_range(-.52,.52) + layer*1.29
			var cross_axis := across.rotated(out,twist)
			var steps := 1 if far else 3
			for step in steps:
				for k in [0,1,2,1,3,2]:
					var u := float(step+k%2)/steps
					var v := float(k/2)
					var sag := tilt*u-.18*sin(PI*u)
					var p := root+length*(out*u + cross_axis*(v-.58)*.84+Vector3.UP*sag)
					needles.set_normal(Vector3.UP)
					needles.set_uv(Vector2(u,v))
					needles.set_color(Color(tint,tint,tint))
					needles.add_vertex(p)
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/needles.gdshader")
	m.set_shader_parameter("needles",preload("res://art/pass/branches.png"))
	needles.set_material(m)
	needles.commit(result)
	return result
