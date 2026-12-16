extends "res://scripts/Masonry.gd"

# Rows 6–7 descend to the old watercourse. Both stairways meet again below.
const PLAN := [
	"###############",
	"#b...##..T#..$#",
	"#..s.##...##.##",
	"###.###.####.##",
	"#...c..@..m...#",
	"#.###.###.###.#",
	"#####.###.#####",
	"#####.###.#####",
	"##....###....##",
	"##.##.###.##.##",
	"#$.##..p..##.##",
	"##.###...###.##",
	"#..p...=...p..#",
	"##.###...###.##",
	"##....s.s....##",
	"####.##.##.####",
	"##.$.##m##...>#",
	"###############"
]
var markers := []
var monsters := []
const START := Vector3(-35,-24,67)

func point(col: int,row: int) -> Vector3:
	return Vector3(col*5,-clampf(row-5.5,0,2)*2.1,row*5)

func build() -> void:
	position = START
	piece(Vector3(35,6.6,42.),Vector3(76.,.42,90.),ROCK)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4215
	for row in range(1,PLAN.size()-1):
		for col in range(1,14):
			var symbol: String = PLAN[row][col]
			if symbol=="#": continue
			var p := point(col,row)
			var ramp := row in [6,7]
			var cave := row>=8 and row<=13
			var base := ROCK if cave else STONE
			var high := 5.85 if cave else 4.35
			if row in [8,13]: piece(p+Vector3.UP*5.37,Vector3(5.2,2.06,5.2),ROCK,true)
			if ramp: stairs(p+Vector3(0,1.05,-2.5),4.97,5.,-2.1)
			elif row==12:
				piece(p-Vector3.UP*(.15 if col==7 else .39),Vector3(5.,.3,5.),ROCK if col!=7 else WOOD,true)
			else: piece(p-Vector3.UP*.18,Vector3(5.,.36,5.),base,true)
			piece(p+Vector3.UP*(high+.26),Vector3(5.2,.52,5.2),base,true,Vector3(.397 if ramp else 0.,0,0))
			for dir in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				if PLAN[row+dir.y][col+dir.x]!="#": continue
				var side := Vector3(dir.x,0,dir.y)
				var wall := p+side*2.88+Vector3.UP*2.35
				var dim := Vector3(.84,7.8,5.14) if dir.x else Vector3(5.14,7.8,.84)
				piece(wall,dim,base,true)
				if cave:
					for j in 3:
						var q := p+side*rng.randf_range(2.46,3.55)+side.cross(Vector3.UP)*(j-1)*1.67
						piece(q+Vector3.UP*rng.randf_range(1.,3.4),Vector3(3.,7.,3.),ROCK,false,Vector3(.15,rng.randf()*3,.23),3)
				elif not ramp:
					for y in [.18,3.61]: piece(wall+Vector3.UP*(y-2.35),dim*Vector3(1.,0.,1.)+Vector3(.31,.28,.31),BEAM)
			if not ramp and (row+col)%3==0:
				torch(p+Vector3(-1.96,2.1,1.87),9.)
				piece(p+Vector3(-2.16,high*.5,2.05),Vector3(.4,high,.4),BEAM,true)
			if cave:
				piece(p+Vector3(1.81,5.42,-1.69),Vector3(2.,3.4,1.71),ROCK,false,Vector3(.18,0,3.18),2)
			if row==14:
				for x in [-2.,2.]:
					piece(p+Vector3(x,1.94,-1.94),Vector3(.65,3.9,.65),STONE,true,Vector3.ZERO,1)
					piece(p+Vector3(x,3.85,-1.94),Vector3(1.18,.55,1.18),STONE)
			match symbol:
				"b":
					bed(p)
					bed(p+Vector3.RIGHT*1.6)
				"c":
					for j in 14:
						var bar := p+Vector3(-2.45+j*.24,1.95,-.94)
						piece(bar,Vector3(.083,4.1,.083),IRON,false,Vector3.ZERO,1)
					barrier(p+Vector3(-.84,1.95,-.94),Vector3(3.35,4.,.13))
					bed(p+Vector3(-1.,0,-1.76))
				"T":
					table(p)
					for x in [-.79,.79]:
						for k in 9: piece(p+Vector3(x,4.1-.27*k,0),Vector3(.07,.31,.07),IRON)
					barrel(p+Vector3.RIGHT*1.9)
				"$":
					piece(p+Vector3.UP*.4,Vector3(1.49,.78,.92),WOOD,true)
					for x in [-.51,.51]: piece(p+Vector3(x,.41,0),Vector3(.15,.83,.97),IRON)
					piece(p+Vector3(0,.52,-.49),Vector3(.28,.28,.06),LIGHT)
					markers.append([p,"Сокровище"])
				"@": markers.append([p,"На поверхность"])
				">": markers.append([p,"Выход к реке"])
				"p","s","m": monsters.append([p,{"p":3,"s":1,"m":2}[symbol]])
			if symbol in ["$","@",">","="]: torch(p+Vector3(1.46,1.8,1.27),10.)
			if row==5 and col in [1,13]:
				for i in 3: barrel(p+Vector3(-1.33+i*1.25,0,1.24))
	bake()
