extends RefCounted
## Shared definition for physical floor decks and precise local vegetation
## exclusions. Existing grass is unchanged everywhere outside these stamps.
const PLAN: Array[Vector4] = [
	Vector4(-14.,256.,-.24,0.), Vector4(6.7,258.,1.21,1.), Vector4(-14.6,277.1,-.71,2.),
]
const WIDTHS: PackedFloat32Array = [3.05, 2.23, 2.72]
const DEPTHS: PackedFloat32Array = [3.37, 2.36, 3.98]
const OPENINGS: PackedFloat32Array = [1.50, 1.49, 1.82]
const RAMPS: PackedFloat32Array = [1.87, 1.49, 1.55]

static func cabin_or_ramp(world: Vector3, spread:=.12)->bool:
	if world.x < -21. or world.x > 11.9 or world.z < 246. or world.z > 284.:
		return false
	for i in PLAN.size():
		var p:Vector4 = PLAN[i]
		var local:=Vector2(world.x-p.x,world.z-p.y).rotated(p.z)
		var d:float=DEPTHS[i]
		if absf(local.x)<WIDTHS[i]+spread and absf(local.y)<d+spread:
			return true
		if absf(local.x)<OPENINGS[i]*.5+.18+spread and local.y<=-d+spread and local.y>-d-RAMPS[i]-spread:
			return true
	return false
