extends "res://scripts/HighlandHamletBase.gd"
## Willow Ford: visitable buildings in place of three solid-front cabins.
## The inherited build still owns the original creek, mill, settlement gate,
## quest/waystone approaches, residents, and their paths. The sawmill changes render geometry only.

const FOOTPRINTS=preload("res://scripts/WillowRoomFootprints.gd")
const MILL_ARCH = preload("res://scripts/WillowMillArchitecture.gd")
const HEARTH=preload("res://shaders/willow_hearth.gdshader")
const CAPTION: PackedStringArray = ["Дом лесника", "Травница", "Столярная"]
const IDS: PackedStringArray = ["forester", "herbalist", "carpenter"]
const WIDTHS=FOOTPRINTS.WIDTHS
const DEPTHS=FOOTPRINTS.DEPTHS
const EAVES: PackedFloat32Array = [2.91, 2.72, 2.95]
const OPENINGS=FOOTPRINTS.OPENINGS
const LINTEL: float = 2.29
const ROOM_RUG := "rug"
const ROOM_CLAY := "clay"
const STUD: Array[Color] = [Color("#8b795f"), Color("#705538"), Color("#82745e")]
const WOOD_OLD: Color = Color("#a39b85")
const FLOOR_TONE: Color = Color("#b7a990")

var room_frames: Array[Dictionary] = []
var room_surfaces: Dictionary = {}
var room_materials: Dictionary = {}
var hearth_at: PackedVector3Array = []
var cascade_stamped := false
var mill_arch: RefCounted

func build(world: Node3D) -> void:
	if not room_frames.is_empty():
		return
	super.build(world)
	_finish_room_surfaces()
	_fire_bath()

func _process(delta: float) -> void:
	# The inherited streamer stops ticking this old region below z=141.
	# Also hide the facade for a direct travel from the ford back to the pass.
	var player: CharacterBody3D = land.magic.player if is_instance_valid(land) else null
	if is_instance_valid(player):
		var pos:=player.global_position
		var distance_sq:=Vector2(pos.x,pos.z).distance_squared_to(ENTRY)
		if not cascade_stamped and distance_sq<67.*67.:
			_stamp_cascade_ferns()
		if distance_sq>136.*136.:
			if visible:hide()
			return
	super._process(delta)

	if is_instance_valid(mill_arch) and visible and distance_to_mill_screen():
		mill_arch.sync_to_wheel()

func distance_to_mill_screen() -> bool:
	var cam := get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_squared_to(frame_mill_origin) < 38.0 * 38.0

var frame_mill_origin := Vector3.ZERO

func _sawmill() -> void:
	_site(Vector2(-22.8,273.64),-.04,.25)
	var mill_frame := frame
	frame_mill_origin = frame.origin
	# Same transformed shapes, sizes, and creation order as the inherited mill.
	barrier(Vector3(0,-.22,0),Vector3(5.18,.62,5.55))
	barrier(Vector3(0,.15,0),Vector3(5.06,.22,5.48))
	for x: float in [-2.26,2.26]:
		for z: float in [-2.50,2.50]:
			barrier(Vector3(x,1.52,z),Vector3(.32,3.0,.30))
	for i in 12:
		barrier(Vector3(0,.29+i*.21,2.48),Vector3(4.62,.186,.235))
	barrier(Vector3(0,.63,-.44),Vector3(2.94,.26,1.16))
	mill_arch=MILL_ARCH.new()
	mill_arch.make_shed(self,mill_frame)
	_text("Водяная мельница",Vector3(0,2.78,-2.759),24)
	_lamp(Vector3(-2.22,2.55,-2.60),.90,true)
	_mill_power(mill_frame)
	mill_arch.link_wheel(wheel)
	frame=Transform3D.IDENTITY

func _wheel(mill_frame: Transform3D, axle: Vector3) -> void:
	wheel=Node3D.new()
	wheel.name="WillowWaterWheel"
	wheel.transform=mill_frame*Transform3D(Basis.IDENTITY,axle)
	add_child(wheel)
	mill_arch.make_wheel(wheel)

func _stamp_cascade_ferns() -> void:
	# Cascade is streamed independently and may appear after the hamlet.
	# Preserve its script, materials, seeds and all positions off the two
	# affected terrace patches. This runs once, before the rooms are visited.
	var cascade: Node = land.get_node_or_null("WillowCascade")
	if cascade==null or cascade.get_child_count()==0:
		return
	cascade_stamped=true
	for node in cascade.get_children():
		if not (node is MultiMeshInstance3D and str(node.name).begins_with("WillowFernBank")):
			continue
		var fern:MultiMeshInstance3D=node
		var original:=fern.multimesh
		var keep:=PackedInt32Array()
		for i in original.instance_count:
			var t:=original.get_instance_transform(i)
			var spread:=maxf(.42,t.basis.x.length()*.54)
			if not FOOTPRINTS.cabin_or_ramp(fern.to_global(t.origin),spread):
				keep.append(i)
		if keep.size()==original.instance_count:
			continue
		var beds:=MultiMesh.new()
		beds.transform_format=MultiMesh.TRANSFORM_3D
		beds.use_colors=original.use_colors
		beds.use_custom_data=original.use_custom_data
		beds.mesh=original.mesh
		beds.instance_count=keep.size()
		for j in keep.size():
			beds.set_instance_transform(j,original.get_instance_transform(keep[j]))
			if beds.use_colors:
				beds.set_instance_color(j,original.get_instance_color(keep[j]))
			if beds.use_custom_data:
				beds.set_instance_custom_data(j,original.get_instance_custom_data(keep[j]))
		fern.multimesh=beds

func cabin_visit_data() -> Array[Dictionary]:
	# Exposed for gameplay smoke tests; cannot mutate the game's route data.
	return room_frames.duplicate(true)

func _collection(id: String, mesh: Mesh, poses: Array, mat: Material, limit: float) -> MultiMeshInstance3D:
	if id in ["FordRoughGrass","FordBankFerns","FordBrokenWillow"] or id.begins_with("FordRiverStones"):
		var outside_only: Array = []
		var buffer := .44 if id=="FordBankFerns" else .23
		for pose in poses:
			if not FOOTPRINTS.cabin_or_ramp(pose.origin,buffer):
				outside_only.append(pose)
		return super._collection(id,mesh,outside_only,mat,limit)
	return super._collection(id,mesh,poses,mat,limit)

func _cabin(p: Vector2, yaw: float, cabin_style: int) -> void:
	var w: float = WIDTHS[cabin_style]
	var d: float = DEPTHS[cabin_style]
	var e: float = EAVES[cabin_style]
	var clear: float = OPENINGS[cabin_style]
	var front: float = -d
	var rotation := Basis(Vector3.UP,yaw)
	# Seat the only new floor just above the highest sampled terrain, including
	# corners. Align the entrance ramp to the existing walkable surface.
	var floor_height := _terrain(p)
	for i in 5:
		for j in 5:
			var sample := rotation * Vector3((i*.5-1.)*w*.96,0.,(j*.5-1.)*d*.96)
			floor_height=maxf(floor_height,land.surface_height(p.x+sample.x,p.y+sample.z))
	floor_height += .112
	frame=Transform3D(rotation,Vector3(p.x,floor_height,p.y))
	var new_room := frame
	_ground_sill(w,d,cabin_style)
	_walls_and_opening(w,d,e,clear,cabin_style)
	_pitched_roof(w,d,e,cabin_style)
	_doors(clear,front,cabin_style)
	var outer := _walk_in(front,clear,cabin_style)
	room_frames.append({
		"id": IDS[cabin_style], "frame": new_room, "width": w, "depth": d,
		"clear_width": clear, "clear_height": LINTEL, "floor_y": floor_height,
		"door_z": front, "ramp_out": outer, "inside": Vector3(0.,0.,.75),
		"outside": Vector3(0.,0.,outer-.38),
	})
	_chimney_inside(w,d,e,cabin_style)
	if cabin_style == 0:
		_forester_veranda(w,d,e)
		_forester_room(w,d)
	elif cabin_style == 1:
		_herb_veranda(w,d,e)
		_herb_room(w,d)
	else:
		_joiner_veranda(w,d,e)
		_joiner_room(w,d)
	# The inherited lamp priority applies to the actual fixture visual. One
	# local non-shadowing warm fill at the hearth keeps the open room readable.
	_cabin_lantern(Vector3(-w*.54,2.12,d*.34),cabin_style)
	frame=Transform3D.IDENTITY
	if cabin_style == 1:
		_garden(p + Vector2(3.9,1.8)) # original herbalist's beds unchanged
	frame=Transform3D.IDENTITY

func _ground_sill(w: float,d:float,st:int)->void:
	# Single floor collider, actual wooden surface deck, irregular exposed base.
	barrier(Vector3(0.,-.135,0.),Vector3(w*2.045,.27,d*2.045))
	_deck_boards(w,d,st)
	for side: int in [-1,1]:
		for i in range(ceili(d*2./.62)):
			var z:=lerpf(-d+.21,d-.20,(i+.47)/maxf(1.,ceilf(d*2./.62)))
			var y:=-.27 + .047*sin(i*2.51+side*2.7+st)
			var s:=Vector3(.34+.046*cos(i*2.6),.61+.083*sin(i*4.1),.59+.079*cos(i*1.52))
			hew(Vector3(side*(w-.036),y,z),s,ROCK,RUBBLE,false,Vector3(.047*sin(i*3.1),.09*cos(i*1.3),.036*sin(i*1.9)))
		for i in range(ceili(w*2./.53)):
			var x:=lerpf(-w+.16,w-.16,(i+.40)/maxf(1.,ceilf(w*2./.53)))
			hew(Vector3(x,-.25+.044*sin(i*3.18+st),side*(d+.044)),Vector3(.545,.565+.07*sin(i*2.1),.32),ROCK,RUBBLE)
	# A lip of gray local stone hides any visible terrain seam, never a step
	# through the central opening.
	hew(Vector3(0.,-.11,d-.07),Vector3(w*1.91,.175,.42),STONE,RUBBLE)

func _deck_boards(w:float,d:float,st:int)->void:
	_quad("planks",Vector3(-w,-.006,-d),Vector3(-w,-.006,d),Vector3(w,-.006,d),Vector3(w,-.006,-d),
		Vector3.UP,FLOOR_TONE.darkened(.54),Vector2(.58,.42))
	var count:=ceili(w*2./.31)
	for i in count:
		var x:=lerpf(-w,w,i/float(count))
		var nx:=lerpf(-w,w,(i+1)/float(count))
		if i>0:x+=.019*sin(i*1.67+st)
		if i+1<count:nx+=.019*sin((i+1)*1.67+st)
		var jitter:=.54*sin(i*2.87+st)
		var spans:PackedFloat32Array=[-d,-d*.28+jitter,d*.36+jitter*.71,d]
		for k in range(3):
			var z:=spans[k]+.007
			var zz:=spans[k+1]-.007
			var y:=.007+.005*sin(i*3.17+k)
			var d0:=.087*sin(i*2.13)+.074
			var d1:=d0+(nx-x)*.47
			var t:=.74+.11*sin(k*1.89+i*2.61)
			var zn:=d*.12+z*t+sin(i+st)*.13
			var zn2:=zn+(zz-z)*t
			var color:=FLOOR_TONE.lightened(.14*sin(i*2.44+k*3.19+st))
			var a:=Vector3(x+.006,y,z)
			var b:=Vector3(nx-.006,y,z)
			var c:=Vector3(nx-.006,y,zz)
			var dd:=Vector3(x+.006,y,zz)
			var persp:=Vector2(d0,zn)
			var upright:=Vector2(d1,zn)
			_tri("planks",a,b,c,Vector3.UP,color,persp,upright,Vector2(d1,zn2))
			_tri("planks",a,c,dd,Vector3.UP,color,persp,Vector2(d1,zn2),Vector2(d0,zn2))

func _walls_and_opening(w:float,d:float,e:float,clear:float,st:int)->void:
	var z:=-d
	var mat:="plaster" if st==1 else "planks"
	var warm:=Color("#ddc9a9") if st==1 else (Color("#b7a58d") if st==0 else Color("#95836c"))
	var tint:=warm
	for side: int in [-1,1]:
		var x:=side*w
		barrier(Vector3(x,e*.5,0.),Vector3(.229,e,d*2.))
		_panel(mat,Vector3(x,e*.5,0.),Vector3(.192,e,d*2.04),tint,Vector3.ZERO,Vector2(.41,.44))
		var panel_mid:=side*(w+clear*.5)*.5
		var panel_w:=w-clear*.5
		barrier(Vector3(panel_mid,e*.5,z),Vector3(panel_w,e,.28))
		_panel(mat,Vector3(panel_mid,e*.5,z),Vector3(panel_w+.016,e,.244),tint,Vector3.ZERO,Vector2(.41,.44))
		# Uneven blackened timber and hand-set plinth stones under the infill.
		for zz in [-d,d]:
			hew(Vector3(x,e*.46,zz),Vector3(.26,e*.99,.28),BEAM,HEWN,false,Vector3(.007*st,.08*side,.010*side))
		for y in [.18,e-.11]:
			hew(Vector3(x,y,0.),Vector3(.195,.22,d*2.17),BEAM,HEWN)
		for y in [.17,e-.12]:
			hew(Vector3(panel_mid,y,z-.147),Vector3(panel_w+.056,.21,.17),BEAM,HEWN)
		hew(Vector3(side*(clear*.5+.086),LINTEL*.51,z-.105),Vector3(.15,LINTEL*.989,.28),BEAM,HEWN)
		var façade_x:=side*lerpf(clear*.5,w,.56)
		var window_y:=1.52 if st!=2 else 1.64
		_window(Vector3(façade_x,window_y,z-.133),st==1)
		if st==1:
			_shutter_paint(Vector3(façade_x,window_y,z-.196),side)
		if st==2:
			for row in 3:
				for i in 6:
					var ax:=lerpf(clear*.5+.121,w-.105,(i+.42+.29*(row%2))/6.)*side
					hew(Vector3(ax,.15+row*.27+.033*sin(i*3.4+side+row),z-.144),
						Vector3(.32+.052*sin(i*2.9),.29+.048*cos(i*2.8),.22),ROCK,RUBBLE,
						false,Vector3(.034*sin(i),.16*sin(i),.047*side))
			for row in 5:
				var y:=1.01+row*.282
				hew(Vector3(panel_mid,y,z-.168),Vector3(panel_w+.045,.118,.074),BEAM,HEWN,
					false,Vector3(0.,0.,.016*cos(row*3.4)))
		# Under-eave vertical/horizontal weatherboards differ by cabin.
		if st==0:
			for row in 9:
				hew(Vector3(x*1.016,.26+row*.262,d*.18),Vector3(.13,.135,d*1.58+.084*sin(row*2.)),WOOD,HEWN,false,Vector3(.0025*cos(row),0.,0.))
		elif st==1:
			for dz in [-d*.52,d*.43]:
				_beam3(Vector3(x*1.024,.31,dz-.66),Vector3(x*1.024,e-.17,dz+.64),.122,.132,BEAM)
		else:
			for row in 3:
				for n in range(7):
					var zz:=lerpf(-d+.25,d-.25,(n+.43+.19*(row%2))/7.)
					hew(Vector3(x+.14*side,.21+row*.30+.04*sin(n*3.3),zz),Vector3(.235,.34,d*.276),ROCK,RUBBLE,false,Vector3(.048*sin(n),.13*cos(n*2.8),.035))
	barrier(Vector3(0.,e*.5,d),Vector3(w*2.,e,.27))
	_panel(mat,Vector3(0.,e*.5,d),Vector3(w*2.028,e,.23),warm.darkened(.13),Vector3.ZERO,Vector2(.39,.46))
	for x in [-w*.52,0.,w*.47]:
		_beam3(Vector3(x,.23,d+.145),Vector3(x+.048*sin(x+st),e-.13,d+.14),.128,.128,BEAM)
	barrier(Vector3(0.,(LINTEL+e)*.5,z),Vector3(clear+.05,e-LINTEL,.265))
	_panel(mat,Vector3(0.,(LINTEL+e)*.5,z),Vector3(clear+.057,e-LINTEL,.245),tint,Vector3.ZERO,Vector2(.42,.42))
	hew(Vector3(0.,LINTEL+.104,z-.156),Vector3(clear+.40,.206,.211),BEAM,HEWN,false,Vector3(.003,0.,-.013*st))
	# Keep the front doorway naturally shaded without a whole-house occluder.
	if st==1:
		_beam3(Vector3(-w+.12,.23,z-.173),Vector3(-clear*.63,e-.23,z-.169),.127,.146,BEAM)
		_beam3(Vector3(w-.13,.24,z-.167),Vector3(clear*.62,e-.21,z-.166),.136,.129,BEAM)

func _pitched_roof(w:float,d:float,e:float,st:int)->void:
	var peak: float = e+[2.44,1.82,1.37][st]
	var peak_x: float = [-.52,.32,-.22][st]
	var mat := "thatch" if st==0 else "planks"
	var roof_tint := Color("#a19b6b") if st==0 else (Color("#788676") if st==1 else Color("#807469"))
	var z_from:float = -d-[.69,.55,.49][st]
	var z_to:float = d+[.53,.39,.61][st]
	for side: int in [-1,1]:
		for band in 8:
			for section in 13:
				var ra:=float(band)/8.
				var rb:=float(band+1)/8.
				var za:=lerpf(z_from,z_to,section/13.)
				var zb:=lerpf(z_from,z_to,(section+1)/13.)
				var a:=_roof_peg(w,e,peak,peak_x,ra,za,side,st)
				var b:=_roof_peg(w,e,peak,peak_x,ra,zb,side,st)
				var c:=_roof_peg(w,e,peak,peak_x,rb,zb,side,st)
				var dt:=_roof_peg(w,e,peak,peak_x,rb,za,side,st)
				var color:=roof_tint.lightened(.061*cos(section*2.91+band*.7))
				color=color.darkened(.085*ra)
				_roof_quad(mat,a,b,c,dt,Vector3.UP,color,ra,rb,za,zb)
				# Closed roof planks seen from the porch and room. Light must not
				# leak through the shelter just because roofing is one-sided.
				var thickness: float = [.187,.102,.107][st]
				var under:=Vector3.UP*thickness
				_roof_quad("planks",a-under,b-under,c-under,dt-under,Vector3.DOWN,
					Color("#756656").lightened(.041*sin(section*1.76)),ra,rb,za,zb)
		var edge: float=[.26,.15,.13][st]
		for section in 13:
			var za:=lerpf(z_from,z_to,section/13.)
			var zb:=lerpf(z_from,z_to,(section+1)/13.)
			var a:=_roof_peg(w,e,peak,peak_x,1.,za,side,st)
			var b:=_roof_peg(w,e,peak,peak_x,1.,zb,side,st)
			var ea:=a-Vector3.UP*(edge+.035*sin(section*2.7))
			var eb:=b-Vector3.UP*(edge+.035*sin((section+1)*2.7))
			_roof_quad(mat,a,b,eb,ea,Vector3.RIGHT*side,roof_tint.darkened(.28),1.,1.16,za,zb)
		for z in [z_from,z_to]:
			for band in 6:
				var t:=band/6.
				var u:=(band+1)/6.
				var a:=_roof_peg(w,e,peak,peak_x,t,z,side,st)
				var b:=_roof_peg(w,e,peak,peak_x,u,z,side,st)
				# Closed cut end and segmented rafter follow the profile, rather
				# than letting the sky show between gable and support.
				_quad(mat,a,b,b-Vector3.UP*edge,a-Vector3.UP*edge,Vector3.BACK*signf(z),roof_tint.darkened(.13),Vector2(.59,.53))
				_beam3(a-Vector3.UP*(edge+.066),b-Vector3.UP*(edge+.066),.111 if st==0 else .132,.155,BEAM)
		var eave:=_roof_peg(w,e,peak,peak_x,1.,z_from,side,st)
		var end:=_roof_peg(w,e,peak,peak_x,1.,z_to,side,st)
		_beam3(eave-Vector3.UP*.22,end-Vector3.UP*.22,.115,.143,BEAM)
		var va:=_roof_peg(w,e,peak,peak_x,.0,0.,side,st)
		var vb:=_roof_peg(w,e,peak,peak_x,1.,0.,side,st)
		shadow_roof(va,vb,z_to-z_from)
	# Distinct overhang and silhouette at each gable. No physical collider
	# below its normal roof limit; roof shadows are separate coarse pieces.
	for z in [-d,d]:
		var roof_side:=signf(z)
		var cap:=_roof_peg(w,e,peak,peak_x,0.,z,1,st)
		_close_gable(w,e,peak,peak_x,z,st)
		_beam3(Vector3(peak_x,e-.11,z+roof_side*.11),cap+Vector3.BACK*roof_side*.11,.128,.139,BEAM)
		_beam3(Vector3(-w*.95,e-.08,z+roof_side*.10),cap+Vector3.BACK*roof_side*.10,.141,.15,BEAM)
		_beam3(Vector3(w*.94,e-.08,z+roof_side*.112),cap+Vector3.BACK*roof_side*.112,.152,.14,BEAM)
		if st==0:
			_beam3(cap+Vector3(0.,-.46,roof_side*.30),cap+Vector3(-.36,.40,roof_side*.38),.167,.116,BEAM)
			_beam3(cap+Vector3(.13,-.42,roof_side*.37),cap+Vector3(.41,.31,roof_side*.41),.145,.124,BEAM)
		elif st==2:
			_vent(cap-Vector3(0.,.57,-roof_side*.162))
	for i in 7:
		var a:=_roof_peg(w,e,peak,peak_x,0.,lerpf(z_from,z_to,i/7.),1,st)
		var b:=_roof_peg(w,e,peak,peak_x,0.,lerpf(z_from,z_to,(i+1)/7.),1,st)
		_beam3(a+Vector3.UP*.036,b+Vector3.UP*.034,.13,.134,BEAM if st!=0 else WOOD)
	# Inside purlins and rafters read from the doorway, under all three roofs.
	for zz in [-d*.73,.04,d*.74]:
		_beam3(Vector3(-w+.091,e-.21,zz),Vector3(w-.09,e-.22,zz),.15,.18,BEAM)
		_beam3(Vector3(-w+.11,e-.2,zz),Vector3(peak_x,peak-.22,zz),.11,.12,WOOD)
		_beam3(Vector3(w-.11,e-.22,zz),Vector3(peak_x,peak-.22,zz),.11,.12,WOOD)

func _close_gable(w:float,e:float,peak:float,rx:float,z:float,st:int)->void:
	# A solid gable has an inward face as well as cladding. It follows the
	# curved roof, and overlaps the underside rather than leaving a sky slit.
	var mat:="plaster" if st==1 else "planks"
	var tone:=Color("#c7b28f") if st==1 else WOOD_OLD
	var exterior:=Vector3.BACK*signf(z)
	for side: int in [-1,1]:
		var a:=_roof_peg(w,e,peak,rx,0.,z,side,st)-Vector3.UP*.046
		for i in 8:
			var b:=_roof_peg(w,e,peak,rx,(i+1)/8.,z,side,st)-Vector3.UP*.046
			var cut:float=side*w
			var last:=b.x*side>=w
			if last:
				b.y=lerpf(a.y,b.y,(cut-a.x)/(b.x-a.x))
				b.x=cut
			var floor_a:=Vector3(a.x,e-.11,z)
			var floor_b:=Vector3(b.x,e-.11,z)
			for skin in [-1.,1.]:
				var inset:Vector3=exterior*skin*.091
				var col:=tone if skin>0. else tone.darkened(.17)
				_quad(mat,floor_a+inset,floor_b+inset,b+inset,a+inset,exterior*skin,col,Vector2(.44,.46))
			a=b
			if last:
				break

func _roof_peg(w:float,e:float,peak:float,rx:float,t:float,z:float,side:int,st:int)->Vector3:
	var dangle:=sin(z*1.49+side*.77+st)
	var x_end: float = side*(w+[.61,.45,.53][st]+(side*.078)+dangle*.036)
	var end_y:float = e+[ -.15, -.102, -.12][st]+side*.07+.015*sin(z*2.46+st)
	var h:float = lerpf(peak+.068*sin(z*.58+st),end_y,t)+sin(t*PI)*([.19,.052,.086][st])-.035*dangle*pow(t,5.)
	var edge_drift:float = (.08*sin(z*2.72+side*.3)+.025*sin(z*5.7))*pow(t,6.)
	return Vector3(lerpf(rx,x_end,t)+edge_drift,h,z)

func _shadow_pos(center:Vector3,angle:float,size:Vector3)->void:
	awning_planes.append(frame*Transform3D(Basis(Vector3.BACK,angle).scaled_local(size),center))

func shadow_roof(a:Vector3,b:Vector3,long:float)->void:
	var d:=b-a
	_shadow_pos((a+b)*.5-Vector3.UP*.078,atan2(d.y,d.x),Vector3(d.length(),.119,long))

func _walk_in(front:float,clear:float,st:int)->float:
	var offset: float = FOOTPRINTS.RAMPS[st]
	var out:=front-offset
	var points:=PackedVector3Array()
	for i in range(5):
		var z:=lerpf(out,front+.18,i/4.)
		var t:=float(i)/4.
		var q:=frame*Vector3(0.,0.,z)
		var terrain: float = land.surface_height(q.x,q.z)-frame.origin.y
		var original_afar:=frame*Vector3(0.,0.,out)
		var roadbed:float = land.surface_height(original_afar.x,original_afar.z)-frame.origin.y+.024
		var h:=lerpf(roadbed,.012,t)
		if i<4:
			h=maxf(h,terrain+.026)
		points.append(Vector3(0.,h,z))
	var width := clear + .32
	for i in range(4):
		var a:=points[i]
		var b:=points[i+1]
		var diff:=b-a
		var rise:=-atan2(diff.y,diff.z)
		var n:=Basis(Vector3.RIGHT,rise)*Vector3.UP
		# Visual planks or worn flat masonry and a continuous invisible deck
		# whose collision surface follows the visible pitch.
		var center:=(a+b)*.5 - n*.081
		var prev:=frame
		frame*=Transform3D(Basis(Vector3.RIGHT,rise),center)
		barrier(Vector3.ZERO,Vector3(width,.162,diff.length()+.050))
		frame=prev
		if st==1:
			_quad("plaster",a-Vector3.RIGHT*width*.48,b-Vector3.RIGHT*width*.49,
				b+Vector3.RIGHT*width*.48,a+Vector3.RIGHT*width*.49,Vector3.UP,Color("#8c8580"),Vector2(.73,.67))
			var original:=frame
			frame*=Transform3D(Basis(Vector3.RIGHT,rise),center)
			for k in 5:
				var at:=Vector3(-width*.403 + k*width*.202,.039+.024*sin(i*2.9+k*.76),.027*sin(k*2.3))
				hew(at,Vector3(width*.217+.038*cos(k*2.6),.097,diff.length()*.79+.05),ROCK,RUBBLE,
					false,Vector3(.019*cos(k),.073*sin(k*2.3+i),.018*cos(i+k)))
			frame=original
		else:
			var aa:=a+Vector3.RIGHT*.023*sin(i*2.47)+Vector3.UP*.004
			var bb:=b+Vector3.RIGHT*.022*cos(i*.71)+Vector3.UP*.007
			_quad("planks",aa-Vector3.RIGHT*width*.48,bb-Vector3.RIGHT*width*.49,
				bb+Vector3.RIGHT*width*.48,aa+Vector3.RIGHT*width*.5,Vector3.UP,
				FLOOR_TONE.darkened(.19).lightened(.061*cos(i*2.7)),Vector2(.67,.54))
			var tr:=Vector3(0.,-.021,.039)
			var m:=(a+b)*.5
			_beam3(m+tr-Vector3.RIGHT*width*.50,m+tr+Vector3.RIGHT*width*.48,.090,.098,BEAM)
		for side in [-1,1]:
			hew(center+Vector3(side*(width*.52),-.046,0.),
				Vector3(.21,.288,diff.length()),ROCK,RUBBLE,false,Vector3(rise,.028*side,0.))
	hew(Vector3(0.,-.051,front+.038),Vector3(clear,.105,.211),BEAM,HEWN)
	return out

func _doors(clear:float,z:float,st:int)->void:
	if st==2:
		_door_leaf(-1.,clear*.5+.07,z,clear*.47,-1.69,st)
		_door_leaf(1.,clear*.5+.07,z,clear*.47,1.69,st)
	else:
		_door_leaf(-1.,clear*.5+.065,z,clear*.93,-1.67,st)

func _door_leaf(side:float,off:float,z:float,span:float,yaw:float,st:int)->void:
	var old:=frame
	frame*=Transform3D(Basis(Vector3.UP,yaw),Vector3(side*off,.03,z+.02))
	var mid:=-side*span*.50
	barrier(Vector3(mid,LINTEL*.453,0.),Vector3(span,2.03,.095))
	for i in 8:
		var pos:=-side*span*(i+.50)/8.
		hew(Vector3(pos,1.028,.00),Vector3(span/8.+.009,2.058+.042*sin(i*2.38),.093),WOOD,HEWN)
	for h in [.31,1.71]:
		hew(Vector3(mid,h,.056),Vector3(span+.013,.139,.059),BEAM,HEWN)
		hew(Vector3(mid*.58,h,-.064),Vector3(span*.69,.059,.03),IRON,HEWN)
	_beam3(Vector3(-side*.107,.37,.056),Vector3(-side*(span-.074),1.67,.054),.10,.10,BEAM)
	hew(Vector3(-side*(span-.15),1.03,-.076),Vector3(.14,.125,.095),IRON,HEWN)
	for p in [.31,1.71]:piece(Vector3(0.,p,.025),Vector3(.092,.16,.092),IRON,false,Vector3.ZERO,1)
	frame=old

func _chimney_inside(w:float,d:float,e:float,st:int)->void:
	var x: float = [w*.58,-w*.58,w*.61][st]
	var z:=d*.54
	var rise:float=[2.50,1.86,1.51][st]
	var top:=e+rise*.78+.61
	var stack:=Vector3(x,(top+1.86)*.5,z-d*.27)
	# Fieldstone chimney top, seam lines break its verticality. Inside there
	# is an actual hearth opening because the back firebox is structured.
	var h:float = top-1.86
	hew(stack,Vector3(.90,h,.875),STONE,DRESSED,false,Vector3(.014,.017,-.021*st))
	for i in range(ceili(h/.29)):
		var y:=lerpf(1.93,top-.116,(i+.44)/maxf(1.,ceilf(h/.29)))
		for side in [-1.,1.]:
			hew(Vector3(x+side*.44,y,stack.z+.038*sin(i)),Vector3(.14,.197,.84+.078*cos(i*2.19)),ROCK,RUBBLE,false,Vector3(.017*sin(i),.04*i,0.))
	hew(Vector3(x,top+.051,stack.z),Vector3(1.05,.14,1.01),ROCK,RUBBLE)
	hew(Vector3(x,top+.137,stack.z),Vector3(.48,.04,.48),IRON,DRESSED)
	_flue(Vector3(x,top+.15,stack.z))
	hew(Vector3(x,.09,stack.z),Vector3(1.34,.18,1.19),ROCK,RUBBLE)
	barrier(Vector3(x,.72,stack.z+.134),Vector3(1.25,1.57,.82))
	for side in [-1.,1.]:
		for i in 4:
			hew(Vector3(x+side*.48,.18+i*.342,stack.z-.47),Vector3(.41,.363,.43),ROCK,RUBBLE,false,Vector3(.019*sin(i),.038*cos(i),0.))
	hew(Vector3(x,1.55,stack.z-.41),Vector3(1.44,.307,.64),STONE,DRESSED)
	hew(Vector3(x,1.79,stack.z-.401),Vector3(1.48,.146,.66),BEAM,HEWN)
	hew(Vector3(x,.285,stack.z-.49),Vector3(.63,.092,.40),IRON,HEWN)
	# Charcoal-dark back and shaped side walls lend the hearth actual depth.
	_panel("plaster",Vector3(x,.874,stack.z+.024),Vector3(.78,1.10,.131),Color("#49413d"),
		Vector3(0.,.035*cos(st),0.),Vector2(.59,.62))
	hearth_at.append(frame*Vector3(x,.563,stack.z-.563))
	for j in 4:
		hew(Vector3(x-.24+j*.16,.353,stack.z-.548),Vector3(.15,.16,.34),WOOD,HEWN,false,Vector3(.03*j,.10*cos(j),-.14))
		var glint:=Vector3(x-.20+j*.145,.423+.033*sin(j),stack.z-.569)
		hew(glint,Vector3(.070,.046,.069),LIGHT,RUBBLE)

func _forester_veranda(w:float,d:float,e:float)->void:
	var z:=-d
	var start:=z-1.96
	# Pitched thatched porch and deliberately offset two supports; neither
	# support is within the walking corridor.
	var half:=w*.80
	for side in [-1,1]:
		var dx:=float(side)*(half + (.10 if side==1 else -.07))
		var q:=frame*Vector3(dx,0.,start+.28)
		var foot:float=land.surface_height(q.x,q.z)-frame.origin.y
		hew(Vector3(dx,(2.43+foot)*.5,start+.28),Vector3(.223,2.43-foot,.249),BEAM,HEWN,true,Vector3(.025,.037*side,.033*side))
		hew(Vector3(dx,foot+.07,start+.28),Vector3(.404,.29,.409),ROCK,RUBBLE)
		_beam3(Vector3(dx,1.84,start+.25),Vector3(dx-side*.56,2.42,start+.25),.127,.153,WOOD)
	_lean_crown("thatch",-half,half,start-.08,z+.26,2.37,3.01,Color("#a29b69"))
	hew(Vector3(-w*.55,2.06,start+.38),Vector3(1.22,.354,.100),BEAM,HEWN)
	_text(CAPTION[0],Vector3(-w*.55,2.07,start+.301),20)
	_log_stack(Vector3(-w*.66,.064,z-.91),2)
	for x in [-w*.76,w*.79]:
		var yy:=1.09
		_beam3(Vector3(x,yy,z-.28),Vector3(x,yy*.92,start+.55),.112,.095,BEAM)
	_lamp(Vector3(w*.57,2.01,start+.65),.74,false)

func _herb_veranda(w:float,d:float,e:float)->void:
	var z:=-d
	var a:=Vector3(-w*.75,2.48,z-.086)
	var b:=Vector3(w*.93,2.67,z-.086)
	var start:=z-1.39
	var c:=Vector3(w*.74,2.21,start)
	var d_hood:=Vector3(-w*.82,2.14,start)
	_canopy_skin("planks",d_hood,c,b,a,.108,Color("#728c73"))
	_beam3(d_hood-Vector3.UP*.072,c-Vector3.UP*.074,.151,.117,BEAM)
	_beam3(d_hood-Vector3.UP*.071,a-Vector3.UP*.064,.14,.12,BEAM)
	_beam3(c-Vector3.UP*.071,b-Vector3.UP*.064,.141,.126,BEAM)
	_beam3(Vector3(-w*.74,.50,z-.74),d_hood-Vector3.UP*.091,.136,.14,BEAM)
	_beam3(Vector3(w*.79,.39,z-.74),c-Vector3.UP*.091,.136,.14,BEAM)
	hew(Vector3(w*.64,2.22,start-.035),Vector3(.98,.397,.088),BEAM,HEWN)
	_text(CAPTION[1],Vector3(w*.64,2.23,start-.087),24)
	_ceramic(Vector3(-w*.72,.055,z-1.17),.208,.34,Color("#746b45"))
	_ceramic(Vector3(-w*.85,.052,z-1.40),.162,.26,Color("#9a7956"))
	_drying_stems(Vector3(-w*.67,2.10,z-.61),3,Color("#8e824c"))
	_drying_stems(Vector3(w*.71,2.13,z-.66),3,Color("#889256"))

func _joiner_veranda(w:float,d:float,e:float)->void:
	var z:=-d
	# Side lean-to exhibits the wood shop's stock without crowding the door.
	var wall:=w-.13
	var rim:=w+1.16
	var z0:=z+.67
	var z1:=z+3.13
	var a:=Vector3(wall,2.77,z0)
	var b:=Vector3(wall,2.73,z1)
	var c:=Vector3(rim,2.31,z1)
	var d_roof:=Vector3(rim,2.29,z0)
	_canopy_skin("planks",a,b,c,d_roof,.122,Color("#7d6f57"))
	for zz in [z0,z1]:
		var loc:=frame*Vector3(rim-.073,0.,zz)
		var y:float=land.surface_height(loc.x,loc.z)-frame.origin.y
		hew(Vector3(rim-.073,(y+2.28)*.5,zz),Vector3(.191,2.28-y,.185),BEAM,HEWN)
		_beam3(Vector3(rim-.073,1.72,zz),Vector3(rim-.55,2.48,zz),.105,.13,WOOD)
	_beam3(c-Vector3.UP*.075,d_roof-Vector3.UP*.075,.132,.145,BEAM)
	_log_stack(Vector3(w+0.36,.071,z+.88),2)
	hew(Vector3(0.,2.60,z-.200),Vector3(1.70,.317,.103),BEAM,HEWN)
	_text(CAPTION[2],Vector3(0.,2.60,z-.281),24)

func _forester_room(w:float,d:float)->void:
	bed(Vector3(-w*.57,.04,d*.56))
	_rug(Vector3(-.35,.016,.32),Vector2(1.63,2.61),Color("#8b523a"),Color("#cba065"))
	_low_bench(Vector3(w*.59,.033,-d*.61),1.74,WOOD)
	_chest(Vector3(w*.58,.039,d*.71),.91)
	_beam3(Vector3(-w*.71,1.77,d*.74),Vector3(-w*.10,1.77,d*.74),.092,.131,BEAM)
	for i in 5:
		piece(Vector3(-w*.66+i*.28,1.73,d*.719),Vector3(.075,.27,.078),IRON,false,Vector3(.46,0.,0.),1)
	_drying_stems(Vector3(-w*.56,1.71,d*.72),3,Color("#927545"))
	_ceramic(Vector3(w*.62,.034,d*.46),.185,.31,Color("#7f6a4f"))

func _herb_room(w:float,d:float)->void:
	_rug(Vector3(0.,.016,0.),Vector2(1.48,2.15),Color("#637352"),Color("#c2a371"))
	_shelf(Vector3(-w*.72,.04,d*.52),1.46,2)
	_low_bench(Vector3(w*.62,.034,d*.57),1.25,WOOD)
	for j in 6:
		var x:=w*.62-.49+j*.18
		var cl:=Color("#786040").lerp(Color("#939063"),j/7.)
		_ceramic(Vector3(x,.665,d*.58+.059*sin(j*3.17)),.053+.008*j,.105+.016*sin(j*.91),cl)
	_ceramic(Vector3(w*.77,.038,-d*.39),.176,.30,Color("#697b56"))
	_drying_stems(Vector3(-w*.20,2.09,d*.82),6,Color("#90945d"))
	_chest(Vector3(-w*.61,.038,-d*.20),.77)

func _joiner_room(w:float,d:float)->void:
	_rug(Vector3(.14,.016,-.40),Vector2(1.31,2.16),Color("#77604b"),Color("#a38f70"))
	_shelf(Vector3(-w*.56,.04,d*.68),1.83,0)
	_low_bench(Vector3(w*.60,.036,d*.51),1.61,BEAM)
	hew(Vector3(w*.47,.755,d*.38),Vector3(.41,.18,.21),IRON,HEWN)
	hew(Vector3(w*.52,.758,d*.29),Vector3(.309,.122,.125),WOOD,DRESSED)
	_beam3(Vector3(w*.59,.67,d*.19),Vector3(w*.72,.74,d*.25),.046,.048,IRON)
	_ceramic(Vector3(-w*.74,.045,d*.46),.196,.31,Color("#8d704f"))
	_chest(Vector3(w*.59,.036,-d*.41),.82)
	# Owner's boards stacked against the wall, alternating length and stain.
	for i in 7:
		var x:=-w*.72 +.08*sin(i*2.3)
		hew(Vector3(x,.073+i*.092,d*.39),Vector3(.48,.107,1.47+.17*cos(i*.72)),
			WOOD if i%3!=0 else BEAM,HEWN,false,Vector3(.01*cos(i*2.1),.025*sin(i*.88),0.))

func _shelf(at:Vector3,width:float,st:int)->void:
	for side in [-1.,1.]:
		hew(at+Vector3(side*width*.48,.88,0.),Vector3(.102,1.78,.433),BEAM,HEWN)
	for row in 4:
		var y:=.35+row*.41
		hew(at+Vector3(0.,y,0.),Vector3(width,.084,.432),WOOD,HEWN)
		for col in range(3+(row%2)):
			if st==2:
				var color:=Color("#8d795c").lerp(Color("#687355"),float((col+row)%4)/4.)
				_ceramic(at+Vector3((col-1.27)*.275,y+.055,-.042),.075+.013*col,.192-.028*(row%3),color)
			else:
				var x:=(col-1.17)*.276
				hew(at+Vector3(x,y+.101,-.024),Vector3(.215,.15,.30),WOOD,HEWN,false,Vector3(0.,.10*sin(row+col),.02*col))
	barrier(at+Vector3(0.,.94,0.),Vector3(width,1.83,.435))

func _low_bench(at:Vector3,w:float,k:int)->void:
	hew(at+Vector3.UP*.545,Vector3(w,.139,.526),k,HEWN,true)
	for side in [-1.,1.]:
		hew(at+Vector3(side*w*.387,.273,0.),Vector3(.174,.54,.401),BEAM,HEWN)
	_beam3(at+Vector3(-w*.40,.232,.13),at+Vector3(w*.41,.232,.13),.089,.094,BEAM)

func _chest(at:Vector3,w:float)->void:
	hew(at+Vector3.UP*.275,Vector3(w,.52,w*.60),WOOD,HEWN,true)
	hew(at+Vector3.UP*.565,Vector3(w*1.04,.139,w*.65),BEAM,HEWN)
	for x in [-w*.33,w*.36]:
		hew(at+Vector3(x,.40,-w*.310),Vector3(.074,.36,.065),IRON,HEWN)
		hew(at+Vector3(x,.648,0.),Vector3(.077,.059,w*.63),IRON,HEWN)
	hew(at+Vector3(0.,.444,-w*.336),Vector3(.161,.17,.057),IRON,HEWN)

func _fire_bath()->void:
	if hearth_at.is_empty():return
	var fire:=QuadMesh.new()
	fire.size=Vector2.ONE
	var ink:=ShaderMaterial.new()
	ink.shader=HEARTH
	var batch:=MultiMesh.new()
	batch.transform_format=MultiMesh.TRANSFORM_3D
	batch.mesh=fire
	batch.use_custom_data=true
	batch.instance_count=hearth_at.size()
	for i in hearth_at.size():
		batch.set_instance_transform(i,Transform3D(Basis.IDENTITY,hearth_at[i]))
		batch.set_instance_custom_data(i,Color(.31*i+.09,0.,0.,1.))
	var flare:=MultiMeshInstance3D.new()
	flare.name="HearthFlame"
	flare.multimesh=batch
	flare.material_override=ink
	flare.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flare.visibility_range_end=22.
	flare.extra_cull_margin=.87
	add_child(flare)

func _cabin_lantern(p:Vector3,st:int)->void:
	_lamp(p,.67,false)
	var fill:=OmniLight3D.new()
	fill.name="WillowInteriorLight"+str(st)
	fill.position=frame*(p+Vector3(0.,-.319,0.))
	fill.light_color=Color("#ffc48b")
	fill.light_energy=[.96,1.10,.93][st]
	fill.omni_range=[4.58,4.27,4.73][st]
	fill.omni_attenuation=1.41
	fill.shadow_enabled=false
	fill.distance_fade_enabled=true
	fill.distance_fade_begin=12.
	fill.distance_fade_length=6.
	add_child(fill)

func _lean_crown(mat:String,xa:float,xb:float,z0:float,z1:float,edge:float,crest:float,tint:Color)->void:
	for i in 12:
		var a:=lerpf(xa,xb,i/12.)
		var b:=lerpf(xa,xb,(i+1)/12.)
		var ha:=edge + .029*sin(i*1.7)
		var hb:=edge + .029*sin((i+1)*1.7)
		var aa:=Vector3(a,ha,z0+.062*sin(i*2.3))
		var bb:=Vector3(b,hb,z0+.062*sin((i+1)*2.3))
		var cc:=Vector3(b,crest,z1)
		var dd:=Vector3(a,crest,z1)
		_quad(mat,aa,bb,cc,dd,Vector3.UP,tint,Vector2(.59,.51))
		_quad("planks",aa-Vector3.UP*.145,bb-Vector3.UP*.145,cc-Vector3.UP*.145,dd-Vector3.UP*.145,
			Vector3.DOWN,Color("#746550"),Vector2(.59,.51))
		_quad(mat,aa,bb,bb-Vector3.UP*.146,aa-Vector3.UP*.146,Vector3.FORWARD,tint.darkened(.24),Vector2(.67,.52))
		if i==0:
			_quad(mat,aa,dd,dd-Vector3.UP*.146,aa-Vector3.UP*.146,Vector3.LEFT,tint.darkened(.15),Vector2(.67,.52))
		if i==11:
			_quad(mat,bb,cc,cc-Vector3.UP*.146,bb-Vector3.UP*.146,Vector3.RIGHT,tint.darkened(.15),Vector2(.67,.52))
	_beam3(Vector3(xa,edge-.16,z0),Vector3(xb,edge-.16,z0),.125,.13,BEAM)

func _canopy_skin(mat:String,a:Vector3,b:Vector3,c:Vector3,d:Vector3,thickness:float,tone:Color)->void:
	var lift:=Vector3.UP*thickness
	_quad(mat,a,b,c,d,Vector3.UP,tone,Vector2(.52,.61))
	_quad("planks",a-lift,b-lift,c-lift,d-lift,Vector3.DOWN,tone.darkened(.29),Vector2(.61,.63))
	var v:=[a,b,c,d]
	var center:=(a+b+c+d)*.25
	for i in 4:
		var j:=(i+1)%4
		var hint:Vector3=((v[i]+v[j])*.5-center)
		hint.y=0.
		_quad(mat,v[i],v[j],v[j]-lift,v[i]-lift,hint,tone.darkened(.15),Vector2(.51,.61))

func _shutter_paint(at:Vector3,side:float)->void:
	for k in 3:
		var p := at+Vector3(side*(.46+k*.096),.015*sin(k*2.8),-.061-k*.015)
		_panel("planks",p,Vector3(.094,1.01,.047),Color("#82966f"),Vector3(0.,side*.29,.036*side),Vector2(.56,.63))
	for y in [-.31,.29]:
		hew(at+Vector3(side*.55,y,-.133),Vector3(.23,.054,.047),IRON,HEWN)

func _vent(p:Vector3)->void:
	hew(p,Vector3(1.02,.52,.109),BEAM,HEWN)
	for j in 5:
		hew(p+Vector3(0.,.208-j*.09,.093*signf(p.z)),Vector3(.83,.065,.088),WOOD,HEWN,false,Vector3(-.20,0.,0.))

func _rug(center:Vector3,s:Vector2,dye:Color,border:Color)->void:
	center.y+=.022
	for i in 16:
		var z:=lerpf(-s.y*.5,s.y*.5,i/16.)
		var zn:=lerpf(-s.y*.5,s.y*.5,(i+1)/16.)
		for j in 10:
			var x:=lerpf(-s.x*.5,s.x*.5,j/10.)
			var xn:=lerpf(-s.x*.5,s.x*.5,(j+1)/10.)
			var design:=absf(j-4.5)+absf(i-7.5)*.49
			var c:=border if (j in [0,9] or i in [0,15] or (design>2.42 and design<3.19)) else dye
			_quad(ROOM_RUG,center+Vector3(x,_rug_rise(x,z),z),center+Vector3(xn,_rug_rise(xn,z),z),
				center+Vector3(xn,_rug_rise(xn,zn),zn),center+Vector3(x,_rug_rise(x,zn),zn),
				Vector3.UP,c.darkened(.029*cos(i*3.19+j*.73)),Vector2(6.6,6.6))
	for end in [-1.,1.]:
		for i in 17:
			var x:=lerpf(-s.x*.49,s.x*.49,(i+.42)/17.)
			var rz:float=end*s.y*.5
			_quad(ROOM_RUG,center+Vector3(x,_rug_rise(x,rz),rz),center+Vector3(x+.011,_rug_rise(x+.011,rz),rz),
				center+Vector3(x+.024,-.007+.005*sin(i*2.2),end*(s.y*.5+.068)),
				center+Vector3(x+.012,-.007,end*(s.y*.5+.067)),Vector3.UP,border,Vector2(6.2,6.2))

func _rug_rise(x:float,z:float)->float:
	return .004*sin(x*2.2+z*2.4)+.003*cos(x*3.2-z*4.6)

func _ceramic(origin:Vector3,r:float,h:float,col:Color)->void:
	var radii: Array[float]=[.69,.86,1.00,.96,.78,.62,.68,.57,.51]
	var heights: Array[float]=[.016,.09,.35,.60,.78,.88,.95,.98,.91]
	for ring in range(radii.size()-1):
		for j in 11:
			var a:=Vector3(cos(j*TAU/11.),0.,sin(j*TAU/11.))
			var b:=Vector3(cos((j+1)*TAU/11.),0.,sin((j+1)*TAU/11.))
			var qa:=origin+r*radii[ring]*a+Vector3.UP*(heights[ring]*h)
			var qb:=origin+r*radii[ring]*b+Vector3.UP*(heights[ring]*h)
			var qc:=origin+r*radii[ring+1]*b+Vector3.UP*(heights[ring+1]*h)
			var qd:=origin+r*radii[ring+1]*a+Vector3.UP*(heights[ring+1]*h)
			_quad(ROOM_CLAY,qa,qb,qc,qd,a+b,col.darkened(.048*cos(j*2.9+ring)),Vector2(4.,4.))
	# Dark bottom inside the otherwise hollow rim, not a solid cylinder cap.
	for j in 11:
		var a:=Vector3(cos(j*TAU/11.),0.,sin(j*TAU/11.))
		var b:=Vector3(cos((j+1)*TAU/11.),0.,sin((j+1)*TAU/11.))
		var y:=Vector3.UP*(h*.89)
		_tri(ROOM_CLAY,origin+y,origin+y+r*.53*a,origin+y+r*.53*b,Vector3.UP,col.darkened(.58),Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN)

func _drying_stems(at:Vector3,n:int,c:Color)->void:
	for i in n:
		var p:=at+Vector3((i-(n-1)*.5)*.148,.021*sin(i*4.2),.052*cos(i))
		var depth:=.29+.066*sin(i*2.1)
		_beam3(p+Vector3.UP*.091,p-Vector3.UP*depth,.022,.021,WOOD)
		for j in 6:
			var dy:=(j+.6)*depth/7.
			var shift:=sin(j*2.41+i)*.059
			var root_pos:=p+Vector3(shift*.27,-dy,.019*j)
			var sign:=1. if j%2==0 else -1.
			var tip:=root_pos+Vector3(.083*sign,-.101,.043*sin(i*1.9+j))
			var color:=c.lightened(.067*cos(i+j*3.7))
			_tri(ROOM_CLAY,root_pos,tip,root_pos+Vector3(.041*sign,-.091,.058),
				Vector3.FORWARD,color,Vector2.ZERO,Vector2.ONE,Vector2.DOWN)
			_tri(ROOM_CLAY,root_pos,tip,root_pos+Vector3(.037*sign,-.052,-.058),
				Vector3.BACK,color.darkened(.08),Vector2.ZERO,Vector2.ONE,Vector2.RIGHT)

func _beam3(a:Vector3,b:Vector3,wide:float,deep:float,kind:int)->void:
	var v:=b-a
	if v.length_squared()<.0001:
		return
	var x:=v.normalized()
	var reference:=Vector3.UP if absf(x.dot(Vector3.UP))<.96 else Vector3.FORWARD
	var z:=x.cross(reference).normalized()
	var y:=z.cross(x).normalized()
	var rig:=Basis(x,y,z)
	hew((a+b)*.5,Vector3(v.length()+.019,wide,deep),kind,HEWN,false,rig.get_euler())

func _material(id:String)->Material:
	if room_materials.has(id):
		return room_materials[id]
	var made:Material
	if id in ["thatch","plaster","planks"]:
		made=load("res://art/willow_cabins/"+id+".res")
	if not made:
		var color:=StandardMaterial3D.new()
		color.vertex_color_use_as_albedo=true
		color.metallic_specular=.19 if id==ROOM_CLAY else .13
		color.roughness=.91
		color.cull_mode=BaseMaterial3D.CULL_DISABLED if id==ROOM_CLAY else BaseMaterial3D.CULL_BACK
		if id == ROOM_RUG:
			color.albedo_texture=preload("res://art/pass/bark_rough.jpg")
			color.albedo_color=Color("#dad1ae")
			color.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		made=color
	room_materials[id]=made
	return made

func _finish_room_surfaces()->void:
	var merged:=ArrayMesh.new()
	for id in room_surfaces:
		var tool:SurfaceTool=room_surfaces[id]
		# This building uses one static world mesh with five short indexed
		# material ranges instead of a node/mesh for each board or stone.
		tool.index()
		if id in ["thatch","plaster","planks"]:
			tool.generate_tangents()
		tool.commit(merged)
	var skin:=MeshInstance3D.new()
	skin.name="WillowCabinSurfaces"
	skin.mesh=merged
	skin.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skin.visibility_range_end=132.
	add_child(skin)
	room_surfaces.clear()

func _tool(mat:String)->SurfaceTool:
	if not room_surfaces.has(mat):
		var tool:=SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(_material(mat))
		room_surfaces[mat]=tool
	return room_surfaces[mat]

func _proj(p:Vector3,n:Vector3,scale:Vector2)->Vector2:
	if absf(n.y)>.60:
		return Vector2(p.x,p.z)*scale
	if absf(n.x)>.50:
		return Vector2(p.z,p.y)*scale
	return Vector2(p.x,p.y)*scale

func _quad(mat:String,a:Vector3,b:Vector3,c:Vector3,d:Vector3,out:Vector3,col:Color,scale:Vector2)->void:
	var uva:=_proj(a,out,scale)
	var uvb:=_proj(b,out,scale)
	var uvc:=_proj(c,out,scale)
	var uvd:=_proj(d,out,scale)
	_tri(mat,a,b,c,out,col,uva,uvb,uvc)
	_tri(mat,a,c,d,out,col,uva,uvc,uvd)

func _roof_quad(mat:String,a:Vector3,b:Vector3,c:Vector3,d:Vector3,out:Vector3,col:Color,ra:float,rb:float,za:float,zb:float)->void:
	var tex := 2.31 if mat=="thatch" else 2.7
	var uva:=Vector2(za*.38,ra*tex)
	var uvb:=Vector2(zb*.38,ra*tex)
	var uvc:=Vector2(zb*.38,rb*tex)
	var uvd:=Vector2(za*.38,rb*tex)
	_tri(mat,a,b,c,out,col,uva,uvb,uvc)
	_tri(mat,a,c,d,out,col,uva,uvc,uvd)

func _tri(mat:String,a:Vector3,b:Vector3,c:Vector3,out:Vector3,col:Color,ua:Vector2,ub:Vector2,uc:Vector2)->void:
	var raw:=(b-a).cross(c-a)
	if raw.length_squared()<.0000000001:
		return
	var n:=raw.normalized()
	var points:=[a,c,b]
	var uv:=[ua,uc,ub]
	if n.dot(out)<0.:
		n=-n
		points=[a,b,c]
		uv=[ua,ub,uc]
	var tool:=_tool(mat)
	for i in 3:
		tool.set_normal((frame.basis*n).normalized())
		tool.set_uv(uv[i])
		tool.set_color(col)
		tool.add_vertex(frame*points[i])

func _panel(mat:String,mid:Vector3,sz:Vector3,tint:Color,ang:Vector3,repeat:Vector2)->void:
	var f:=frame
	frame*=Transform3D(Basis.from_euler(ang),mid)
	var h:=sz*.5
	var a:=Vector3(-h.x,-h.y,-h.z)
	var b:=Vector3(h.x,-h.y,-h.z)
	var c:=Vector3(h.x,h.y,-h.z)
	var d:=Vector3(-h.x,h.y,-h.z)
	var e:=Vector3(-h.x,-h.y,h.z)
	var g:=Vector3(h.x,-h.y,h.z)
	var j:=Vector3(h.x,h.y,h.z)
	var k:=Vector3(-h.x,h.y,h.z)
	_quad(mat,a,b,c,d,Vector3.FORWARD,tint,repeat)
	_quad(mat,e,g,j,k,Vector3.BACK,tint.darkened(.07),repeat)
	_quad(mat,a,e,k,d,Vector3.LEFT,tint,repeat)
	_quad(mat,b,g,j,c,Vector3.RIGHT,tint.darkened(.02),repeat)
	_quad(mat,d,c,j,k,Vector3.UP,tint.lightened(.047),repeat)
	_quad(mat,a,b,g,e,Vector3.DOWN,tint.darkened(.10),repeat)
	frame=f
