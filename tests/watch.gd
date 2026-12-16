extends SceneTree
var failures := 0
var world
var road
var hero
func _initialize(): run.call_deferred()
func check(ok: bool,what: String):
	print("OK " if ok else "FAIL ",what," ",hero.position)
	if not ok: failures+=1
func wait_steps(n):
	for i in n: await physics_frame
func start(p: Vector3):
	hero.position=p+Vector3.UP*.95
	hero.travel=Vector3.ZERO
	hero.velocity=Vector3.ZERO
	hero.steer=Vector2.ZERO
	hero.head.rotation.y=0
	road._stream()
	await wait_steps(12)
func walk(to: Vector2,seconds: float):
	for i in int(seconds*60):
		var pos := Vector2(hero.position.x,hero.position.z)
		if pos.distance_to(to)<.24: break
		hero.steer=pos.direction_to(to)*.98
		await physics_frame
	hero.steer=Vector2.ZERO
	await wait_steps(12)
func run():
	world=preload("res://scenes/Valley.tscn").instantiate()
	root.add_child(world)
	current_scene=world
	road=world.region
	hero=road.hero
	await wait_steps(14)
	check(road.action.visible,"quick travel offered")
	var tap := InputEventScreenTouch.new()
	tap.index=4
	tap.pressed=true
	tap.position=road.action.get_global_rect().get_center()
	root.push_input(tap,true)
	await wait_steps(20)
	check(hero.position.z>60 and hero.is_on_floor(),"travel to southern approach")
	hero.head.rotation.y=0
	await walk(Vector2(-8,82),5.)
	check(hero.position.z>81,"gate")
	check(road.people.size()==18 and road.dwellings.size()==10,"town population")
	for hall in road.dwellings:
		var enter: Vector3=hall.to_global(Vector3(0,0,5.42))
		await start(enter)
		await walk(Vector2(hall.global_position.x,hall.global_position.z),1.85)
		check(hero.position.distance_to(hall.global_position)<1.56,"enter "+str(hall.position))
	await start(road.SETTLEMENT+Vector3(25.12,0,-10))
	await walk(Vector2(17.12,75),4.)
	check(hero.position.y>6 and hero.position.z<77,"tower stairs")
	await walk(Vector2(0,74),4.)
	check(hero.position.x<1 and hero.position.y>6,"wall walk")
	await start(road.dwellings[4].to_global(Vector3(1.4,0,-2.5)))
	await wait_steps(14)
	check(road.current.get("title","")=="Спуск в темницу","prison portal")
	if failures>0: print("Failures so far ",failures)
	road.current={title="Спуск в темницу"}
	road.interact()
	await wait_steps(14)
	check(road.below and hero.is_on_floor() and road.groups.lower.size()>=7,"vault")
	for mob in road.groups.lower:
		mob.set_physics_process(false)
		mob.collision_layer=0
	for x in [-10,10]:
		await start(Vector3(x,-24,92))
		await walk(Vector2(x,108),4.)
		check(hero.position.y< -26.9 and hero.position.z>106,"descend")
		await walk(Vector2(x,92),4.)
		check(hero.position.y> -24 and hero.position.z<94,"ascend")
	await start(Vector3(30,-28.2,147))
	check(road.current.get("title","")=="Выход к реке","secret portal")
	road.interact()
	await wait_steps(18)
	check(not road.below and hero.position.y> -8 and hero.is_on_floor(),"return")
	quit(failures)
