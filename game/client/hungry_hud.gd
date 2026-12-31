@tool
extends GSHud

const HungryBeacon := preload("hungry_beacon.gd")
const HungryBindings := preload("hungry_bindings.gd")
const HungryField := preload("../hungry_field.gd")
const HungryContent := preload("../hungry_content.gd")
const HungryEvents := preload("../net/hungry_events.gd")
const HungryMonster := preload("../hungry_monster.gd")
const HungryNetBridge := preload("../net/hungry_net_bridge.gd")
const HungryTouch := preload("hungry_touch.gd")
const HungryWorld := preload("../hungry_world.gd")

## Mass, the leaderboard, the clock, what you are carrying, the feed and a minimap.


var world: HungryWorld = null
var bridge: HungryNetBridge = null

## Whose monster this is.
var player_id: int = 0

## `func() -> HungryMonster`. Who the camera is actually looking at, which is somebody
## else while this player is dead. Optional; without it the status line just says dead.
var watching_source: Callable = Callable()

var mass_bar: GSStatBar = null

## The mass bar's number, drawn by a [Label] over the bar instead of by the bar itself.
var mass_label: Label = null
var leaderboard: GSTableView = null
var feed: GSFeedView = null
## The round clock, gs-ui's: the time on its plate, or the match's state as the line under
## it while there is no time to count. See [method piece_theme] for its colours.
var strip: GSScoreStrip = null

## The countdown before a mode-vote ballot, directly under the round clock's plate.
var vote_label: Label = null
var carry_label: Label = null
var status_label: Label = null
var minimap: Minimap = null

## The on-screen split and throw buttons, on a device that wants them.
var touch: HungryTouch = null

## An administrator's `blind`, over the arena and under the rest of the HUD.
var blind_overlay: ColorRect = null

## Seconds a blind takes to come down and to lift. Short, so it is unmistakably on, and
## not instant, so it reads as something done to the screen rather than a frame dropped.
const BLIND_FADE_SEC := 0.25

const BLIND_COLOUR := Color(0.01, 0.01, 0.015)

## The leaderboard makes room for a ballot: the shell draws ballots over the right-hand column, which the game cannot see, so it reads every visible Control in gs-ui's [code]gs_hud_cover[/code] group ([method covered_rect]).
## While one overlaps the board's corner the board keeps the corner and shrinks to the rows that fit, leader first and this player's own row last; not moved or faded, since who is winning decides the vote.

## The leaderboard's corner, in this HUD's own coordinates from the top-right.
## Pixels of dark outline behind every line of HUD text: the labels (through
## [method hud_theme]) and the feed.
const TEXT_OUTLINE := 5
const TEXT_OUTLINE_COLOUR := Color(0.05, 0.07, 0.14, 0.9)

## Seconds left at which the clock turns the theme's `low` red.
const LOW_CLOCK_SEC := 10.0

## Where the strip starts, and where the vote countdown starts under its plate.
const STRIP_TOP := 10.0
const VOTE_TOP := STRIP_TOP + GSScoreStrip.H + 6.0

const BOARD_LEFT := -280.0
const BOARD_RIGHT := -16.0
const BOARD_TOP := 16.0
const BOARD_BOTTOM := 280.0
const BOARD_ROWS := 10

## Space kept between the shrunk board and what covers the rest of its corner.
const BOARD_GAP := 8.0

## Rows the board has room for while something covers its corner, or -1 while nothing does.
## 0 hides it: a frame too short for even one row.
var _board_room: int = -1

## When [member vote_label] stops showing its last second, in [method Time.get_ticks_msec].
var _vote_until_msec: int = 0

## How long a countdown second stays up without the next one. Over a second, so a tick
## arriving a little late over the wire does not blink the line off between numbers.
const VOTE_LINGER_MSEC := 1500

## How long the countdown's last second stays up. See [method vote_countdown].
const VOTE_LAST_MSEC := 1000


## Everybody's position on one small rectangle.
class Minimap extends GSSimHungryMinimap:
	var world: HungryWorld = null
	var player_id: int = 0

	var background := Color(0.038, 0.045, 0.082, 0.78)
	var border := Color(0.30, 0.44, 0.72, 0.60)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(180.0, 180.0)

func build(p_world: HungryWorld, p_bridge: HungryNetBridge, p_player_id: int) -> void:
	world = p_world
	bridge = p_bridge
	player_id = p_player_id
	theme = hud_theme()

	# First, so every widget added below draws over it. See [member blind_overlay].
	blind_overlay = ColorRect.new()
	blind_overlay.name = "Blind"
	blind_overlay.color = BLIND_COLOUR
	# Not anchored to this HUD's rect: `GSHud` insets itself by the safe area, which would leave a frame of the arena showing round a blind.
	# Sized to the whole viewport in [method present_blind] instead.
	blind_overlay.set_anchors_preset(Control.PRESET_TOP_LEFT)
	blind_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blind_overlay.modulate.a = 0.0
	blind_overlay.visible = false
	add_child(blind_overlay)

	_build_stats()
	_build_board()
	_build_top()

	if HungryTouch.wanted():
		touch = HungryTouch.make()
		add_child(touch)
		touch.apply_safe_area()

	status_label = Label.new()
	status_label.name = "Status"
	status_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status_label.offset_top = -22.0
	status_label.offset_bottom = -4.0
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(status_label)


func _build_stats() -> void:
	mass_bar = GSStatBar.new()
	mass_bar.name = "Mass"
	mass_bar.format = "%d"
	mass_bar.suffix = " mass"
	mass_bar.show_bar = true
	# The number is [member mass_label]'s job; see there for why.
	mass_bar.show_text = false
	mass_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	mass_bar.offset_left = 20.0
	mass_bar.offset_top = -74.0
	mass_bar.offset_right = 300.0
	mass_bar.offset_bottom = -40.0
	mass_bar.ease_sec = 0.25
	add_child(mass_bar)
	mass_bar.bind(_mass_value)
	mass_bar.max_source = _mass_limit

	mass_label = Label.new()
	mass_label.name = "MassText"
	mass_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	mass_label.offset_left = 20.0
	mass_label.offset_top = -80.0
	mass_label.offset_right = 300.0
	mass_label.offset_bottom = -50.0
	mass_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mass_label)

	carry_label = Label.new()
	carry_label.name = "Carrying"
	carry_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	carry_label.offset_left = 20.0
	carry_label.offset_top = -36.0
	carry_label.offset_right = 400.0
	carry_label.offset_bottom = -12.0
	carry_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(carry_label)


func _build_board() -> void:
	leaderboard = GSTableView.new()
	leaderboard.name = "Leaderboard"
	leaderboard.max_rows = BOARD_ROWS
	leaderboard.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	leaderboard.offset_left = BOARD_LEFT
	leaderboard.offset_top = BOARD_TOP
	leaderboard.offset_right = BOARD_RIGHT
	leaderboard.offset_bottom = BOARD_BOTTOM
	add_child(leaderboard)
	leaderboard.set_columns([
		{"key": &"rank", "title": "#", "width": 0.4, "align": HORIZONTAL_ALIGNMENT_RIGHT},
		{"key": &"name", "title": "Monster", "width": 3.0},
		{"key": &"mass", "title": "Mass", "align": HORIZONTAL_ALIGNMENT_RIGHT},
	])

	feed = GSFeedView.new()
	feed.name = "Feed"
	feed.alignment = HORIZONTAL_ALIGNMENT_LEFT
	feed.newest_last = true
	feed.outline_size = TEXT_OUTLINE
	feed.outline_colour = TEXT_OUTLINE_COLOUR
	feed.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# Under gs-menu's "H Help" plate or touch Menu button (to y 66), in this corner (HungrySettings); at 16 the
	# plate sat on the feed's first line.
	feed.offset_left = 16.0
	feed.offset_top = 72.0
	feed.offset_right = 520.0
	feed.offset_bottom = 288.0
	add_child(feed)

	minimap = Minimap.new()
	minimap.name = "Minimap"
	minimap.world = world
	minimap.player_id = player_id
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.offset_left = -200.0
	minimap.offset_top = -200.0
	minimap.offset_right = -20.0
	minimap.offset_bottom = -20.0
	if HungryTouch.wanted():
		# The corner is the thumbs' cluster; park the map beside the mass bar.
		minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		minimap.offset_left = 340.0
		minimap.offset_right = 520.0
	add_child(minimap)
	# Under the blind, which is the first child. See [member blind_overlay].
	move_child(minimap, 0)


func _build_top() -> void:
	# Top centre, full width: the strip centres its plate on its own middle. Its own theme is
	# the accent; the plate and words are the menu theme's, set on this HUD by the menu.
	strip = GSScoreStrip.new()
	strip.name = "Clock"
	strip.theme = piece_theme()
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_top = STRIP_TOP
	strip.offset_bottom = STRIP_TOP + GSScoreStrip.H + 28.0
	add_child(strip)

	vote_label = Label.new()
	vote_label.name = "VoteCountdown"
	vote_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	# Offsets, because `set_anchors_preset` does not set them, and a centred label with
	# none is a zero-width column the text overflows out of to the right. Wide enough for
	# "Runoff in 3…" at any font this HUD uses, and under the clock rather than over it.
	vote_label.offset_left = -200.0
	vote_label.offset_right = 200.0
	vote_label.offset_top = VOTE_TOP
	vote_label.offset_bottom = VOTE_TOP + 24.0
	vote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vote_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vote_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.40))
	add_child(vote_label)


## Shows or hides the minimap. A player's setting.
func set_minimap_visible(shown: bool) -> void:
	if minimap != null:
		minimap.visible = shown


func follow(p_player_id: int) -> void:
	player_id = p_player_id

	if minimap != null:
		minimap.player_id = p_player_id


func _mass_value() -> float:
	var monster := world.monster_for(player_id) if world != null else null
	return monster.mass() if monster != null else 0.0


func _mass_limit() -> float:
	return world.preset.win_mass if world != null and world.preset != null else HungryContent.WIN_MASS


## The opening hints, with the keys as they are bound now (the table the Controls page rebinds).
func say_welcome(keys) -> void:
	say(
		"Move with the mouse — near is slow, far is fast.",
		Color(0.70, 0.78, 0.90)
	)
	say(
		"%s splits, %s ejects, %s throws. Let go of the mouse to gather." % [
			keys.key_for(HungryBindings.SPLIT), keys.key_for(HungryBindings.EJECT),
			keys.key_for(HungryBindings.THROW),
		],
		Color(0.70, 0.78, 0.90)
	)
	say(
		"%s is the board, %s is chat, %s is help, %s the modes, Escape is the menu and your loadout." % [
			keys.key_for(HungryBindings.SCOREBOARD), keys.key_for(HungryBindings.CHAT),
			keys.key_for(GSMenuBindings.HELP_ACTION), GSInputBinding.describe_action(&"gs_menu_maps"),
		],
		Color(0.62, 0.68, 0.78)
	)


func say(text: String, colour: Color = Color(0.88, 0.90, 0.94)) -> void:
	if feed != null:
		feed.add_text(text, colour)


## A chat line as gs-server delivered it.
func chat(payload: Dictionary) -> void:
	var who := String(payload.get("name", ""))
	var text := String(payload.get("text", ""))

	if text == "":
		return

	if who == "":
		say(text, Color(0.62, 0.78, 1.0))
		return

	feed.add_line([
		{"text": "%s: " % who, "colour": Color(0.72, 0.84, 1.0)},
		{"text": text, "colour": Color(0.92, 0.93, 0.95)},
	])


## Something happened to somebody. Driven from [signal HungryNetBridge.cue].
func note(kind: int, data: Dictionary) -> void:
	match kind:
		HungryEvents.Kind.DIED:
			feed.add_line([
				{"text": _name_of(int(data.get("second", 0))), "colour": Color(1.0, 0.85, 0.4)},
				{"text": " devoured ", "colour": Color(0.7, 0.72, 0.76)},
				{"text": _name_of(int(data.get("first", 0))), "colour": Color(0.95, 0.55, 0.5)},
			])

		HungryEvents.Kind.BURST:
			feed.add_line([
				{"text": _name_of(int(data.get("second", 0))), "colour": Color(1.0, 0.85, 0.4)},
				{"text": " burst ", "colour": Color(0.7, 0.72, 0.76)},
				{"text": _name_of(int(data.get("first", 0))), "colour": Color(0.95, 0.55, 0.5)},
				{"text": " into %d" % int(data.get("extra", 0)), "colour": Color(0.7, 0.72, 0.76)},
			])


func _name_of(id: int) -> String:
	var monster := world.monster_for(id) if world != null else null

	if monster != null:
		return monster.display_name

	return "somebody" if id == 0 else "Player %d" % id


## One second of the countdown before a mode-vote ballot. Driven from
## [signal HungryNetBridge.vote_cue_received].
func vote_countdown(seconds_left: int, runoff: bool) -> void:
	if vote_label == null:
		return

	vote_label.text = "%s in %d…" % ["Runoff" if runoff else "Mode vote", seconds_left]
	# The last second lingers exactly a second: nothing follows it but the ballot, and the
	# half second more read "Mode vote in 1…" under a ballot already open (a game_vote_all frame).
	_vote_until_msec = Time.get_ticks_msec() + (VOTE_LAST_MSEC if seconds_left <= 1 else VOTE_LINGER_MSEC)



## Rebuilds the leaderboard rows.
func refresh_leaderboard() -> void:
	if leaderboard == null or world == null:
		return

	var rows: Array[Dictionary] = []
	var rank := 1

	# The authority's ranking when there is one: a client only knows about the monsters
	# interest management has told it about, so ranking locally would put whoever happens
	# to be nearby at the top of the board.
	var authoritative: Array = bridge.board if bridge != null else []

	if not authoritative.is_empty():
		for row in authoritative:
			var id := int((row as Dictionary).get("id", 0))
			rows.append({
				&"rank": rank,
				&"name": _name_of(id),
				&"mass": int((row as Dictionary).get("mass", 0)),
				"highlight": id == player_id,
				"colour": HungryContent.colour_for(id),
			})
			rank += 1
	else:
		for monster in world.leaderboard(10):
			rows.append({
				&"rank": rank,
				&"name": monster.display_name,
				&"mass": int(monster.mass()),
				"highlight": monster.id == player_id,
				"colour": monster.colour,
			})
			rank += 1

	if _board_room > 0:
		rows = _top_and_me(rows, _board_room)

	leaderboard.set_rows(rows)


## The first [param room] rows, with this player's own row last in place of the one it pushes
## out when they are not among them. Ranks are kept, so "7  you" says where they stand.
static func _top_and_me(rows: Array[Dictionary], room: int) -> Array[Dictionary]:
	if rows.size() <= room:
		return rows

	var out: Array[Dictionary] = rows.slice(0, room)
	var mine := -1

	for i in rows.size():
		if bool(rows[i].get("highlight", false)):
			mine = i
			break

	if mine >= room:
		out[room - 1] = rows[mine]

	return out



## Rows the board shows while shrunk, or -1 when it has its corner. For a check and a bug report.
func board_room() -> int:
	return _board_room


## This game's accent over the theme the player picked: gold as the pieces' highlight, a light edge on their plates.
## The plate, words and outline are the theme's, so a light or high-contrast theme can change them. Static for render tools.
static func piece_theme() -> Theme:
	var t := Theme.new()
	var type := GSHudPiece.THEME_TYPE
	t.set_color(&"plate_edge", type, Color(1.0, 1.0, 1.0, 0.22))
	t.set_color(&"highlight", type, Color(1.0, 0.85, 0.40))
	return t


## The theme every [Label] in this HUD inherits: an outline so text reads over the pale arena, in the menu theme's ink once the menu follows this HUD (see [method accent_theme]).
static func hud_theme() -> Theme:
	var out := Theme.new()
	out.set_constant(&"outline_size", &"Label", TEXT_OUTLINE)
	out.set_color(&"font_outline_color", &"Label", TEXT_OUTLINE_COLOUR)
	return out


## What `HungryClient` hands gs-menu's `follow_hud` with this HUD: the pieces' accent and the
## Labels' outline width, laid over the theme the player picked, which then restyles the whole
## HUD live (Christian's first play test: a darker HUD a player can change in the menu).
static func accent_theme() -> Theme:
	var out := piece_theme()
	out.set_constant(&"outline_size", &"Label", TEXT_OUTLINE)
	return out


func describe() -> Dictionary:
	return {
		"player": player_id,
		"rows": leaderboard.row_count() if leaderboard != null else 0,
		"board_room": _board_room,
		"feed": feed.line_count() if feed != null else 0,
		"clock": strip.describe() if strip != null else null,
		"vote": vote_label.text if vote_label != null else "",
		"blind": blind_overlay.modulate.a if blind_overlay != null else 0.0,
		"touch": touch.describe() if touch != null else null,
	}
