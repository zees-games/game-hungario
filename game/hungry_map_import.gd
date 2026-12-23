extends RefCounted
## Teaches gs-map's GSMapImport this game's map documents (thin glue; the intake, the folder and ZIP walk and the dialog are the addon's).

const HungryConfig := preload("hungry_config.gd")
const HungryDropped := preload("hungry_dropped.gd")
const HungryPreset := preload("hungry_preset.gd")
const HungryWorkshop := preload("hungry_workshop.gd")


## What the refusal says this game takes.
const DROP_TAKES := "a Hungario map (.json of kind hungario_map, or a .zip or folder of them)"
## `--hungry-<key> <value>` is a config option on the command line, never a dropped path.
const DROP_CONFIG_PREFIX := "--hungry-"


## Teaches [param importer] (a [GSMapImport]) this game's map documents: a .json of [constant HungryDropped.KIND], a folder or a
## .zip of them. Config options on the command line are no drops, and the paths on this process's command line are handled
## once, deferred. [param dropped] is the solo client's map list (null online); [param solo] says whether dropped maps may join.
static func wire(dropped: HungryDropped, importer: GSMapImport, solo: Callable) -> void:
	var intake := importer.intake
	intake.value_flags.append("--config")
	intake.config_prefixes = PackedStringArray([DROP_CONFIG_PREFIX])
	var config := HungryConfig.new()
	intake.option_takes_value = func(_prefix: String, stem: String) -> bool: return GSMapDropIntake.config_takes_value(config, stem)
	intake.add_acceptor(DROP_TAKES, func(path: String, into: String) -> Dictionary:
		return GSMapDocDrop.accept(path, into, PackedStringArray([HungryDropped.KIND]), intake.search_depth,
			func(doc: Dictionary, text: String, name: String, dest: String) -> Dictionary:
				return _take(dropped, doc, text, name, dest, bool(solo.call()))))
	(func() -> void: var _taken: Dictionary = intake.take_cmdline()).call_deferred()


## One dropped document: checked as the dropped list checks one, written to [param dest] and joined to the solo map list.
static func _take(dropped: HungryDropped, doc: Variant, text: String, name: String, dest: String, solo: bool) -> Dictionary[String, Variant]:
	if not solo or dropped == null:
		return {"error": "dropped maps play in solo only"}
	var id := str(doc.get("id", ""))
	if id == "" or not id.is_valid_identifier() or id != id.to_lower():
		return {"error": "%s: the id must be lower case letters, digits and underscores" % name}
	if HungryWorkshop.OWN_IDS.has(StringName(id)):
		return {"error": "%s is already one of this game's modes" % id}
	var checked := HungryDropped.check(doc, id)
	if str(checked["why"]) != "":
		return {"error": "%s: %s" % [name, checked["why"]]}
	var target := dest.path_join(id + ".json")
	if GSMapDocDrop.write_doc(dest, id, text) == "":
		return {"error": "cannot write %s" % target}
	dropped.add(doc, target)
	return {"added": {"id": id, "name": str(doc.get("name", id)), "title": str(doc.get("name", id)), "path": target}}


## A line of an import's result, in the client's feed (or the log with no HUD).
static func say(line: String, client: Node) -> void:
	var hud: Object = client.get("hud")
	if hud != null:
		hud.call(&"say", line)
	else:
		GSLog.info("hungry.map_import", line)


## The dropped list kept on the workshop (solo only), made and read once.
static func dropped_of(workshop: HungryWorkshop) -> HungryDropped:
	if workshop == null:
		return null
	if not workshop.has_meta(&"dropped"):
		var fresh := HungryDropped.new()
		fresh.load_all()
		workshop.set_meta(&"dropped", fresh)
	return workshop.get_meta(&"dropped") as HungryDropped


## The preset for [param id] among the pack maps, then the dropped ones.
static func preset_of(workshop: HungryWorkshop, id: StringName) -> HungryPreset:
	var preset := workshop.preset_for(id)
	return preset if preset != null else dropped_of(workshop).preset_for(id)


## The solo map list: pack maps, then dropped ones.
static func rows(workshop: HungryWorkshop, playing: String) -> Array[Dictionary]:
	return workshop.rows(playing) + dropped_of(workshop).rows(playing)


## Whether [param id] is a pack or dropped map.
static func has(workshop: HungryWorkshop, id: StringName) -> bool:
	return workshop.has(id) or dropped_of(workshop).has(id)


## Installs the importer on [param client] and teaches it this game's maps; the menu gets its Maps row.
static func build(client: Node, workshop: HungryWorkshop, menu: Object) -> GSMapImport:
	var importer := GSMapImport.install(client, false)
	wire(dropped_of(workshop), importer, func() -> bool: return workshop != null)
	importer.said.connect(say.bind(client))
	if menu != null:
		GSMapImport.add_menu_row(menu, importer)
	return importer
