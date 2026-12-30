extends SceneTree

## Start-menu background stills of an offline bot match (tools/menu_background_shot.sh). The game is 2D, so it cannot use gs-game's
## spectator camera: it films the client's own view with every CanvasLayer (HUD) hidden.

const CLIENT := "res://game/client/hungry_client.tscn"
const INTERVAL := 2.0
const HungryBot := preload("res://game/hungry_bot.gd")
## A crowded arena and time for the bots to grow apart in size before the first still.
const MIN_BOTS := 40
const WARMUP := 45.0
## World units around a monster that count as its fight, and the zoom that frames about that much.
const CROWD_RADIUS := 800.0
const ZOOM := 0.75

var _steered := 0

var _out := "screenshots/menu_background"
var _shots := 30
var _bots := 16


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.split("=", true, 1)
		if kv.size() < 2:
			continue
		match kv[0]:
			"--out": _out = kv[1]
			"--background": _shots = kv[1].to_int()
			"--bots": _bots = kv[1].to_int()
	_run()


func _run() -> void:
	var dir := ProjectSettings.globalize_path("res://%s/hungry" % _out)
	DirAccess.make_dir_recursive_absolute(dir)
	var client: Node = (load(CLIENT) as PackedScene).instantiate()
	client.set("force_offline", true)
	client.set("offline_bots", maxi(_bots, MIN_BOTS))
	# The tree is not running yet in _initialize, so the client's _ready (which builds `platform`) waits for the first frame.
	await process_frame
	root.add_child(client)
	await process_frame
	var platform: Object = client.get("platform")
	if platform == null:
		printerr("REALMATCH_BG hungry: the client built no platform")
		quit(1)
		return
	var waited := 0.0
	while not platform.is_shown() and waited < 60.0:
		await create_timer(0.25).timeout
		waited += 0.25
	_film(client)
	await create_timer(WARMUP).timeout
	var saved := 0
	for i in _shots:
		await create_timer(INTERVAL).timeout
		for layer: Node in root.find_children("*", "CanvasLayer", true, false):
			(layer as CanvasLayer).visible = false
		await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png("%s/bg_%03d.png" % [dir, i]) == OK:
			saved += 1
	print("REALMATCH_BG hungry: %d stills" % saved)
	quit(0 if saved > 0 else 1)


## The idle local player plays like a bot, and the camera watches the biggest crowd instead of it.
func _film(client: Node) -> void:
	var world: Object = client.get("world")
	var sampler: Object = client.get("sampler")
	var camera: Object = client.get("camera")
	sampler.set("command_source", func() -> Variant:
		_steered += 1
		var me: Object = world.monster_for(1)
		return HungryBot.commands_for(world, [me], _steered)[0] if me != null else null)
	camera.set("monster_source", func() -> Variant: return null)
	camera.set("position_source", func() -> Variant: return _crowd(world))
	camera.set("base_zoom", ZOOM)
	camera.set("zoom_exponent", 0.0)
	camera.set("follow_sec", 0.4)


## Where the most mass is gathered: monsters near each other, bigger ones counting for more.
func _crowd(world: Object) -> Variant:
	var alive: Array = world.monsters().filter(func(m: Object) -> bool: return m.alive)
	var best: Variant = null
	var best_score := 0.0
	for a: Object in alive:
		var at: Vector2 = a.centre()
		var sum := Vector2.ZERO
		var score := 0.0
		for b: Object in alive:
			var there: Vector2 = b.centre()
			if at.distance_to(there) <= CROWD_RADIUS:
				var weight := sqrt(maxf(b.spread_radius(), 1.0))
				sum += there * weight
				score += weight
		if score > best_score:
			best_score = score
			best = sum / score
	return best
