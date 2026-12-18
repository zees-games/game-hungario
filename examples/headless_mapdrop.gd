extends GSGameCheckSuite

## Maps handed to Hungario outside the game (HungryMapImport.wire on gs-map's GSMapImport): checked, copied, listed.
## Anything else is refused out loud, and a client of a server refuses every drop. Details: docs/comment-notes.md.
## [codeblock] ./game.sh test headless_mapdrop [/codeblock]

const HungryDropped := preload("../game/hungry_dropped.gd")
const HungryMapImport := preload("../game/hungry_map_import.gd")

const SOURCE := "user://zz_headless_mapdrop_src"
const MAP := "zz_mapdrop_drop"
const DROPPED := "user://maps/zz_mapdrop_drop.json"
const SECTIONS := 3


## What the acceptor needs of the client: its catalogue, and whether it is the authority (solo).
class FakeGame extends Node:
	var catalogue: HungryDropped = null
	var authoritative := true

	func dropped_has(id: StringName) -> bool:
		return catalogue.files.has(String(id))

	func title_of(id: StringName) -> String:
		return str(catalogue.docs.get(String(id), {}).get("name", ""))


var _said := PackedStringArray()


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	var entered := 0
	var finished := 0
	_clean()
	_test_no_user_maps()
	entered += 1
	_test_args()
	finished += 1
	var game := FakeGame.new()
	game.catalogue = HungryDropped.new()
	game.catalogue.load_all()
	add_child(game)
	entered += 1
	_test_intake(game)
	finished += 1
	entered += 1
	await _test_attach(game)
	finished += 1
	game.queue_free()
	_clean()
	_report_sections(entered, finished, SECTIONS)


## A fresh install has no user://maps: load_all must not list a missing folder (an engine ERROR there failed every
## browser Solo launch in the release smoke on 2026-12-18). Only an empty folder is removed, so nothing a player dropped is lost.
func _test_no_user_maps() -> void:
	var maps := HungryDropped.USER_MAPS
	if DirAccess.dir_exists_absolute(maps) and DirAccess.get_files_at(maps).is_empty() and DirAccess.get_directories_at(maps).is_empty():
		DirAccess.remove_absolute(maps)
	if DirAccess.dir_exists_absolute(maps):
		return
	var fresh := HungryDropped.new()
	fresh.load_all()
	_check(fresh.files.is_empty() and not DirAccess.dir_exists_absolute(maps), "a fresh install with no user://maps loads nothing and creates nothing")


## A GSMapImport under the suite wired to [param game]'s catalogue, as the client builds it.
func _make(game: FakeGame, host: Node = null) -> GSMapImport:
	var importer := GSMapImport.install(host if host != null else self, false)
	HungryMapImport.wire(game.catalogue, importer, func() -> bool: return game.authoritative)
	return importer


func _test_args() -> void:
	print("-- the command line: config options are not drops, --map-path and bare paths are")
	var folder := ProjectSettings.globalize_path(SOURCE.path_join("args"))
	DirAccess.make_dir_recursive_absolute(folder)
	var scratch := FakeGame.new()
	scratch.catalogue = HungryDropped.new()
	add_child(scratch)
	var importer := _make(scratch)
	var intake := importer.intake
	var kept: PackedStringArray = intake.call(&"strip_config_args", PackedStringArray(["--hungry-feed_lines", folder, "--gs_net.port", folder,
		"--hungry-show_names", folder, "--hungry-no_such_key", folder, "--hungry-seed_value=5", "--headless"]), intake.get(&"config_prefixes"), intake.get(&"option_takes_value"))
	_check(kept == PackedStringArray([folder, folder, "--headless"]),
		"a --hungry-<key> and --<addon>.<key> value is no drop; a --hungry-<bool> switch and an unknown key take none", str(kept))
	_check(bool(intake.get(&"watch_window")), "it watches the window itself")
	_check(intake.call(&"accepted_kinds") == PackedStringArray([HungryMapImport.DROP_TAKES]), "it takes Hungario map documents only",
		str(intake.call(&"accepted_kinds")))
	var paths: Variant = intake.call(&"paths_in", PackedStringArray(["--path", folder, "--config", folder, "--map-path=" + folder]))
	_check(paths == PackedStringArray([folder]), "--map-path= is a drop; --path and --config values are not", str(paths))
	paths = intake.call(&"paths_in", PackedStringArray([folder, "--hungry-show_names=false"]))
	_check(paths == PackedStringArray([folder]), "a bare path is a drop (the executable's drop)", str(paths))
	paths = intake.call(&"paths_in", PackedStringArray(["--headless", "res://examples/headless_mapdrop.tscn"]))
	_check(paths.is_empty(), "no path on a plain start", str(paths))
	paths = intake.call(&"paths_in", PackedStringArray(["wss://tmcdev.net:6100/", "ws://127.0.0.1:6100", "https://games.tmcdev.net/x", "tmcdev.net:6100", "--join", "wss://tmcdev.net:6100/"]))
	_check(paths.is_empty(), "a connect URL or host:port is never a drop", str(paths))
	_check(paths.is_empty(), "no path on a plain start", str(paths))
	scratch.queue_free()
	importer.queue_free()


func _test_intake(game: FakeGame) -> void:
	print("-- a drop: a deep folder, a depth limit, a replaced drop, a taken id, junk, another game's map, a server")
	var importer := _make(game)
	var intake := importer.intake
	var id := StringName(MAP)
	var deep := SOURCE.path_join("deep")
	_write_doc(deep.path_join("a/b/c/d").path_join(MAP + ".json"), MAP, "Dropped house")
	var result: Dictionary = intake.call(&"handle", _global(deep), "window")
	_check(_errors(result).contains("not a map this game can load (it takes %s)" % HungryMapImport.DROP_TAKES),
		"a map deeper than search_depth (3) is refused with what the game takes", _errors(result))
	_check(not game.dropped_has(id), "and not listed")
	intake.set(&"search_depth", 0)
	result = intake.call(&"handle", _global(deep), "window")
	_check((result.get("added", []) as Array).size() == 1 and _errors(result) == "", "search_depth 0 is no limit: found four folders down",
		str(result))
	_check(game.dropped_has(id) and game.catalogue.has(id), "the map list shows it at once")
	_check(FileAccess.file_exists(DROPPED), "copied to user://maps/<id>.json, read on every start")
	_check(GSMapImport.lines(result) == PackedStringArray(["Added Dropped house."]), "and said",
		str(GSMapImport.lines(result)))
	intake.set(&"search_depth", 3)
	var again := SOURCE.path_join(MAP + ".json")
	_write_doc(again, MAP, "Dropped house, fixed")
	result = intake.call(&"handle", _global(again), "window")
	_check(_errors(result) == "" and game.title_of(id) == "Dropped house, fixed", "a second drop of it replaces the first",
		_errors(result))
	var reloaded := HungryDropped.new()
	reloaded.load_all()
	_check(reloaded.files.has(String(id)), "a fresh catalogue reads it from user://maps")

	var zip_path := SOURCE.path_join("pack.zip")
	var zip_id := MAP + "_zip"
	var zipped := _write_zip(zip_path, {"maps/" + zip_id + ".json": _doc_text(zip_id, "Zipped map")})
	_check(zipped, "a test zip is made")
	result = intake.call(&"handle", _global(zip_path), "window")
	_check((result.get("added", []) as Array).size() == 1 and _errors(result) == "", "a zip holding a map document is read in place and added",
		str(result))
	_check(game.title_of(StringName(zip_id)) == "Zipped map", "and listed as <title>",
		game.title_of(StringName(zip_id)))
	_wipe_file(DROPPED.get_base_dir().path_join(zip_id + ".json"))
	var empty_zip := SOURCE.path_join("empty.zip")
	var _made := _write_zip(empty_zip, {"readme.txt": "hello"})
	result = intake.call(&"handle", _global(empty_zip), "window")
	_check(_errors(result).contains("no map document in the zip"), "a zip with no map document is refused out loud", _errors(result))

	var taken := SOURCE.path_join("taken.json")
	_write_doc(taken, "classic", "Not the practice house")
	result = intake.call(&"handle", _global(taken), "window")
	_check(_errors(result).contains("is already one of this game's modes"), "a game map's id is refused", _errors(result))
	_check(not game.dropped_has(&"classic"), "and the game's map is kept")

	var broken := SOURCE.path_join("broken.json")
	_write(broken, JSON.stringify({"kind": HungryDropped.KIND, "id": "Bad Id"}))
	result = intake.call(&"handle", _global(broken), "window")
	_check(_errors(result).begins_with("broken.json: "), "a document the catalogue would refuse is refused with why", _errors(result))

	var junk := SOURCE.path_join("notes.txt")
	_write(junk, "not a map")
	var other := SOURCE.path_join("other.json")
	_write(other, JSON.stringify({"format": 1, "kind": "zombiezone_map", "id": "zz_other"}))
	var refused := int(intake.get(&"refused_total"))
	var before := game.catalogue.files.size()
	result = intake.call(&"handle", PackedStringArray([_global(junk)[0], _global(other)[0]]), "window")
	_check(_errors(result).contains("notes.txt: not a map this game can load")
		and _errors(result).contains("other.json: not a map this game can load"), "junk and another game's map are refused out loud",
		_errors(result))
	_check(int(intake.get(&"refused_total")) == refused + 2, "and counted as refused")
	_check(game.catalogue.files.size() == before, "and add nothing")
	result = intake.call(&"handle", PackedStringArray(["/no/such/zz_mapdrop_drop"]), "window")
	_check(_errors(result).contains("zz_mapdrop_drop: not found"), "a path that does not exist is said", _errors(result))

	game.authoritative = false
	_wipe_file(DROPPED)
	result = intake.call(&"handle", _global(again), "window")
	_check(_errors(result).contains("dropped maps play in solo only") and not FileAccess.file_exists(DROPPED),
		"a client of a server refuses it and copies nothing", _errors(result))
	game.authoritative = true
	importer.queue_free()


func _test_attach(game: FakeGame) -> void:
	print("-- attached to a client: dropped on the executable / --map-path, said line by line")
	_wipe_file(DROPPED)
	var host := Node.new()
	add_child(host)
	_said.clear()
	var importer := _make(game, host)
	importer.said.connect(func(line: String) -> void: _said.append(line))
	var intake := importer.intake
	if not _check(importer.get_parent() == host and intake.get_parent() == importer, "the client gets the importer as a child"):
		host.queue_free()
		return
	await get_tree().process_frame
	_check(_said.is_empty(), "this suite's own command line drops nothing", str(_said))
	var file := ProjectSettings.globalize_path(SOURCE.path_join(MAP + ".json"))
	var result: Variant = intake.call(&"take_cmdline", PackedStringArray(["--headless", "--map-path=" + file]))
	_check(str(result.get("source", "")) == "command line" and (result.get("added", []) as Array).size() == 1,
		"a --map-path map is added from the command line", str(result))
	_check(_said == PackedStringArray(["Added Dropped house, fixed."]), "and said", str(_said))
	_said.clear()
	result = intake.call(&"take_cmdline", PackedStringArray([ProjectSettings.globalize_path(SOURCE.path_join("notes.txt"))]))
	_check(_said.size() == 1 and _said[0].begins_with("Not imported: notes.txt: not a map this game can load"),
		"a file dropped on the executable that is no map is refused out loud", str(_said))
	host.queue_free()


func _write_zip(path: String, files: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var packer := ZIPPacker.new()
	if packer.open(path) != OK:
		return false
	for name: String in files:
		var _s := packer.start_file(name)
		var _w := packer.write_file(str(files[name]).to_utf8_buffer())
		var _c := packer.close_file()
	var _closed := packer.close()
	return true


func _doc_text(id: String, title: String) -> String:
	var doc: Dictionary = {"preset": "classic", "blocks": [[0.1, 0.1, 0.1]]}
	doc["kind"] = HungryDropped.KIND
	doc["id"] = id
	doc["name"] = title
	return JSON.stringify(doc)


func _write_doc(path: String, id: String, title: String) -> void:
	var doc: Dictionary = {"preset": "classic", "blocks": [[0.1, 0.1, 0.1]]}
	doc["kind"] = HungryDropped.KIND
	doc["id"] = id
	doc["name"] = title
	_write(path, JSON.stringify(doc))


func _errors(result: Dictionary) -> String:
	return "; ".join(result.get("errors", PackedStringArray()) as PackedStringArray)


func _global(path: String) -> PackedStringArray:
	return PackedStringArray([ProjectSettings.globalize_path(path)])


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _clean() -> void:
	_wipe(SOURCE)
	_wipe_file(DROPPED)


func _wipe_file(path: String) -> void:
	if FileAccess.file_exists(path):
		var _gone := DirAccess.remove_absolute(path)


func _wipe(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for d in DirAccess.get_directories_at(dir):
		_wipe(dir.path_join(d))
	for n in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(n))
	DirAccess.remove_absolute(dir)
