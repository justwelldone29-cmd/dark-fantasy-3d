extends "res://scripts/GreywatchMasonryBase.gd"
## Keeps all original building and gate physics. Alters only the inherited
## north-gate render batches while old_fort() builds Greywatch, not houses,
## the north castle where Malenia fights, or any of the original colliders.

const NORTH_GATE = preload("res://scripts/GreywatchGateSkin.gd")
var replacing_north_gate := false
var retired_render_pieces := 0

func old_fort() -> void:
	replacing_north_gate = true
	super.old_fort()
	replacing_north_gate = false
	var dress := NORTH_GATE.new()
	get_parent().add_child(dress)
	dress.build(workshop.watch.land, retired_render_pieces, body.get_child_count())

func bake() -> void:
	if replacing_north_gate:
		for key: int in batches:
			var remain: Array[Transform3D] = []
			for t: Transform3D in batches[key]:
				if _superseded(key,t):
					retired_render_pieces+=1
				else:
					remain.append(t)
			batches[key] = remain
		for key: int in batches.keys():
			if batches[key].is_empty():
				batches.erase(key)
	super.bake()

func _superseded(key:int, t:Transform3D) -> bool:
	var p:=t.origin
	var size:=t.basis.get_scale().abs()
	var x:=absf(p.x)
	var kind:=key%10
	# All parts on the other three sides are byte-identical inheritance.
	if p.z > -25.95 or p.z < -31.25 or x > 23.00:
		return false
	if p.z<-29.39 and x>=5.16:
		if kind==SNOW and size.y<.24:
			return true
		if kind==BEAM and p.y > 4.99 and p.y < 5.51 and size.x<1.6:
			return true
	# Retire only the straight north crenellations and strip snow caps;
	# the loadbearing boxes and occluders underneath are never touched.
	if p.y>5.3 and p.z < -28.35:
		if kind==SNOW and (x>=4.75 or p.y>7.5):
			return true
		if kind==STONE and p.y>=6.16 and p.z>-29.45 and size.y<1.6:
			return true
	if x < 5.55:
		if kind in [ROOF,SNOW] and p.y>7.45:
			return true
		if kind in [WOOD,IRON,BEAM,LINEN] and p.y>0.20:
			# The relocated torches are just outside this depth. This removes
			# the angular old gate leafs and platform, not the stair fixtures.
			return true
		if kind in [STONE,ROCK] and x<4.4 and p.y>2.65 and size.x<1.1 and size.y<.92 and p.z < -29.93:
			return true
	if x>6.36 and p.z < -29.45 and size.x<1.60 and ((kind==STONE and size.y>2.) or (kind==ROCK and size.y>1.3)):
		return true
	return false

func torch(p:Vector3, range_m:=6.0) -> void:
	if replacing_north_gate and frame.is_equal_approx(Transform3D.IDENTITY) and is_equal_approx(absf(p.x),3.22) and is_equal_approx(p.z,-30.13):
		var side:=signf(p.x)
		super.torch(Vector3(3.88*side,2.77 if side<0. else 2.98,-31.62),7.8)
		lamps.back().light_energy=1.96
		return
	super.torch(p,range_m)
