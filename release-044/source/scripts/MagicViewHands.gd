extends "res://scripts/MagicViewHandsFrame.gd"
## First-person viewmodel finishing only. The original size, transforms,
## pose updates, spell anchors, effect materials, and body materials are left
## in their original code path. Rest-frame shading attributes follow the
## original skinned surfaces without changing vertices or weights.
const FINISH:Shader=preload("res://shaders/view_hand_finish.gdshader")
const FAMILIES=["f_index","f_middle","f_ring","f_pinky","thumb"]
var _finished:Dictionary={}
var _closed_face:Shader

func _build_avatar()->void:
	super._build_avatar()
	for hand in limbs.size():
		var limb:Dictionary=limbs[hand]
		var rig:Skeleton3D=limb.rig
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
