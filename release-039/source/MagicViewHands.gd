extends "res://scripts/MagicViewHandsRig.gd"
## Presentation-only adjustment. Each palm and its effect keep their existing
## anchor and world transform, so spell origins and touch inputs don't move.
const HAND_MAGNIFICATION := 1.43
var _presentation: Array = []

func _process(delta: float) -> void:
	for original in _presentation:
		if is_instance_valid(original[0]):
			original[0].transform = original[1]
		if is_instance_valid(original[2]):
			original[2].scale = original[3]
	_presentation.clear()
	super._process(delta)
	if not is_instance_valid(player) or not player.first or not is_instance_valid(layer) or not layer.visible:
		return
	for limb in limbs:
		var hand_root: Node3D = limb["root"]
		var anchor: Node3D = limb["palm"]
		if not is_instance_valid(hand_root) or not is_instance_valid(anchor):
			continue
		var pose := hand_root.transform
		var anchor_scale := anchor.scale
		_presentation.append([hand_root, pose, anchor, anchor_scale])
		var pivot := anchor.position
		hand_root.transform = Transform3D(
			pose.basis.scaled_local(Vector3.ONE * HAND_MAGNIFICATION),
			pose.origin + pose.basis * (pivot * (1.0 - HAND_MAGNIFICATION))
		)
		anchor.scale = anchor_scale / HAND_MAGNIFICATION
