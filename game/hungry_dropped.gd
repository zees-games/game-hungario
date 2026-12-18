extends RefCounted
## The maps a player dropped on the solo game (gs-map's GSMapImport, wired in hungry_map_import.gd): documents kept in user://maps,
## read on every start and listed beside the subscribed pack maps. Cold code, kept out of the workshop's hot file.

const HungryLayout := preload("hungry_layout.gd")
const HungryPreset := preload("hungry_preset.gd")
const HungryWorkshop := preload("hungry_workshop.gd")

## What a dropped map's document says it is (a pack's has no kind: its entry says).
const KIND := "hungario_map"

## Where a dropped map is kept, read on every start.
const USER_MAPS := "user://maps"

## Id -> the file a dropped map was written to.
var files: Dictionary[String, String] = {}
var docs: Dictionary[String, Variant] = {}


## The rocks of a document, or why not: `{why: String, rocks: PackedVector3Array}` ("" is fine).
static func check(parsed: Variant, id: String) -> Dictionary[String, Variant]:
	var rocks := PackedVector3Array()
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"why": "the map document is not JSON", "rocks": rocks}
	var doc: Variant = parsed
	if str(doc.get("id", "")) != id:
		return {"why": "the id is %s but the document's is %s" % [id, doc.get("id", "")], "rocks": rocks}
	var blocks: Variant = doc.get("blocks", null)
	if typeof(blocks) != TYPE_ARRAY:
		return {"why": "the map document has no blocks list", "rocks": rocks}
	for row: Variant in blocks:
		if typeof(row) != TYPE_ARRAY or row.size() != 3:
			return {"why": "a block must be [x, y, radius]", "rocks": rocks}
		var r := float(row[2])
		if r <= 0.0 or r > 0.5 or absf(float(row[0])) > 1.5 or absf(float(row[1])) > 1.5:
			return {"why": "a block lies outside the arena or has no size", "rocks": rocks}
		rocks.append(Vector3(float(row[0]), float(row[1]), r))
	return {"why": "", "rocks": rocks}


## Joins an already checked document, written to [param path]: playable at once.
func add(doc: Variant, path: String) -> void:
	var id := str(doc["id"])
	files[id] = path
	docs[id] = doc
	HungryLayout.documents[id] = check(doc, id)["rocks"]


## Reads every document already in [constant USER_MAPS], so a map dropped in an earlier session is still listed.
func load_all() -> void:
	# A fresh install (a new browser profile) has no user://maps until the first drop; get_files_at on a missing folder logs an
	# engine ERROR, which the release smoke counts as a failed launch (2026-12-18: it held every shell release for a day).
	if not DirAccess.dir_exists_absolute(USER_MAPS):
		return
	for file in DirAccess.get_files_at(USER_MAPS):
		if file.get_extension() != "json":
			continue
		var path := USER_MAPS.path_join(file)
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary and str((parsed as Dictionary).get("kind", "")) == KIND:
			var id := str((parsed as Dictionary).get("id", ""))
			if check(parsed, id)["why"] == "" and not HungryWorkshop.OWN_IDS.has(StringName(id)):
				add(parsed as Dictionary, path)


func has(id: StringName) -> bool:
	return files.has(String(id))


func title_of(id: String) -> String:
	return str((docs[id] as Dictionary).get("name", id))


## Menu rows `{id, name, detail, current}`, like the workshop's.
func rows(current_variant: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in files:
		out.append({"id": id, "name": title_of(id), "detail": "A map you added.", "current": current_variant == id})
	return out


## The preset for dropped map [param id] (a base preset by the document's `preset`), or null.
func preset_for(id: StringName) -> HungryPreset:
	if not has(id):
		return null
	var preset := HungryPreset.for_id(StringName(str((docs[String(id)] as Dictionary).get("preset", "classic"))))
	preset.layout = HungryLayout.WORKSHOP
	preset.layout_variant = String(id)
	preset.display_name = title_of(String(id))
	return preset
