extends Node
## Development helper, not used in normal play: run the game with
##   Godot --path godot -- --autotest=<output folder>
## It starts a run, steers / jumps on its own (the rider is kept alive), jumps through the street features
## (curves, market, intersections), saves screenshots and prints frame-time statistics, then quits.

var game = null
var out_dir := ""
var t := 0.0
var proc_ms: Array[float] = []
var shot_i := 0
var next_shot := 1.5
var next_move := 0.0
var phase := 0
var errors_seen := 0
var over_t := 0.0

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)

func _process(delta: float) -> void:
	t += delta
	if game == null:
		return
	proc_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	if phase == 0 and t > 2.5:
		phase = 1
		game.startGame()
	if phase >= 1 and game.state == game.STATE.PLAY:
		game.battery = clampf(game.battery, 60.0, 112.0)
		game.invulnT = maxf(game.invulnT, 0.2)
		if t > next_move:
			next_move = t + randf_range(0.4, 1.2)
			var r := randf()
			if r < 0.35:
				game.moveLane(-1)
			elif r < 0.7:
				game.moveLane(1)
			else:
				game.jump()
	# women ignore the helmet (as in the HTML game): after a game over, start a new run and keep going
	if phase >= 1 and game.state == game.STATE.OVER:
		over_t += delta
		if over_t > 1.5:
			over_t = 0.0
			game.startGame()
	if phase == 1 and t > 12.0:
		phase = 2
		game.dev_jumpCurve(0)
	if phase == 2 and t > 19.0:
		phase = 3
		game.dev_jumpMarket()
	if phase == 3 and t > 27.0:
		phase = 4
		game.dev_jumpBlind(1)
	if t > next_shot:
		next_shot = t + 2.5
		_shot()
	if t > 40.0:
		_report()
		get_tree().quit()

func _shot() -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return
	var p := out_dir.path_join("shot_%02d.png" % shot_i)
	img.save_png(p)
	shot_i += 1

func _report() -> void:
	if proc_ms.is_empty():
		return
	var s := proc_ms.duplicate()
	s.sort()
	var sum := 0.0
	for v in s:
		sum += v
	print("AUTOTEST frames=%d process_ms avg=%.2f p50=%.2f p95=%.2f max=%.2f distance=%.0f" % [s.size(), sum / s.size(), s[s.size() / 2], s[int(s.size() * 0.95)], s[s.size() - 1], game.distance])
