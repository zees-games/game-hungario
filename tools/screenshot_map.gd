extends SceneTree

const HungryCamera := preload("../game/client/hungry_camera.gd")
const HungryConfig := preload("../game/hungry_config.gd")
const HungryContent := preload("../game/hungry_content.gd")
const HungryPresentation := preload("../game/client/hungry_presentation.gd")
const HungrySound := preload("../game/client/hungry_sound.gd")
const HungryHud := preload("../game/client/hungry_hud.gd")
const HungrySettings := preload("../game/client/hungry_settings.gd")
const HungryPreset := preload("../game/hungry_preset.gd")
const HungryRenderer := preload("../game/client/hungry_renderer.gd")
const HungryWorkshop := preload("../game/hungry_workshop.gd")
const HungryWorld := preload("../game/hungry_world.gd")

## Renders one of this game's modes to `screenshots/` so a person can look at the level.
##
## [b]`tools/screenshot_menus.gd` renders the SCREENS and nothing rendered the world.[/b]
## Every check this project has over a mode asserts a simulated value — where a monster
## ended up, how much food is alive, how wide a gap is — and a level that is the wrong
## scale, drawn in the wrong place or not drawn at all passes every one of them. This
## family has shipped a 0 x 0 `Control` twice and a black screen once for exactly that
## reason.
##
##     tools/screenshot_map.sh warrens
##     tools/screenshot_map.sh warrens --admin   # also a beacon, and a blind
##     tools/screenshot_map.sh warrens --ballot  # also the HUD under an open ballot
##     tools/screenshot_map.sh warrens --avatar  # the rider close up (tools/avatar_shot.sh): warrens_avatar.png
##
## [b]Not `--headless`[/b]: that gives a null renderer and a 64 x 64 viewport, and every
## frame it saves is empty — which is worse than no screenshot because it looks like one.

const OUT_DIR := "res://screenshots"
const SETTLE := 4
## How far the `--avatar` shot zooms in on the player's rider.
const AVATAR_ZOOM := 3.0

var _world: HungryWorld = null
var _renderer: HungryRenderer = null
var _camera: HungryCamera = null
var _hud: HungryHud = null

## `--touch`: draws the touch Menu button over the HUD. Run at phone size, 844x390, to see it.
var _touch := false
var _shots: Array[Dictionary] = []
var _at := 0
var _wait := SETTLE
## Whether the current shot has been set up. Not `_wait == SETTLE`: a shot may settle longer.
var _prepared := false
var _finished := false

## Where the player is put, and whether [method _boot] has run. See [method _process].
var _stand_at := Vector2.INF
var _booted := false


func _initialize() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var wanted := &"warrens"
	# [b]Where the player stands, and what the files are called.[/b] The default spot is
	# the one every level so far has been looked at from; `--at=x,y` puts the player
	# somewhere a level's own feature is — the reef's lagoon is 632 units east of the
	# default and invisible from it, which is how this option came to exist — and
	# `--name=` keeps those framings from overwriting the default ones.
	var at := Vector2.INF
	var tag := ""
	var admin := false
	var fx := false
	var ballot := false
	var workshop := false
	var readme := false
	var avatar := false
	_touch = false

	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--at="):
			var parts := argument.trim_prefix("--at=").split(",")

			if parts.size() == 2:
				at = Vector2(float(parts[0]), float(parts[1]))
		elif argument.begins_with("--name="):
			tag = "_" + argument.trim_prefix("--name=")
		elif argument == "--touch":
			_touch = true
		elif argument == "--admin":
			admin = true
		elif argument == "--fx":
			fx = true
		elif argument == "--ballot":
			ballot = true
		elif argument == "--readme":
			readme = true
		elif argument == "--avatar":
			avatar = true
		elif argument == "--workshop":
			# A fixture pack map (solo), through the same workshop path the map menu uses.
			workshop = true
			wanted = &"ruin"
		elif not argument.begins_with("-"):
			wanted = StringName(argument)

	var preset := HungryPreset.for_id(wanted)

	if workshop:
		preset = _workshop_preset()

	_add_world(preset)

	var built := _world.setup()

	if not built.ok:
		push_error(str(built.error))
		quit(1)
		return

	_stand_at = at

	# [b]Everything past this point waits for the first frame.[/b] `setup()` adds the
	# world's `GSMatch` as a child, and a node added from `SceneTree._initialize` does not
	# get `_ready` until the tree's first iteration — the root is not inside the tree yet —
	# so the match has built no scoreboard, and starting it, adding a player and ticking
	# died on four "Nonexistent function ... in base 'Nil'" errors at every startup. They
	# read like missing methods rather than like a node that had not started, and the
	# frames still came out because the world limped on without a match.
	# `tools/screenshot_menus.gd` seeds its monsters on the first frame for the same reason.

	if avatar:
		_shots = _plan_avatar(wanted, tag)
	else:
		_shots = _plan_readme(wanted, tag, preset) if readme else _plan_shots(wanted, tag, preset, fx, ballot, admin)
	print("renderer: %s | %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()])


func _add_world(preset: HungryPreset) -> void:
	_world = HungryWorld.new()
	_world.name = "World"
	_world.preset = preset
	_world.register_service = false
	_world.world_seed = 20260913
	root.add_child(_world)


## The avatar shot (`--avatar`): the player's rider close up, among a few other monsters,
## so the person on the monster is the subject and not a dot in an arena.
func _plan_avatar(wanted: StringName, tag: String) -> Array[Dictionary]:
	return [{"name": "%s%s_avatar" % [wanted, tag], "mass": 0.0, "whole": false, "crowd": true, "avatar": true}]


## The frames to take: see the three framings and the optional ones below.
func _plan_shots(wanted: StringName, tag: String, preset: HungryPreset, fx: bool, ballot: bool, admin: bool) -> Array[Dictionary]:
	# [b]Three framings, because the level is three different claims.[/b] The whole arena
	# says the shape reads; a player's own view says the scale does — a gate is only a gate
	# if it looks like one from where a player sits — and the grown view is the one that
	# says the mode still draws when the camera has zoomed out, which is the framing
	# nothing in this project had ever rendered.
	var shots: Array[Dictionary] = [
		{"name": "%s%s_arena" % [wanted, tag], "mass": 0.0, "whole": true},
		{"name": "%s%s_gate" % [wanted, tag], "mass": 0.0, "whole": false},
		{"name": "%s%s_grown" % [wanted, tag], "mass": preset.win_mass * 0.55, "whole": false},
		# The countdown before a mode-vote ballot, under the round clock, with the chat line
		# that announced it in the feed beside it — the two have to read as one thing and
		# neither may sit on the other.
		{"name": "%s%s_vote" % [wanted, tag], "mass": 0.0, "whole": false, "vote": true},
	]

	# An administrator's two marks, which are drawn and not simulated, so nothing but a
	# frame can say whether they read. The beacon frame has one beaconed monster on screen
	# and one far off it, so the ring, the ripple, the edge pointer and the minimap's ring
	# are all in one picture; the blind frame is this player's own screen, blacked out
	# under the HUD, which is the one frame where "the blind covers the viewport" means
	# anything at all — a headless viewport is 64 x 64.
	# Both of gs-fx's effects, through the real presentation layer: a burst beside the
	# player and a few mouthfuls round it. See [method _fx].
	# Before the grown frame, which feeds the player and does not give it back: a pop is
	# sized for a starting monster's mouthful.
	if fx:
		shots.insert(2, {"name": "%s%s_fx" % [wanted, tag], "mass": 0.0, "whole": false, "fx": true})

	# The HUD under a ballot, drawn where and as the client shell draws one (its notice
	# overlay's column: 16 px in from the right, 110 px down, a third of the frame wide), with
	# five more monsters so the leaderboard has the rows it has in a real round. The shell's
	# ballot is the one thing on this screen the game does not place, so only a frame says
	# whether the game made room for it. Settles for longer: the HUD eases out of its way.
	if ballot:
		shots.append({"name": "%s%s_ballot" % [wanted, tag], "mass": 0.0, "whole": false, "ballot": true, "settle": 40})

	if admin:
		shots.append({"name": "%s%s_beacon" % [wanted, tag], "mass": 0.0, "whole": false, "beacon": true})
		shots.append({"name": "%s%s_blind" % [wanted, tag], "mass": 0.0, "whole": false, "blind": true})

	return shots


## The frames the README's Screenshots section uses (`--readme`): a populated round, not an
## empty level. Every one has the crowd of [method _crowd] in it.
func _plan_readme(wanted: StringName, tag: String, preset: HungryPreset) -> Array[Dictionary]:
	return [
		{"name": "%s%s_rm_arena" % [wanted, tag], "mass": 0.0, "whole": true, "crowd": true},
		{"name": "%s%s_rm_hud" % [wanted, tag], "mass": 90.0, "whole": false, "crowd": true, "hud": true},
		{"name": "%s%s_rm_eating" % [wanted, tag], "mass": 0.0, "whole": false, "crowd": true, "fx": true, "hud": true},
		{"name": "%s%s_rm_encounter" % [wanted, tag], "mass": 0.0, "whole": false, "crowd": true, "encounter": true, "hud": true},
		{"name": "%s%s_rm_grown" % [wanted, tag], "mass": preset.win_mass * 0.4, "whole": false, "crowd": true, "hud": true},
	]


const CROWD_NAMES: Array = ["Gulp", "Nibbler", "Maw", "Pip", "Munch", "Snap", "Bloop", "Rumble"]
const CROWD_MASSES: Array = [35.0, 90.0, 260.0, 55.0, 600.0, 140.0, 40.0, 1000.0]


## Eight more monsters of very different sizes spread over the arena, as a mid-round arena has.
func _crowd() -> void:
	var names: Array = CROWD_NAMES
	var masses: Array = CROWD_MASSES
	var bounds := _world.arena.bounds

	for i in names.size():
		var id := i + 2

		if _world.monster_for(id) != null:
			continue

		_world.add_player(id, names[i])
		var angle := TAU * i / names.size() + 0.4
		var at := bounds.get_center() + Vector2(cos(angle) * bounds.size.x * 0.3, sin(angle) * bounds.size.y * 0.3)
		_world.spawn(id, _room_for(at, 60.0 + masses[i] * 0.1))
		_world.feed_player(id, masses[i] - HungryContent.START_MASS)

	_world.tick({})


## A bigger and a smaller monster right beside the player, who is in between: one ring
## green, one red.
func _encounter() -> void:
	var me := _world.monster_for(1)
	_world.feed_player(1, 150.0)
	var centre := me.centre()

	for pair in [[2, Vector2(190.0, -10.0), 26.0], [3, Vector2(-420.0, -70.0), 700.0]]:
		var monster := _world.monster_for(pair[0])
		var target: Vector2 = centre + pair[1]
		monster.pieces[0].state.position = _room_for(target, monster.pieces[0].radius() * 1.2)
		_world.feed_player(pair[0], float(pair[2]) - monster.mass())


## A fixture pack map (solo), through the same workshop path the map menu uses.
func _workshop_preset() -> HungryPreset:
	DirAccess.make_dir_recursive_absolute("user://ws_shot/")
	var doc := FileAccess.open("user://ws_shot/ruin.json", FileAccess.WRITE)
	doc.store_string(JSON.stringify({"id": "ruin", "name": "Ruin", "preset": "classic", "blocks": [
		[0.45, 0.0, 0.12], [0.35, 0.3, 0.07], [-0.5, 0.25, 0.14], [-0.2, -0.5, 0.1],
		[0.1, -0.6, 0.06], [0.0, 0.0, 0.09],
	]}))
	doc.close()
	var index := GSContentIndex.new()
	index.set_session(GSContentIndex.SESSION_SOLO)
	index.add_pack({"content_id": "fixture/ruins", "version": "1.0.0", "prefix": "user://ws_shot/",
		"session": GSContentIndex.SESSION_SOLO, "source": &"subscription",
		"provides": {"schema": 1, "title": "Fixture Pack", "kinds": ["map"], "entries": [
			{"kind": "map", "id": "ruin", "name": "Ruin", "scene": "ruin.json", "map_kind": "arena"}]}})
	var shop := HungryWorkshop.new()
	shop.follow(index)
	return shop.preset_for(&"ruin")


## The half of the setup that needs the world's nodes to have had `_ready`: see the note
## at the end of [method _initialize].
func _boot() -> void:
	var at := _stand_at

	_world.start(0)

	# A player in it, THEN live, then put where the frame wants them. A world that has not
	# reached LIVE throws the arrangement away at the transition — and gs-match stays in
	# warmup until somebody has joined, so the loop that used to run first, with nobody in
	# the world, ran out its five seconds still in warmup; the tick after the player was
	# added was the reset, and it respawned them at a safe spawn. Every `--at` and every
	# default player's-view frame until 2026-09-24 was wherever that spawn liked (found
	# framing the warrens' den: `--at=640,0` and the default came out identical).
	_world.add_player(1, "Chomp")

	for _i in range(_world.tick_rate * 5):
		if _world.match_node.is_live():
			break

		_world.tick({})

	_world.spawn(1, at if at != Vector2.INF
		else Vector2(0.0, _world.arena.bounds.size.y * 0.36))
	_world.tick({})

	_camera = HungryCamera.framing(
		func() -> Object: return _world.monster_for(1), _world.arena
	)
	root.add_child(_camera)
	_camera.make_current()

	_renderer = HungryRenderer.new()
	_renderer.name = "Renderer"
	root.add_child(_renderer)
	_renderer.bind(_world, _camera, 1)

	# The HUD, for the last frame only: the level frames are about the level. On a canvas
	# layer, as the client has it, or the camera would carry it off the screen.
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	root.add_child(layer)
	_hud = HungryHud.new()
	_hud.name = "Hud"
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_hud)
	_hud.build(_world, null, 1)
	_hud.visible = false

	if _touch:
		# The real gs-menu in touch mode: only a frame says whether its Menu button shares a corner.
		var menu := GSMenu.new()
		menu.name = "GameMenu"
		var settings := HungrySettings.new()
		settings.config.touch = &"on"
		menu.config = settings.config
		layer.add_child(menu)
		var _built := menu.setup()


## Frame sequence after each still (GS_SHOT_FRAMES, set by the .sh); see GSShotSeq. The state machine holds still while it records, and `_seq_end` defers the quit until it is done.
var _seq := GSShotSeq.new()
var _seq_active := false
var _seq_end := false


func _seq_begin(path: String) -> void:
	if _seq.enabled():
		_seq.begin(path)
		_seq_active = true



func _process(_delta: float) -> bool:
	if _seq_active:
		_seq_active = _seq.step(root)
		return false
	if _seq_end:
		return true
	if _finished:
		return false

	# The first frame is the first moment every node added in `_initialize` has had
	# `_ready`, so it is spent booting rather than on a shot.
	if not _booted:
		_booted = true
		_boot()
		return false

	if _at >= _shots.size():
		_finished = true
		quit(0)
		return false

	var shot: Dictionary = _shots[_at]

	if not _prepared:
		_prepared = true
		_prepare(shot)

	_wait -= 1

	if _wait > 0:
		_renderer.queue_redraw()
		return false

	# Every monster in the frame, not only the player: the beacon frame spawns two more
	# with one tick to be pushed out, and a frame of a body inside a rock is a level bug
	# report that the level did not earn. Printed rather than fixed, because the game is
	# what does the pushing and the tool must not hide it when the game does not.
	for line in _overlaps():
		push_error("%s: %s" % [shot["name"], line])

	var image := root.get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, shot["name"]]
	image.save_png(ProjectSettings.globalize_path(path))
	print("wrote %s (%d x %d)" % [path, image.get_width(), image.get_height()])
	_seq_begin(ProjectSettings.globalize_path(path))

	_at += 1
	_prepared = false
	_wait = SETTLE if _at >= _shots.size() else int(_shots[_at].get("settle", SETTLE))
	return false


## Sets up one shot: the player's mass, the camera framing and whatever the shot shows.
func _prepare(shot: Dictionary) -> void:
	var monster := _world.monster_for(1)

	if shot.has("crowd") or shot.has("ballot"):
		# The presentation layer applies the player's saved window size on setup, which
		# turned a 1280 x 720 run into 1280 x 800 after the first frame.
		root.size = Vector2i(1280, 720)

	if float(shot["mass"]) > 0.0 and monster != null:
		# The default spot is chosen for the starting monster's view, and in the
		# gauntlet it is a slalom gate a grown one does not fit: fed there and left idle
		# it sat 190 units into a post (89 past the wall, before [refuge-outgrown-1]),
		# where any player steering would have walked out. So the grown frame moves it
		# to where its grown size fits first. Not under `--at`: a refuge frame is asking
		# exactly what happens to a monster that outgrows the room it stands in.
		if _stand_at == Vector2.INF and _world.layout != null:
			# With a margin: it eats what its new disc covers (495 -> 591 in the gauntlet).
			var grown := _world.tunables.mass_rules.radius_for(float(shot["mass"])) * 1.3
			monster.pieces[0].state.position = _room_for(monster.centre(), grown)

		_world.feed_player(1, float(shot["mass"]) - monster.mass())

	if shot.has("crowd"):
		_crowd()

	if shot.has("encounter"):
		_encounter()

	_frame_camera(bool(shot["whole"]))

	if shot.has("avatar"):
		# Zoomed in on the player's rider, held there: the rig's own zoom is for playing.
		_camera.zoom_with_size = false
		_camera.zoom = Vector2(AVATAR_ZOOM, AVATAR_ZOOM)

	if shot.has("hud"):
		_hud.visible = true
		_hud.refresh_leaderboard()

	if shot.has("vote"):
		_hud.visible = true
		# The client refreshes the board on its own cadence (`HungryClient`), not the
		# HUD, so without this the frame drew a board with its header and no rows.
		_hud.refresh_leaderboard()
		_hud.say("A vote for what plays next starts in 5s.", Color(0.62, 0.78, 1.0))
		_hud.vote_countdown(4, false)

	if shot.has("ballot"):
		_ballot()

	if shot.has("beacon"):
		_beacon_two()

	if shot.has("fx"):
		_fx()

	if shot.has("blind"):
		_hud.visible = true
		_world.monster_for(1).blinded = true
		# Straight to fully down: four settle frames are a sixth of the fade, and a frame
		# of a blind a quarter of the way down says nothing about the finished one.
		_hud.present_blind(1.0)

	_world.tick({})

	# A fed monster grows by hundreds of mass in one call, and a tick pushes it out of
	# the rocks BEFORE it eats — so on the tick after the feed it swallows the food its
	# new disc now covers, grows again, and is drawn overlapping a post by exactly that
	# growth (`[hungario-grown-1]`: 12.7 units in shallows_grown, 825 -> 919 mass). The
	# game pushes it out on the next tick; the frame was simply taken first. So tick on
	# until the player stands clear, as it would one tick later in any real round.
	if float(shot["mass"]) > 0.0:
		for _settle in range(30):
			if not _player_overlaps():
				break

			_world.tick({})


## The whole arena in one frame, or the rig following the player.
func _frame_camera(whole: bool) -> void:
	if whole:
		# The whole arena in one frame. The rig frames a monster, so it is turned off
		# rather than fought with: a camera being smoothed toward a target is a camera
		# that is somewhere else on the frame that gets saved.
		_camera.zoom_with_size = false
		_camera.clamp_to_arena = false
		_camera.follow_sec = 0.0
		_camera.monster_source = Callable()
		# And the rig's anchor pinned to the middle, through the spectating seam. Setting
		# the camera's position alone is undone on the next frame by the rig following
		# its anchor, which is still wherever the player stands — and this frame only
		# ever came out centred because the anchor used to be at the origin, where the
		# arena's centre also is, while the four startup errors (see `_initialize`)
		# kept the player from existing. With a live match the player is put at 0.36 of the height and the
		# whole-arena frame came out cropped by a third.
		var middle := _world.arena.bounds.get_center()
		_camera.position_source = func() -> Variant: return middle
		_camera.global_position = middle

		var fit := (
			root.get_visible_rect().size / (_world.arena.bounds.size * 1.04)
		)
		_camera.zoom = Vector2(minf(fit.x, fit.y), minf(fit.x, fit.y))
	else:
		_camera.zoom_with_size = true
		_camera.clamp_to_arena = true
		_camera.monster_source = func() -> Object: return _world.monster_for(1)
		_camera.position_source = Callable()
		# The zoom snapped rather than eased. At `zoom_sec` 0.45 against four frames
		# the gate and grown frames both came out at whatever zoom the ease had reached
		# from the whole-arena one — nearly the same zoom, so the grown frame did not
		# show the zoomed-out view it exists to show.
		_camera.zoom_sec = 0.0


## The nearest point to [param from] where a disc of [param radius] is clear of the rocks
## and inside the arena, searched in rings. [method HungryLayout.nearest_clear] walks out
## of one rock at a time and so cannot leave a gap that is narrower than the disc.
func _room_for(from: Vector2, radius: float) -> Vector2:
	var inside := _world.arena.bounds.grow(-radius)

	for ring in range(0, 60):
		for step in range(maxi(1, ring * 8)):
			var at := from + Vector2.RIGHT.rotated(TAU * step / maxf(1.0, ring * 8.0)) * ring * 40.0

			if inside.has_point(at) and not _world.layout.blocked(at, radius):
				return at

	return from


## Whether any of the player's pieces overlaps the level by more than half a unit.
func _player_overlaps() -> bool:
	var monster := _world.monster_for(1)

	if monster == null or _world.layout == null:
		return false

	for piece in monster.pieces:
		if _world.layout.blocked(piece.position(), piece.radius() - 0.5):
			return true

	return false


## Every piece of every monster that overlaps the level or crosses the arena's edge by
## more than half a unit, one line each.
func _overlaps() -> PackedStringArray:
	var out := PackedStringArray()

	if _world.layout == null:
		return out

	for monster in _world.monsters():
		for piece in monster.pieces:
			var deepest := 0.0

			for block in _world.layout.blocks:
				var depth := (block.z + piece.radius()) - piece.position().distance_to(
					Vector2(block.x, block.y)
				)
				deepest = maxf(deepest, depth)

			if deepest > 0.5:
				out.append("player %d overlaps a rock by %.1f (mass %.0f)" % [
					monster.id, deepest, piece.mass()
				])

			# The arena's edge as well: a refuge backed by a wall pushes an outgrown piece
			# out of its post and through the wall instead ([refuge-outgrown-1]).
			var inside := _world.arena.bounds.grow(-piece.radius())
			var at := piece.position()
			var past := maxf(
				maxf(inside.position.x - at.x, at.x - inside.end.x),
				maxf(inside.position.y - at.y, at.y - inside.end.y)
			)

			if past > 0.5:
				out.append("player %d is past the arena's edge by %.1f (mass %.0f)" % [
					monster.id, past, piece.mass()
				])

	return out


## A burst beside the player and four mouthfuls round it, drawn by the real
## [HungryPresentation] as the client draws them.
##
## [b]Restarted once spawned.[/b] A one-shot's first update ages it by the whole frame,
## and the frame this tool's first shot follows can be longer than a pop lives.
func _fx() -> void:
	var sound := HungrySound.make()
	root.add_child(sound)
	var presentation := HungryPresentation.new()
	presentation.name = "Presentation"
	presentation.config = HungryConfig.new()
	presentation.sound = sound
	root.add_child(presentation)
	var built := presentation.setup()

	if not built.ok:
		push_error(str(built.error))
		return

	var me := _world.monster_for(1).centre()
	presentation.present(0.016, me)
	presentation.on_burst(me + Vector2(170.0, -20.0), false)

	for offset in [Vector2(-90, -60), Vector2(-120, 40), Vector2(60, 90), Vector2(-30, 110)]:
		presentation.present(0.016, me)
		presentation.on_food_eaten(me + offset, 1)

	for particles in presentation.fx.find_children("*", "CPUParticles2D", true, false):
		(particles as CPUParticles2D).restart()


## Two more monsters, both beaconed: one beside the player, one in the far corner of the
## arena, which is off any player's screen and so is found by its edge pointer.
func _beacon_two() -> void:
	var me := _world.monster_for(1)

	if _world.monster_for(2) == null:
		_world.add_player(2, "Beaconed")
		# Where a starting monster fits: these are placed by hand, not by the game's own
		# safe spawn, and a hand placement inside a rock got one tick to come out (0.9
		# units still in a gauntlet post on the beacon frame).
		var small := _world.tunables.mass_rules.radius_for(HungryContent.START_MASS) * 1.3
		_world.spawn(2, _room_for(me.centre() + Vector2(360.0, -40.0), small))
		_world.add_player(3, "Far Away")
		_world.spawn(3, _room_for(_world.arena.bounds.position + Vector2(160.0, 160.0), small))

	_world.monster_for(2).beacon = true
	_world.monster_for(3).beacon = true
	_hud.visible = true
	_hud.refresh_leaderboard()


## Five more monsters and an open mode ballot over the HUD: see the `ballot` frame in
## [method _initialize]. The state is the shape gs-vote's ballot view sends, written out,
## because a real one needs a server's director and this frame is about the layout.
func _ballot() -> void:
	for id in range(2, 7):
		if _world.monster_for(id) == null:
			_world.add_player(id, ["Gulp", "Nibbler", "Maw", "Pip", "Chomp"][id - 2])
			_world.spawn(id, _world.arena.bounds.get_center() + Vector2(300.0 * id, -200.0 * (id % 3)))
			_world.feed_player(id, 40.0 * id)

	_hud.visible = true
	_hud.refresh_leaderboard()

	var layer := CanvasLayer.new()
	layer.name = "ShellBallot"
	layer.layer = 20
	root.add_child(layer)
	var box := VBoxContainer.new()
	box.anchor_left = 1.0
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = -16.0 - clampf(root.get_visible_rect().size.x * 0.34, 240.0, 360.0)
	box.offset_right = -16.0
	box.offset_top = 110.0
	box.offset_bottom = -16.0
	layer.add_child(box)
	var panel := GSBallotPanel.new()
	panel.ui_theme = GSUiTheme.space()
	panel.local_voter = "1"
	box.add_child(panel)
	panel.show_state({
		"open": true,
		"title": "Vote for the next mode",
		"command": "vote",
		"seconds": 25,
		"options": [
			{"id": "hungry_classic", "label": "Classic", "votes": 2},
			{"id": "hungry_frenzy", "label": "Frenzy", "votes": 1},
			{"id": "hungry_warrens", "label": "Warrens", "votes": 0},
			{"id": "hungry_reef", "label": "Reef", "votes": 1},
			{"id": "__keep__", "label": "Keep this mode", "votes": 0},
		],
		"voters": {"1": 0, "2": 0, "3": 1, "4": 3},
		"people": {"1": {"name": "Chomp"}, "2": {"name": "Gulp"}, "3": {"name": "Nibbler"}, "4": {"name": "Maw"}},
	})
