extends "res://scripts/MagicViewHandsFrame.gd"
## First-person viewmodel only. Keep idle framing, hand scale, spell state
## and combat ray. Bracing and recovery move the real rendered palm, so every
## attached glow and the world-space plume follow the gesture naturally.
const FINISH:Shader=preload("res://shaders/view_hand_finish.gdshader")
const FAMILIES=["f_index","f_middle","f_ring","f_pinky","thumb"]
var _finished:Dictionary={}
var _closed_face:Shader
var _gesture_rigs:Array[Array]=[]
# x: channel envelope, y: elapsed exertion, z: residual launch spring
var _cast_motion:Array[Vector3]=[Vector3.ZERO,Vector3.ZERO]

# Angles at the knuckle, middle hinge and tip, in anatomical digit order.
# More flexion on the ulnar side; a casting hand never snaps flat.
const REST_FLEX=[
	Vector3(23.,31.,16.),Vector3(28.,38.,20.),Vector3(33.,43.,24.),
	Vector3(38.,47.,25.),Vector3(10.,14.,11.)
]
const CAST_FLEX=[
	Vector3(6.,10.,6.),Vector3(9.,14.,8.),Vector3(14.,21.,11.),
	Vector3(19.,25.,14.),Vector3(9.,12.,10.)
]
const REST_SPREAD=[2.5,0.5,-1.7,-4.8,-2.0]
const CAST_SPREAD=[4.5,1.3,-2.0,-6.7,5.5]

func _process(delta:float)->void:
	super._process(delta)
	if not is_instance_valid(layer) or not layer.visible:
		_cast_motion[0]=Vector3.ZERO
		_cast_motion[1]=Vector3.ZERO

func _build_avatar()->void:
	super._build_avatar()
	_gesture_rigs.clear()
	_cast_motion = [Vector3.ZERO,Vector3.ZERO]
	for hand in limbs.size():
		var limb:Dictionary=limbs[hand]
		var rig:Skeleton3D=limb.rig
		_gesture_rigs.append(_gesture_controls(rig,limb))
		for c in rig.get_children():
			if c is MeshInstance3D and c.skin and c.mesh is ArrayMesh:
				var reference:bool=shown_avatar=="agnes" and c.material_override is StandardMaterial3D
				var bind_frame:Transform3D=reachable_hands[hand].inverse if reference else rig.transform
				var key:="%s/%d/%d"%[shown_avatar,hand,int(reference)]
				_apply(c,key,bind_frame,_joint_field(rig,hand),false,hand)
		# Agnes also has an original unskinned sleeve ring under her coat.
		# Its shape is unchanged; only the cloth, raised welt and stitches are lit.
		if shown_avatar=="agnes":
			for c in limb.root.get_children():
				if c is MeshInstance3D and c.mesh is ArrayMesh and c.skin==null:
					_apply(c,"agnes/cuff",Transform3D.IDENTITY,[],true,0)

func _joint_field(rig:Skeleton3D,hand:int)->Array[Dictionary]:
	var controls:Array[Dictionary]=[]
	var suffix: String="_L" if hand==0 else "_R"
	for kind:String in FAMILIES:
		var joints:Array[Vector3]=[]
		for i in [1,2,3]:
			var index:=rig.find_bone("%s_0%d%s"%[kind,i,suffix])
			if index>=0:joints.append(rig.transform*rig.get_bone_global_rest(index).origin)
		if joints.size()!=3:continue
		var thumb:bool=kind=="thumb"
		for k in 3:
			var d:Vector3=(joints[mini(k+1,2)]-joints[maxi(0,k-1)]).normalized()
			if d.length_squared()<.2:continue
			var radius:float=.018 if k==0 else (.014 if k==1 else .012)
			if thumb:radius*=1.08
			controls.append({"p":joints[k],"dir":d,"r":radius,"digit":k,"thumb":thumb})
	return controls

func _skin_field(p:Vector3,n:Vector3,joints:Array[Dictionary])->Vector4:
	var joint:=0.
	var crease:=0.
	var nail:=0.
	var pad:=0.
	for guide:Dictionary in joints:
		var d:Vector3=p-guide.p
		var axial:float=d.dot(guide.dir)
		var against:float=(d-guide.dir*axial).length()
		var broad:float=1.-smoothstep(guide.r*.34,guide.r*1.08,against)
		var volume:float=(1.-smoothstep(.0022,.014 if guide.digit==0 else .010,absf(axial)))*broad
		joint=maxf(joint,volume)
		crease=maxf(crease,(1.-smoothstep(.0014,.0064,absf(axial)))*broad)
		if guide.digit==2:
			var width:float=.0089 if guide.thumb else .0074
			var on_length:float=smoothstep(.003,.007,axial)*(1.-smoothstep(.018,.022,axial))
			var dorsal:=smoothstep(.40,.81,n.y)
			nail=maxf(nail,on_length*(1.-smoothstep(width*.66,width*1.21,against))*dorsal)
			pad=maxf(pad,smoothstep(.003,.015,axial)*broad)
	return Vector4(joint,crease,nail,pad)

func _apply(m:MeshInstance3D, key:String, bind_frame:Transform3D, controls:Array[Dictionary], cuff:bool,hand:int)->void:
	var painted:ArrayMesh=_finished.get(key)
	if not painted:
		painted=_make_mesh(m,bind_frame,controls,cuff,hand)
		if not painted:return
		_finished[key]=painted
	m.mesh=painted
	m.material_override=null

func _make_mesh(m:MeshInstance3D, bind_frame:Transform3D, controls:Array[Dictionary], cuff:bool,hand:int)->ArrayMesh:
	var source:ArrayMesh=m.mesh
	var shaped:=ArrayMesh.new()
	shaped.resource_name="VeiraFinish_"+shown_avatar
	var frame_normal:=bind_frame.basis.orthonormalized()
	for i in source.get_surface_count():
		var material:Material=m.material_override if m.material_override else source.surface_get_material(i)
		var original:StandardMaterial3D=material as StandardMaterial3D
		if not original or original.transparency!=BaseMaterial3D.TRANSPARENCY_DISABLED:return null
		var arr:=source.surface_get_arrays(i)
		if arr[Mesh.ARRAY_CUSTOM0]!=null or arr[Mesh.ARRAY_CUSTOM1]!=null:return null
		var points:PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
		var normals:PackedVector3Array=arr[Mesh.ARRAY_NORMAL]
		if points.size()!=normals.size() or points.is_empty():return null
		var region:=original.resource_name.to_lower()
		var cloth:bool=cuff or region.contains("sleeve") or region.contains("coat") or region.contains("cloth")
		var field:=PackedFloat32Array()
		var detail:=PackedFloat32Array()
		field.resize(points.size()*4)
		detail.resize(points.size()*4)
		for j in points.size():
			var p:=bind_frame*points[j]
			var n:=frame_normal*normals[j]
			var o:=j*4
			field[o]=p.x*(-1.0 if hand==1 else 1.0)
			field[o+1]=p.y
			field[o+2]=p.z
			field[o+3]=n.y
			if not cloth:
				var marks:=_skin_field(p,n,controls)
				detail[o]=marks.x
				detail[o+1]=marks.y
				detail[o+2]=marks.z
				detail[o+3]=marks.w
		arr[Mesh.ARRAY_CUSTOM0]=field
		arr[Mesh.ARRAY_CUSTOM1]=detail
		var format:int=source.surface_get_format(i)
		var flags:int=(format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
		shaped.add_surface_from_arrays(source.surface_get_primitive_type(i),arr,[],{},flags)
		if shaped.get_surface_count()!=i+1:return null
		shaped.surface_set_material(i,_finish_material(original,cloth,cuff,i))
	shaped.custom_aabb=source.custom_aabb
	return shaped

func _finish_material(original:StandardMaterial3D, cloth:bool,cuff:bool,i:int)->ShaderMaterial:
	var material:=ShaderMaterial.new()
	material.resource_name="VeiraFinish_"+shown_avatar+"_"+original.resource_name
	# Match the less common original backface culling on Agnes's skin.
	if original.cull_mode==BaseMaterial3D.CULL_BACK:
		if not _closed_face:
			_closed_face=Shader.new()
			_closed_face.code=FINISH.code.replace("cull_disabled","cull_back")
		material.shader=_closed_face
	else:material.shader=FINISH
	material.set_shader_parameter("is_cloth",cloth)
	material.set_shader_parameter("has_source",original.albedo_texture!=null)
	if original.albedo_texture:material.set_shader_parameter("source_color_map",original.albedo_texture)
	material.set_shader_parameter("tint",original.albedo_color)
	material.set_shader_parameter("vertex_tint",original.vertex_color_use_as_albedo)
	material.set_shader_parameter("weave_style",0 if shown_avatar=="miku" else (1 if shown_avatar=="blondie" else 2))
	material.set_shader_parameter("is_welt",cuff and i==2)
	material.set_shader_parameter("hem_z",-.015 if cuff else (-.008 if shown_avatar=="miku" else .019))
	return material

func _gesture_controls(rig:Skeleton3D,limb:Dictionary)->Array:
	var guides:Array=[]
	# The rigs express left and right bones differently; derive the sweep axis
	# in each bone's rest frame from the same anatomical palm-normal basis.
	var palm_normal:=rig.transform.basis.inverse()*Vector3.UP
	for item:Dictionary in limb.fingers:
		var slot:int=item.bone
		var name_on_rig:=rig.get_bone_name(slot)
		var digit:int=FAMILIES.find(name_on_rig.substr(0,name_on_rig.length()-5))
		if digit<0:continue
		var joint:int=int(name_on_rig.substr(name_on_rig.length()-3,1))-1
		if joint<0 or joint>2:continue
		var sweep:Vector3=(rig.get_bone_global_rest(slot).basis.inverse()*palm_normal).normalized()
		guides.append({"bone":slot,"flex":item.axis,"sweep":sweep,"rest":item.quat,"digit":digit,"joint":joint})
	return guides

func _animate(hand:int,dt:float)->void:
	var limb:Dictionary=limbs[hand]
	var anchor:Node3D=limb.palm
	# The previous frame compensated this local orientation. Reset it before
	# the parent computes its regular glow, light, motes and cast animation.
	anchor.basis=Basis.IDENTITY
	var release:=sin(float(state[hand].pulse)*PI)
	super._animate(hand,dt)
	if hand>=_gesture_rigs.size():return
	var inherited_anchor_basis:Basis=anchor.global_transform.basis
	var wrist:Node3D=limb.root
	var rig:Skeleton3D=limb.rig
	var side:float=1. if hand==0 else -1.
	var mix:=smoothstep(0.,1.,float(state[hand].mix))
	var channel_bias:=1.-float(state[hand].presence)
	var open_amount:=clampf(mix*lerpf(.73,.97,channel_bias)+.23*release,0.,1.)
	var breath:=sin(age*1.72+float(hand)*.81)

	# Each hand pushes back once when the force comes on, settles into
	# independent slow exertion and recovers continuously on release.
	var wants_channel:bool=state[hand].channel
	var m:=_cast_motion[hand]
	if wants_channel:
		if m.x<.025: m.y=0.
		m.y+=dt
		m.z=lerpf(m.z,exp(-m.y*7.0)*sin(m.y*11.0),1.-exp(-dt*20.))
	else:
		m.z=lerpf(m.z,0.,1.-exp(-dt*16.))
		# Keep the phase stable until its envelope has faded.
		m.y+=dt if m.x>.015 else -m.y
	m.x=lerpf(m.x,1. if wants_channel else 0.,1.-exp(-dt*(13. if wants_channel else 9.)))
	_cast_motion[hand]=m
	var hold:=smoothstep(.025,.94,m.x)
	var phase:=m.y*(7.4+.68*float(hand))+float(hand)*1.93
	var load:float=pow(.5+.5*sin(phase),2.)
	var float_side:=sin(phase*.47+.82)*.65+sin(phase)*.35
	var rise:=sin(phase*.69+.45)*.55+sin(phase*1.13)*.45
	var ready:=sin(PI*clampf(float(state[hand].target),0.,1.))*(1.-hold)
	var shoulder:=clampf(mix*.88+release*.38,0.,1.)
	var aspect:=float(viewport.size.x) / maxf(float(viewport.size.y),1.)
	var outward:=lerpf(.018,.056,smoothstep(1.33,2.15,aspect))

	# Rotate around the palm in model-camera space: a positive pitch sends
	# the near part of the sleeves down, and the mirrored yaw sends it out.
	# The normal ready position has the exact original anchor/size.
	var yaw:=side*deg_to_rad(lerpf(3.,-2.,open_amount)+1.2*release)
	var pitch:=deg_to_rad(lerpf(-6. if hand==0 else -4.,1.5,open_amount)+breath*.55)
	var roll:=side*deg_to_rad(lerpf(11. if hand==0 else 8.,4.5,open_amount))
	var brace:=Vector3(.34*shoulder+(.105*rise+.115*m.z)*hold,
		-side*(.23*shoulder+(.083*float_side)*hold),
		side*(.079*shoulder+(.095*(load-.42)-.033*float_side)*hold))
	var corrected:=Basis.from_euler(brace)*wrist.basis*Basis.from_euler(Vector3(pitch,yaw,roll))
	var palm_shift:=Vector3(-side*(outward*shoulder+.013*float_side*hold),
		-.044*shoulder+(.018*rise-.010*(load-.42))*hold+.009*ready,
		-.048*shoulder+(.023*(load-.42)+.042*m.z)*hold+.023*ready)
	var pivot:=wrist.transform*anchor.position+palm_shift
	wrist.transform=Transform3D(corrected,pivot-corrected*anchor.position)
	# Move cosmetics with the actual wrist/palm but don't tilt the ancient
	# view-facing quad or the light/mote coordinates.
	var staged:Transform3D=anchor.global_transform
	staged.basis=inherited_anchor_basis
	anchor.global_transform=staged

	for guide:Dictionary in _gesture_rigs[hand]:
		var digit:int=guide.digit
		var joint:int=guide.joint
		var rest:Vector3=REST_FLEX[digit]
		var cast:Vector3=CAST_FLEX[digit]
		var asymmetry:=1.0+(.11 if hand==0 else -.035)*(1.-open_amount)
		var relax:=sin(age*1.8+float(digit)*.63+hand*.78)*.95*(1.-open_amount)
		var live:float=hold*(2.3*sin(phase-.50*float(digit))+2.6*(load-.42))*float([.72,1.0,.73][joint])
		var flex:=deg_to_rad((lerpf(rest[joint],cast[joint],open_amount)*asymmetry+relax+live)*(1.-.21*release))
		var fan:=deg_to_rad(-side*(lerpf(REST_SPREAD[digit],CAST_SPREAD[digit],open_amount)+1.8*hold*sin(phase*.72+float(digit)*.44))) if joint==0 else 0.
		var target_rotation:Quaternion=(guide.rest*Quaternion(guide.sweep,fan)*Quaternion(guide.flex,-flex)).normalized()
		# A stalled or low-rate render must not snap the fingertips on release.
		# Leave the regular 30+ FPS trajectory untouched.
		if dt > .04 and guide.has("last_pose"):
			var last:Quaternion=guide["last_pose"]
			var angle:=last.angle_to(target_rotation)
			if angle>deg_to_rad(7.5):
				target_rotation=last.slerp(target_rotation,deg_to_rad(7.5)/angle).normalized()
		guide["last_pose"]=target_rotation
		rig.set_bone_pose_rotation(guide.bone,target_rotation)

	# Keep the inherited effect and light transforms. Only their presentation
	# changes: the art follows the same animation time, without an extra
	# texture/pass or a heavy screen-filling launch flash. Keep a few true
	# depth motes outside the card for a readable layered effect.
	var family: int = state[hand].shape
	var settle: float = state[hand].presence
	var color: Color = state[hand].color
	var effect: ShaderMaterial = limb.glow_mat
	effect.set_shader_parameter("phase_clock", age)
	var bounce: OmniLight3D = limb.light
	match family:
		0: bounce.light_color = color.lerp(Color("#ffd199"), .49)
		1: bounce.light_color = color.lerp(Color("#b5e3ff"), .41)
		2: bounce.light_color = color.lerp(Color("#a6c8ff"), .49)
		3: bounce.light_color = color.lerp(Color("#ffe7a5"), .54)
	bounce.light_energy *= lerpf(.55, 1.16, settle)
	var count: int = [3, 3, 0, 3, 2, 2, 3][clampi(family,0,6)]
	for i in limb.sparks.size():
		var mote: MeshInstance3D = limb.sparks[i]
		mote.visible = i < count and settle > .35
