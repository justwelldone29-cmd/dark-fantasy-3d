extends "res://scripts/BeaconShrineCore.gd"
## Keep the original Moon/Sun shrine intact; its side path is optional.
const BellTrail = preload("res://scripts/BeaconBellTrail.gd")
var bell_trail: Node3D
var plaque: Label3D

func _marker_plaque() -> void:
	super._marker_plaque()
	# The original wide line intersected the stone from some approach angles.
	var count := get_child_count()
	if count <= 0: return
	for i in range(count - 1, -1, -1):
		var candidate := get_child(i) as Label3D
		if not candidate or candidate.text != "ЛУНА · СОЛНЦЕ": continue
		plaque = candidate
		plaque.pixel_size = 0.0032
		plaque.position.z -= 0.019
		break

func install_bell_trail(found: bool, restored: bool) -> void:
	if is_instance_valid(bell_trail):
		return
	bell_trail = BellTrail.new()
	add_child(bell_trail)
	bell_trail.install(way, found, restored)

func beacon_point(action: String) -> Vector3:
	if action in ["beacon_bell", "beacon_tongue"] and is_instance_valid(bell_trail):
		return bell_trail.action_point(action)
	return super.beacon_point(action)

func append_beacon_points(list: Array) -> void:
	super.append_beacon_points(list)
	if is_instance_valid(bell_trail):
		bell_trail.append_points(list)

func use_beacon(action: String) -> String:
	if action in ["beacon_bell", "beacon_tongue"] and is_instance_valid(bell_trail):
		return bell_trail.use(action)
	return super.use_beacon(action)
