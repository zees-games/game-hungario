extends SceneTree

const HungryCamera := preload("../game/client/hungry_camera.gd")
const HungryContent := preload("../game/hungry_content.gd")
const HungryPreset := preload("../game/hungry_preset.gd")
const HungryRenderer := preload("../game/client/hungry_renderer.gd")
const HungryWorld := preload("../game/hungry_world.gd")

## Renders the start menu's picture of every mode: the whole arena with a few monsters in it, saved as
## game/map_previews/<mode>.png (the `image` of that mode in game/start.json). Needs a renderer:
##   xvfb-run -a godot --path . --resolution 640x360 --script tools/mode_previews.gd [-- <mode>...]

const OUT_DIR := "res://game/map_previews"
const MODES: PackedStringArray = ["classic", "frenzy", "gauntlet", "warrens", "reef", "shallows", "famine", "feast"]
## Frames each arena is drawn for before it is saved.
const SETTLE := 12
const MASSES: PackedFloat32Array = [900.0, 400.0, 160.0, 90.0, 60.0, 250.0]

var _world: HungryWorld = null
var _renderer: HungryRenderer = null
var _camera: HungryCamera = null
var _wanted := PackedStringArray()


func _initialize() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("-"):
			_wanted.append(argument)
	if _wanted.is_empty():
		_wanted = MODES
	_render_all.call_deferred()


## A coroutine rather than `_process`: one picture after another, then quit.
func _render_all() -> void:
	for mode in _wanted:
		if not _add_world(StringName(mode)):
			quit(1)
			return
		await process_frame
		_populate()
		for _i in SETTLE:
			_renderer.queue_redraw()
			await process_frame
		var path := "%s/%s.png" % [OUT_DIR, mode]
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
		print("wrote %s" % path)
		for node: Node in [_world, _renderer, _camera]:
			root.remove_child(node)
			node.queue_free()
	quit(0)


func _add_world(id: StringName) -> bool:
	_world = HungryWorld.new()
	_world.name = "World"
	_world.preset = HungryPreset.for_id(id)
	_world.register_service = false
	_world.world_seed = 20260913
	root.add_child(_world)
	var built := _world.setup()
	if not built.ok:
		push_error(str(built.error))
	return built.ok


## The half that needs the world's nodes to have had `_ready`: a live round with a few monsters, seen whole.
func _populate() -> void:
	_world.start(0)
	var bounds := _world.arena.bounds
	for i in MASSES.size():
		_world.add_player(i + 1, "")
	for _i in _world.tick_rate * 5:
		if _world.match_node.is_live():
			break
		_world.tick({})
	for i in MASSES.size():
		var angle := TAU * i / MASSES.size() + 0.4
		var want := bounds.get_center() + Vector2(cos(angle) * bounds.size.x * 0.3, sin(angle) * bounds.size.y * 0.3)
		_world.spawn(i + 1, _room_for(want, 60.0 + MASSES[i] * 0.1))
		_world.feed_player(i + 1, MASSES[i] - HungryContent.START_MASS)
	_world.tick({})

	var middle := bounds.get_center()
	_camera = HungryCamera.framing(func() -> Object: return _world.monster_for(1), _world.arena)
	root.add_child(_camera)
	_camera.make_current()
	_camera.zoom_with_size = false
	_camera.clamp_to_arena = false
	_camera.follow_sec = 0.0
	_camera.monster_source = Callable()
	_camera.position_source = func() -> Variant: return middle
	_camera.global_position = middle
	var fit := root.get_visible_rect().size / (bounds.size * 1.02)
	_camera.zoom = Vector2.ONE * minf(fit.x, fit.y)
	_renderer = HungryRenderer.new()
	_renderer.name = "Renderer"
	root.add_child(_renderer)
	_renderer.bind(_world, _camera, 1)


## The nearest point to [param from] where a disc of [param radius] is clear of the rocks and inside the arena.
func _room_for(from: Vector2, radius: float) -> Vector2:
	var inside := _world.arena.bounds.grow(-radius)
	for ring in 60:
		for step in maxi(1, ring * 8):
			var at := from + Vector2.RIGHT.rotated(TAU * step / maxf(1.0, ring * 8.0)) * ring * 40.0
			if inside.has_point(at) and (_world.layout == null or not _world.layout.blocked(at, radius)):
				return at
	return from
