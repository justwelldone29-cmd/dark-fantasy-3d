extends "res://scripts/HighlandUnderstoryBase.gd"
## Preserve the chunk seeds and all positions other than the small door and
## cabin footprints. Filtering occurs after generation, before batch storage.

const FOOTPRINTS=preload("res://scripts/WillowRoomFootprints.gd")

func _batch(root:Node3D,title:String,mesh:Mesh,positions:Array[Transform3D],
	colors:PackedColorArray,dist:float,shadows:=false)->void:
	var spread:=.43 if title in ["ForestFerns","MeadowShrubs","Deadwood","MossBoulder"] else .22
	var first_cut:=-1
	for i in positions.size():
		if FOOTPRINTS.cabin_or_ramp(positions[i].origin,spread):
			first_cut=i
			break
	if first_cut<0:
		super._batch(root,title,mesh,positions,colors,dist,shadows)
		return
	var kept: Array[Transform3D] = []
	var tints:=PackedColorArray()
	for i in positions.size():
		if i>=first_cut and FOOTPRINTS.cabin_or_ramp(positions[i].origin,spread):
			continue
		kept.append(positions[i])
		if not colors.is_empty(): tints.append(colors[i])
	super._batch(root,title,mesh,kept,tints,dist,shadows)
