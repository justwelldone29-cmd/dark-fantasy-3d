extends "res://scripts/FrontierCanopyBase.gd"
## The ridge road from Juniper to Sunwall is an authored pine stand. The
## inherited generator/ground/collisions remain identical outside this small
## strip, even when a chunk is being prepared on a worker thread.

const OUTLINE = preload("res://shaders/sunwall_canopy.gdshader")
const NEEDLES = preload("res://shaders/sunwall_needles.gdshader")
const GREEN_ASSET := "res://art/sunwall_pines/sunwall_trees.res"
const HERO_ASSET := "res://art/sunwall_pines/sunwall_hero.res"
const DISTANCE_ASSET := "res://art/sunwall_pines/sunwall_views.res"
const STUDY := Rect2(-88.5,728.0,106.,127.)
## x: distance across the road (m), y: road station (world z), z: form,
## w: aspect. The raised old trees hold the skyline; shorter sprouts gather
## on the lee side. The three openings between groups are deliberate.
const GROVE: Array[Vector4] = [
	Vector4(-12.1,743.8,0,1.00),Vector4(-17.8,750.1,1,.64),Vector4(-8.3,755.9,0,1.13),
	Vector4(9.8,749.8,1,.78),Vector4(15.7,756.4,1,.58),Vector4(8.7,758.7,2,1.09),
	Vector4(19.5,763.7,1,.69),Vector4(-22.8,763.9,1,.74),Vector4(-12.7,769.4,1,.65),
	Vector4(7.5,775.7,1,.91),Vector4(20.3,779.8,2,.82),Vector4(27.5,773.1,1,.70),
	Vector4(-8.1,783.6,1,.89),Vector4(-13.7,787.9,1,.57),Vector4(-21.0,789.4,0,.96),
	Vector4(-15.3,798.8,2,1.02),Vector4(-8.6,801.0,0,1.14),Vector4(-22.1,804.3,1,.79),
	Vector4(7.7,793.4,2,1.11),Vector4(15.5,797.7,1,.64),Vector4(20.9,804.6,0,.94),
	Vector4(8.9,812.8,1,.74),Vector4(15.8,817.6,1,.59),Vector4(12.6,823.9,0,1.03),
	Vector4(-9.9,820.8,1,.84),Vector4(-18.2,825.3,1,.58),Vector4(-13.1,833.8,2,1.07),
	Vector4(24.4,827.1,2,1.12),Vector4(16.6,837.6,0,.84),Vector4(-27.9,835.3,1,.63),
	Vector4(-24.4,784.1,1,.49),Vector4(20.7,820.8,1,.51),
]
const CLEARINGS: Array[Vector4] = [Vector4(-19.1,773.7,10.6,12.0),Vector4(16.5,786.2,8.0,8.5),
	Vector4(18.9,811.6,8.1,11.0),Vector4(-18.1,843.7,10.4,7.9)]
const HERO_TREES:PackedInt32Array=[0,2,3,5,7,9,12,16,18,21,23,26]

var _types:Dictionary={}
var _focus_trunks:Dictionary={}
var _by_cell:Dictionary={}
var _duplex:Dictionary={}
var _world_cards:MultiMeshInstance3D
var _detailed_tile:Node3D
var _near_by_cell:Dictionary={}
var _focal_by_cell:Dictionary={}
var _hand_count:=0
var _retired:=0
static var _cedar_cards:ArrayMesh
static var _shadow_cards:ArrayMesh
static var _stand_meshes:Array[ArrayMesh]=[]
static var _hero_meshes:Array[ArrayMesh]=[]

static func _road_x(z:float)->float:
	return lerpf(-52.,-20.,clampf((z-709.)/81.,0.,1.)) if z<=790. else lerpf(-20.,-30.,clampf((z-790.)/85.,0.,1.))

static func _from_road(offset:float,z:float)->Vector2:
	return Vector2(_road_x(z)+offset,z)

static func _shade_weight(p:Vector2,salt:float)->float:
	return fposmod(sin(p.x*.23199+p.y*.92773+salt)*9374.3214,1.)

static func _feature(p:Vector2)->bool:
	return STUDY.has_point(p) and absf(p.x-_road_x(p.y))<34.5

func seed_tile(geo:Geo,tile:Vector2i,unit:int,points:PackedVector3Array)->void:
	super.seed_tile(geo,tile,unit,points)
	var start:=Vector2(tile.x*128,Geo.SOUTH+tile.y*128)
	if not STUDY.intersects(Rect2(start,Vector2.ONE*128.)):
		return
	var stock_poses:=poses
	var stock_styles:=styles
	var stock_ranges:=spans
	poses=[]
	styles=PackedColorArray()
	spans={}
	var composed:Array[Dictionary] = []
	for k in GROVE.size():
		var plan:Vector4=GROVE[k]
		var p:=_from_road(plan.x,plan.y)
		var q:=p-start
		# Every proposed berth, including neighbouring tiles' berths in the
		# spacing check, must be away from the original road and house pads.
		if geo.lane(p).x<5.72 or not clear_of_buildings(geo,p):
			continue
		var actual:=q.x>=0. and q.x<128. and q.y>=0. and q.y<128.
		var height:float=surface(points,unit,q) if actual else geo.height(p)
		if height < geo.water_level(p)+.53 or height>175.0:
			continue
		var dx:=geo.height(p+Vector2(.6,0.))-geo.height(p-Vector2(.6,0.))
		var dz:=geo.height(p+Vector2(0.,.6))-geo.height(p-Vector2(0.,.6))
		if Vector2(dx,dz).length()>.78:
			continue
		composed.append({"spot":p,"height":height,"actual":actual,"data":plan,"index":k})
	for row in 4:
		for col in 4:
			var id:=tile*4+Vector2i(col,row)
			var corner:=start+Vector2(col*32,row*32)
			var cell:=Rect2(corner,Vector2.ONE*32.)
			var begin:=poses.size()
			if stock_ranges.has(id):
				var mm:Vector2i=stock_ranges[id]
				for i in range(mm.x,mm.y):
					var base:Transform3D=stock_poses[i]
					var color:Color=stock_styles[i]
					var p:=Vector2(base.origin.x,base.origin.z)
					if not _feature(p):
						poses.append(base)
						styles.append(color)
						continue
					if _opening(p,composed):
						_retired+=1
						continue
					var roll:=_shade_weight(p,.431)
					if roll<.83 and floori(color.r*4.)!=3:
						var role:=1 if roll<.35 else (2 if roll>.69 else 0)
						var scaled:=base.basis.scaled_local(Vector3(.81,lerpf(.72,.93,_shade_weight(p,.951)),.81))
						_mark_look(id,role,Transform3D(scaled,base.origin),color,_shade_weight(p,1.08))
					else:
						poses.append(base)
						styles.append(color)
			for hand in composed:
				var p:Vector2=hand.spot
				if not hand.actual or not cell.has_point(p):
					continue
				var plan:Vector4=hand.data
				var index:int=hand.index
				var role:=int(plan.z)
				var tall:=plan.w
				var width:float=tall*([.91,1.01,.92][role]+.071*cos(index*2.7))
				var yaw:=fposmod(index*2.399963+.42*sin(index*3.12),TAU)
				var xf:=Transform3D(Basis(Vector3.UP,yaw).scaled_local(Vector3(width,tall,width)),
					Vector3(p.x,float(hand.height)-.092,p.y))
				_mark_look(id,role,xf,Color(.125,.25,.5+.16*sin(index*2.17),1.),float(index)/GROVE.size())
				if index in HERO_TREES:_focus_trunks[poses.size()-1]=true
				_hand_count+=1
			if poses.size()>begin:spans[id]=Vector2i(begin,poses.size())

func _opening(p:Vector2,composed:Array[Dictionary])->bool:
	var left:=p.x-_road_x(p.y)
	for q in CLEARINGS:
		var n:=Vector2((left-q.x)/q.z,(p.y-q.y)/q.w)
		if n.length_squared()<1.0 and _shade_weight(p,1.14)<.75:
			return true
	for hand in composed:
		var data:Vector4=hand.data
		var center:Vector2=hand.spot
		var size:=4.55 if data.w>1.0 else 3.78
		if p.distance_squared_to(center)<size*size:
			return true
	return false

func _mark_look(id:Vector2i,kind:int,pose:Transform3D,base:Color,variation:float)->void:
	var i:=poses.size()
	var yaw:=fposmod(pose.basis.orthonormalized().get_euler().y,TAU)/TAU
	_types[i]=Color((kind+.5)/3.,yaw,lerpf(.05,.94,variation*.58+base.b*.42),1.)
	var group:PackedInt32Array=_by_cell.get(id,PackedInt32Array())
	group.append(i)
	_by_cell[id]=group
	poses.append(pose)
	styles.append(base)

func report()->Dictionary:
	return {"styled":_types.size(),"authored":_hand_count,"focal":_focus_trunks.size(),"opened_glade":_retired,
		"physical_trunks":poses.size(),"zones":_by_cell.size()}

func live_report()->Dictionary:
	var total:=0
	var duplicates:=0
	var ids:Dictionary={}
	for cell:Vector2i in _near_by_cell:
		for i:int in _near_by_cell[cell]:
			if ids.has(i):duplicates+=1
			ids[i]=true
			total+=1
	var drawn:=0
	var shadows:=0
	if is_instance_valid(_detailed_tile) and _detailed_tile.visible:
		for item in _detailed_tile.get_children():
			var tier:int=item.get_meta("sunwall_tier")
			if tier in [0,1]:drawn+=item.multimesh.visible_instance_count
			else:shadows+=item.multimesh.visible_instance_count
	return {"expected":total,"drawn":drawn,"shadows":shadows,"duplicates":duplicates}

static func _outline_mesh()->ArrayMesh:
	if _cedar_cards:return _cedar_cards
	var normal_card:=QuadMesh.new()
	normal_card.size=Vector2(15.213333,19.56)
	normal_card.center_offset=Vector3.UP*8.67
	var baked:=ArrayMesh.new()
	baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,normal_card.surface_get_arrays(0))
	var image:Texture2D=load(DISTANCE_ASSET)
	var decal:=ShaderMaterial.new()
	decal.shader=OUTLINE
	decal.set_shader_parameter("baked_views",image)
	baked.surface_set_material(0,decal)
	_cedar_cards=baked
	return _cedar_cards

static func _canopy_shadow()->ArrayMesh:
	if not _shadow_cards:
		_shadow_cards=_outline_mesh().duplicate() as ArrayMesh
		var darkness:=_shadow_cards.surface_get_material(0).duplicate() as ShaderMaterial
		darkness.set_shader_parameter("shadow_mask",true)
		_shadow_cards.surface_set_material(0,darkness)
	return _shadow_cards

static func _individual_mesh(role:int,high:=false)->ArrayMesh:
	var store:Array[ArrayMesh]=_hero_meshes if high else _stand_meshes
	if store.is_empty():
		var source:=load(HERO_ASSET if high else GREEN_ASSET) as PackedScene
		var trees:=source.instantiate()
		for node in trees.get_children():
			var cloned:=node.mesh.duplicate() as ArrayMesh
			var original:StandardMaterial3D=cloned.surface_get_material(1)
			var leaves:=ShaderMaterial.new()
			leaves.shader=NEEDLES
			leaves.set_shader_parameter("needle_color",original.albedo_texture)
			leaves.set_shader_parameter("needle_normal",original.normal_texture)
			leaves.set_shader_parameter("spruce",store.size()==1)
			cloned.surface_set_material(1,leaves)
			store.append(cloned)
		trees.free()
		if high:_hero_meshes=store
		else:_stand_meshes=store
	return store[role]

func install(node:Node3D)->void:
	super.install(node)
	if _types.is_empty():return
	var cards:=MultiMeshInstance3D.new()
	cards.name="SunwallCanopyLOD"
	cards.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cards.visibility_range_end=387.
	cards.extra_cull_margin=16.
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.use_custom_data=true
	batch.mesh=_outline_mesh()
	batch.instance_count=_types.size()
	var r:=0
	for i: int in _types:
		_duplex[i]=r
		var pose:=poses[i]
		batch.set_instance_transform(r,Transform3D(Basis.from_scale(pose.basis.get_scale()),pose.origin-node.position))
		batch.set_instance_custom_data(r,_types[i])
		_hide_legacy(i)
		r+=1
	cards.multimesh=batch
	_world_cards=cards
	node.add_child(cards)

func _hide_legacy(i:int)->void:
	var flag:=styles[i]
	flag.a=0.
	horizon.multimesh.set_instance_custom_data(i,flag)

func _sunwall_impostor(i:int,show_:bool)->void:
	if not is_instance_valid(_world_cards):return
	var style:Color=_types[i]
	style.a=1. if show_ else 0.
	_world_cards.multimesh.set_instance_custom_data(_duplex[i],style)

func _show_card(id:Vector2i,flag:bool)->void:
	super._show_card(id,flag)
	if not _by_cell.has(id):return
	for i:int in _by_cell[id]:_hide_legacy(i)

func trunks(id:Vector2i,node:Node3D)->void:
	super.trunks(id,node)
	if not _by_cell.has(id):return
	# The old function creates all the physical trunks. Remove only the new
	# trees' visual representation from the old visual groups; never their
	# colliders. Worker-thread build has already settled positions on ground.
	var interval:Vector2i=spans[id]
	var groups:Array=[[],[],[],[]]
	for i in range(interval.x,interval.y):
		if not _types.has(i):groups[floori(styles[i].r*4.)].append(poses[i])
	node.set_meta("forest_groups",groups)
	node.set_meta("sunwall_ids",_by_cell[id])

func _emit_groups(node:Node3D)->Node3D:
	var replacement:=Node3D.new()
	replacement.name="SunwallVisibleCrowns"
	node.add_child(replacement)
	var counts:PackedInt32Array=[0,0,0]
	var close:PackedInt32Array=[0,0,0]
	for i:int in _types:
		var kind:=floori(_types[i].r*3.)
		counts[kind]+=1
		if _focus_trunks.has(i):close[kind]+=1
	for tier:int in [0,1,2]:
		for k in counts.size():
			var amount:=counts[k] if tier==0 else close[k]
			if amount<=0:continue
			_add_tier(replacement,k,tier,amount)
	var shadow:=MultiMeshInstance3D.new()
	shadow.name="SunwallCanopySoftShadows"
	shadow.set_meta("sunwall_role",-1)
	shadow.set_meta("sunwall_tier",-1)
	shadow.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	shadow.extra_cull_margin=11.
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.use_custom_data=true
	batch.mesh=_canopy_shadow()
	batch.instance_count=_types.size()
	batch.visible_instance_count=0
	shadow.multimesh=batch
	replacement.add_child(shadow)
	return replacement

func _add_tier(parent:Node3D,kind:int,tier:int,count:int)->void:
	var display:=MultiMeshInstance3D.new()
	display.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if tier==2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	display.name="SunwallPineVariant%d_%d"%[kind,tier]
	display.set_meta("sunwall_role",kind)
	display.set_meta("sunwall_tier",tier)
	display.extra_cull_margin=9.
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.use_colors=true
	batch.mesh=_individual_mesh(kind,tier==1)
	batch.instance_count=count
	batch.visible_instance_count=0
	display.multimesh=batch
	parent.add_child(display)

func detail(id:Vector2i,node:Node3D,d:float)->void:
	super.detail(id,node,d)
	if not _by_cell.has(id):return
	var eye:=node.get_viewport().get_camera_3d()
	var eye_at:=Vector2(eye.global_position.x,eye.global_position.z) if eye else Vector2(INF,INF)
	var now:=PackedInt32Array()
	var previous:PackedInt32Array=node.get_meta("sunwall_detail_ids",PackedInt32Array())
	var hero_now:=PackedInt32Array()
	var hero_last:PackedInt32Array=node.get_meta("sunwall_focal_ids",PackedInt32Array())
	for i:int in _by_cell[id]:
		var origin:=poses[i].origin
		var delta:=Vector2(origin.x,origin.z).distance_squared_to(eye_at) if eye else d*d
		var limit:=37.8 if previous.has(i) else 32.2
		if delta<limit*limit:now.append(i)
		if _focus_trunks.has(i):
			var hero_limit:=21.4 if hero_last.has(i) else 17.8
			if delta<hero_limit*hero_limit:hero_now.append(i)
	if now==previous and hero_now==hero_last:return
	for i:int in _by_cell[id]:
		var shown:=now.has(i)
		if shown!=previous.has(i):_sunwall_impostor(i,not shown)
	node.set_meta("sunwall_detail_ids",now)
	node.set_meta("sunwall_focal_ids",hero_now)
	if now.is_empty():_near_by_cell.erase(id)
	else:_near_by_cell[id]=now
	if hero_now.is_empty():_focal_by_cell.erase(id)
	else:_focal_by_cell[id]=hero_now
	_sync_tile_batches()

func _sync_tile_batches()->void:
	# All twenty-odd meadow subcells in a 128m chunk share one batch per
	# species and LOD. Changing one subcell's visibility only repacks
	# contiguous active references; it never creates another GPU batch.
	if not is_instance_valid(_world_cards):return
	if _near_by_cell.is_empty():
		if is_instance_valid(_detailed_tile):_detailed_tile.hide()
		return
	var holder:Node3D=_world_cards.get_parent()
	if not is_instance_valid(_detailed_tile):_detailed_tile=_emit_groups(holder)
	var now:=PackedInt32Array()
	var hero_now:=PackedInt32Array()
	for id:Vector2i in _near_by_cell:now.append_array(_near_by_cell[id])
	for id:Vector2i in _focal_by_cell:hero_now.append_array(_focal_by_cell[id])
	var offset:=holder.position
	for item in _detailed_tile.get_children():
		var display:MultiMeshInstance3D=item
		var kind:int=item.get_meta("sunwall_role")
		var tier:int=item.get_meta("sunwall_tier")
		var filled:=0
		for i:int in now:
			var style:Color=_types[i]
			if kind<0:
				if hero_now.has(i):continue
				var pose:=poses[i]
				display.multimesh.set_instance_transform(filled,Transform3D(Basis.from_scale(pose.basis.get_scale()),pose.origin-offset))
				display.multimesh.set_instance_custom_data(filled,style)
			elif floori(style.r*3.)==kind:
				if hero_now.has(i)!=(tier>0):continue
				var rooted:=poses[i]
				rooted.origin-=offset
				display.multimesh.set_instance_transform(filled,rooted)
				var tone:=.87+style.b*.21
				display.multimesh.set_instance_color(filled,Color(tone,tone,tone))
			else:continue
			filled+=1
		display.multimesh.visible_instance_count=filled
	_detailed_tile.show()

func release(id:Vector2i,node:Node3D)->void:
	super.release(id,node)
	if _by_cell.has(id):
		for i:int in _by_cell[id]:_sunwall_impostor(i,true)
		_near_by_cell.erase(id)
		_focal_by_cell.erase(id)
		_sync_tile_batches()
