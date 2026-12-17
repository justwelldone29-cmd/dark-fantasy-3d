extends "res://scripts/FrontierSites.gd"
## Local version of the original carved cavern. Only its right shell gets
## two physical openings. Main path, cap faces, ramps, lamps, enemy order,
## and expedition coffer use the original dimensions and placement.
const SaltSluice = preload("res://scripts/VeiraSaltSluice.gd")
var sluice: Node3D

func _excavate() -> void:
	if site_id != "salt" or variant != 2:
		super._excavate()
		return
	var layout: Array = LAYOUTS[variant]
	var widths: Array = WIDTHS[variant]
	var shift := Vector3(0, -35.0 - global_position.y, 0)
	interior_start = shift + Vector3(0, 0, 1.3)
	var path: Array[Vector3] = []
	var corridor_width: Array[float] = []
	for j in range(layout.size() - 1):
		var a: Vector3 = layout[maxi(0, j - 1)]
		var b: Vector3 = layout[j]
		var c: Vector3 = layout[j + 1]
		var d: Vector3 = layout[mini(layout.size() - 1, j + 2)]
		var count := ceili(b.distance_to(c) / 0.88)
		for k in count:
			var t := float(k) / count
			var center := b.cubic_interpolate(c,a,d,t)
			if j == layout.size() - 2:
				var shelf := maxf(0.57,1.0-3.18/b.distance_to(c))
				center.y = lerpf(b.y,c.y,smoothstep(0.0,shelf,t))
			path.append(shift+center)
			corridor_width.append(lerpf(widths[j],widths[j+1],smoothstep(0.0,1.0,t)))
	path.append(shift+layout.back())
	corridor_width.append(widths.back())
	var floor_st := SurfaceTool.new()
	var shell_st := SurfaceTool.new()
	floor_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	shell_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var old_floor: Array[Vector3] = []
	var old_roof: Array[Vector3] = []
	var doors: Array[Dictionary] = []
	for j in path.size():
		var p := path[j]
		interior_route.append(to_global(p))
		var delta := path[mini(path.size()-1,j+1)]-path[maxi(0,j-1)]
		var lateral := Vector3(delta.z,0,-delta.x).normalized()
		var width := corridor_width[j]
		var ground: Array[Vector3] = []
		var roof: Array[Vector3] = []
		var headroom := 2.92+width*0.62
		for k in 9:
			var frac := k*0.25-1.0
			ground.append(p+lateral*frac*width+Vector3.UP*(0.09*pow(absf(frac),2.0)*sin(j*.8)))
			var theta := PI*(1.0-float(k)/8.0)
			if k in [0,8]:
				roof.append(ground[k])
			else:
				var jag := sin(j*.82+k*2.7)*.3+sin(j*1.41-k*1.13)*.17
				roof.append(p+lateral*cos(theta)*(width+jag)+Vector3.UP*(sin(theta)*headroom+jag))
		if is_equal_approx(p.z,12.0) or is_equal_approx(p.z,28.0):
			var heel := ground[8]
			doors.append({
				"heel":heel,
				"before":heel-lateral*1.12,
				"after":heel+lateral*2.82,
				"normal":lateral,
				"along":Vector3(delta.x,0,delta.z).normalized(),
			})
		if j > 0:
			var middle := (p.z + path[j-1].z)*.5
			var opening := absf(middle-12.0)<1.76 or absf(middle-28.0)<1.75
			for k in 8:
				_quad(floor_st,old_floor[k],old_floor[k+1],ground[k+1],ground[k])
				if opening and k in [6,7]: continue
				_quad(shell_st,old_roof[k+1],old_roof[k],roof[k],roof[k+1])
		if j in [0,path.size()-1]:
			for k in 8:
				for vertex in [p,roof[k],roof[k+1]]: shell_st.add_vertex(vertex)
		old_floor = ground
		old_roof = roof
	_mesh(floor_st,"CarvedFloor",ROCK,true)
	_mesh(shell_st,"CavernShell",ROCK,true)
	for j in range(1,layout.size()-1):
		var p: Vector3 = shift+layout[j]
		var d: Vector3 = layout[j+1]-layout[j-1]
		var lateral := Vector3(d.z,0,-d.x).normalized()
		var yaw := atan2(d.x,d.z)
		var width: float = widths[j]
		_cave_feature(p,lateral,width,yaw,j)
		if j >= 2 and j < layout.size()-2:
			_spawn(p+lateral*.55*width,_mob_theme(j))
			if width > 4.5: _spawn(p-lateral*.52*width+Vector3(0,0,1.12),3)
	var end: Vector3 = shift+layout.back()
	var prev: Vector3 = shift+layout[layout.size()-2]
	var face := Vector3(end.x-prev.x,0,end.z-prev.z).normalized()
	_treasure(end-face*1.75,false)
	torch(end-face*3.0+Vector3(1.47,1.59,0),7.0)
	torch(interior_start+Vector3(-1.06,1.47,.08),7.0)
	if doors.size()==2:
		sluice = SaltSluice.new()
		add_child(sluice)
		sluice.install(self,shift,doors)

func append_salt_actions(p: Vector3, list: Array) -> void:
	if is_instance_valid(sluice): sluice.append_actions(p,list)

func use_salt_action(action: String, p: Vector3) -> String:
	return sluice.use(action,p) if is_instance_valid(sluice) else ""
