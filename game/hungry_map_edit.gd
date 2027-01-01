extends RefCounted
## Wires gs-game's 2D map editor (F9) to the solo client: the camera, the arena's spawn sites and the live re-lay of the grid.

const HungryWorld := preload("hungry_world.gd")
const HungryMapConfig := preload("hungry_map_config.gd")

static var _shown: Array[Dictionary] = []


## Before the workbench starts: adds the spawn-override set to [param wb], has the player stack read it, and builds the editor once the workbench api exists (next frame).
static func setup(host: Node, wb: GSGameWorkbench, world: HungryWorld, camera_fn: Callable) -> void:
	var spawn_set := GSSpawnOverrides.make_set(HungryMapConfig.GAME_ID)
	wb.add_set(spawn_set, "Spawn points (per preset)")
	if world != null and world.player_stack != null:
		world.player_stack.use_spawn_overrides(spawn_set)
	attach.bind(host, wb, world, camera_fn).call_deferred()


## Builds the mode under [param host] for [param wb]; nothing when the editor addon is absent or the workbench has no api.
static func attach(host: Node, wb: GSGameWorkbench, world: HungryWorld, camera_fn: Callable) -> void:
	if wb == null or wb.api == null or world == null or not GSGameMapEditMode.available():
		return
	var mode := GSGameMapEditMode.new()
	mode.name = "MapEdit"
	mode.workbench = wb
	mode.camera2d_fn = camera_fn
	mode.map_id_fn = func() -> String: return String(world.preset.id) if world.preset != null else ""
	mode.shown_fn = func() -> Array[Dictionary]: return shown(world)
	mode.typing_fn = func() -> bool: return GSGameWorkbench.text_has_focus(host.get_viewport().gui_get_focus_owner())  # hot-script: menu editor or admin tool, driven by input. Per-tick work here: WRITE IT IN RUST.
	mode.world_fn = func() -> Node: return world  # hot-script: menu editor or admin tool, driven by input. Per-tick work here: WRITE IT IN RUST.
	host.add_child(mode)
	var rt := wb.api.runtime as GSProfileRuntime
	if rt != null:
		var live := func(kind: String, id: String, _rev: int) -> void: apply_live(world, kind, id)
		rt.profile_changed.connect(live)
		mode.tree_exiting.connect(func() -> void: rt.profile_changed.disconnect(live))


## The arena's spawn sites as editor entries.
static func shown(world: HungryWorld) -> Array[Dictionary]:
	_shown.clear()
	if world == null or world.player_stack == null or world.player_stack.spawns == null:
		return _shown
	for site: GSSpawnSite in world.player_stack.spawns.sites():
		var e := GSSpawnOverrides.entry_of(site)
		e["id"] = String(site.id)
		_shown.append(e)
	return _shown


## A saved `spawn` profile for the arena in play lays the grid again with it.
static func apply_live(world: HungryWorld, kind: String, id: String) -> void:
	if world == null or world.preset == null or kind != GSSpawnOverrides.KIND or id != String(world.preset.id):
		return
	if world.player_stack != null:
		world.player_stack.refresh_spawns()
