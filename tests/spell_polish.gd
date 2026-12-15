extends "res://tests/casting.gd"
# Runtime regression for only the four approved visual overrides.
func _run() -> void:
	world=preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(world)
	current_scene=world
	hero=world.get_node("Pilgrim")
	battle=world.get_node("Magic")
	wolf=battle.enemies[0]
	seed(44741)
	await reset()
	var baseline: AnimationLibrary = battle.pose.LIBRARY
	var overrides: AnimationLibrary = battle.pose.MASTER_LIBRARY
	check(overrides.get_animation_list().size()==2 and
		overrides.has_animation("Icy_Spear") and overrides.has_animation("Lightning_Storm"),"two independent pose overrides")
	for n in spells:
		await reset()
		pick(n)
		var profile: Dictionary=battle.SPELLS[n-1]
		var key: String=profile.name.replace(" ","_")
		var master := n in [8,10]
		var glass := false
		var electric_beam := false
		var crossed_palms := false
		var touched_ground := false
		var struck_bloom := false
		var seen_projectile := false
		cast(true)
		for f in 88:
			if f==5 and n in [4,5,6,7,8]: cast(false)
			if f==79 and n in [1,2,3,9,10]: cast(false)
			await process_frame
			if f==6 and battle.pose.clip!=null:
				check(battle.pose.clip==(overrides.get_animation(key) if master else baseline.get_animation(key)),
					profile.name+" selects only its intended pose resource")
			if n==8: glass=glass or battle.fx.ice_focus.visible
			electric_beam=electric_beam or battle.fx.master_beam.visible
			if n==10 and battle.pose.has_pose and battle.pose.clock>.69 and battle.pose.clock<.91:
				var apex := minf(battle.pose.hand_world.y,battle.pose.off_hand_world.y)
				crossed_palms=crossed_palms or apex-hero.global_position.y>.64
			touched_ground=touched_ground or battle.fx.fire_signatures.storm.visible
			for a in battle.fx.fire_signatures.bloom_panels:
				struck_bloom=struck_bloom or a.visible
			for p in battle.missiles:
				var projectile: MeshInstance3D=p.mesh
				if profile.mode=="bolt":
					seen_projectile=true
					if n==8:
						glass=glass and projectile.mesh.surface_get_material(0) is ShaderMaterial
					elif n==5:
						glass=glass or projectile.mesh.surface_get_material(0) is ShaderMaterial
		check(glass==(n==8),profile.name+" has correct ice material")
		check(electric_beam==(n==10),profile.name+" has correct electrical core")
		if n==10: check(crossed_palms,"two-handed wind-up is above the shoulder silhouette")
		check(touched_ground==(n==9),profile.name+" has correct terrain wave")
		check(struck_bloom==(n==6),profile.name+" has correct impact bloom")
		if profile.mode=="bolt": check(seen_projectile,profile.name+" creates a projectile")
	check(not battle.fx.master_beam.visible and not battle.fx.ice_focus.visible,"signature effects release cleanly")
	print("Spell visual scope: ",checks," checks, ",failures," failures")
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
