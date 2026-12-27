extends Node

var items: Dictionary = {}            # id -> ItemData
var tools: Dictionary = {}            # id -> ItemData
var crops_by_id: Dictionary = {}      # id -> Dictionary (coords are Vector2i)
var crops_by_seed: Dictionary = {}    # seed_id -> Dictionary
var crops_by_tile: Dictionary = {}    # "source_id:x,y" -> Dictionary
var animals: Dictionary = {}          # id -> Dictionary
var animals_by_item: Dictionary = {}  # spawn_item_id -> animal_id
var npcs: Dictionary = {}             # id -> Dictionary

const ITEMS_FALLBACK_TEX := "res://assets/items/foraging/acorn.png"
const TOOLS_FALLBACK_TEX := "res://assets/tools/hoe.png"


func _ready() -> void:
	_load_items("res://data/items.json", items, "res://assets/items/%s/%s.png", ITEMS_FALLBACK_TEX, 64)
	_load_items("res://data/tools.json", tools, "res://assets/tools/%s.png", TOOLS_FALLBACK_TEX, 1)
	_load_crops("res://data/crops.json")
	_load_animals("res://data/animals.json")
	_load_npcs("res://data/npcs.json")
	_validate_references()


# ------------------ helpers ------------------

func norm(raw: String) -> String:
	return raw.strip_edges().to_lower().replace(" ", "_")


func _read_json_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		push_error("DataDB: missing JSON file: " + path)
		return []
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		return []
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		return parsed
	push_error("DataDB: expected a JSON array in: " + path)
	return []


func _to_vec2i(raw: Variant, fallback: Vector2i = Vector2i.ZERO) -> Vector2i:
	if raw is Array and raw.size() >= 2:
		return Vector2i(int(raw[0]), int(raw[1]))
	return fallback


func _tile_key(source_id: int, coords: Vector2i) -> String:
	return "%d:%d,%d" % [source_id, coords.x, coords.y]


# ------------------ loaders ------------------

func _load_items(path: String, target: Dictionary, pattern: String, fallback_tex: String, default_max_stack: int) -> void:
	target.clear()
	for entry in _read_json_array(path):
		if not (entry is Dictionary):
			continue
		var item_name := str(entry.get("name", ""))
		var id := norm(str(entry.get("id", item_name)))
		if id == "":
			continue

		var res := ItemData.new()
		res.item_name = item_name if item_name != "" else id
		res.description = str(entry.get("description", ""))
		res.price = int(entry.get("price", 0))
		res.item_type = str(entry.get("type", "misc"))
		res.max_stack = int(entry.get("max_stack", default_max_stack))

		var tex_path := str(entry.get("texture", ""))
		if tex_path == "":
			if pattern.count("%s") == 2:
				tex_path = pattern % [norm(res.item_type), id]
			else:
				tex_path = pattern % id

		if ResourceLoader.exists(tex_path):
			res.item_texture = load(tex_path)
		elif ResourceLoader.exists(fallback_tex):
			res.item_texture = load(fallback_tex)
			push_warning("DataDB: texture not found '%s' for '%s', using fallback." % [tex_path, res.item_name])

		target[id] = res


func _load_crops(path: String) -> void:
	crops_by_id.clear()
	crops_by_seed.clear()
	crops_by_tile.clear()

	for entry in _read_json_array(path):
		if not (entry is Dictionary):
			continue
		var id := norm(str(entry.get("id", entry.get("crop_id", ""))))
		if id == "":
			continue

		var item_id := norm(str(entry.get("item_id", entry.get("item_name", id))))
		var seed_id := norm(str(entry.get("seed_id", entry.get("seed_name", id + "_seeds"))))
		var source_id := int(entry.get("source_id", 7))
		var empty_c := _to_vec2i(entry.get("empty", entry.get("empty_coords", null)))
		var seed_c := _to_vec2i(entry.get("seedling", null))
		var mid_c := _to_vec2i(entry.get("middle", entry.get("middle_coords", null)))
		var full_c := _to_vec2i(entry.get("full", entry.get("full_coords", null)))

		var crop := {
			"crop_id": id,
			"item_id": item_id,
			"seed_id": seed_id,
			"source_id": source_id,
			"harvest_amount": int(entry.get("harvest_amount", 1)),
			"growth_time": float(entry.get("growth_time", 5.0)),
			"empty_coords": empty_c,
			"seedling": seed_c,
			"middle_coords": mid_c,
			"full_coords": full_c,
		}
		crops_by_id[id] = crop
		if seed_id != "":
			crops_by_seed[seed_id] = crop
		for c in [empty_c, seed_c, mid_c, full_c]:
			crops_by_tile[_tile_key(source_id, c)] = crop


func _load_animals(path: String) -> void:
	animals.clear()
	animals_by_item.clear()

	for entry in _read_json_array(path):
		if not (entry is Dictionary):
			continue
		var id := norm(str(entry.get("id", "")))
		if id == "":
			continue
		var data: Dictionary = (entry as Dictionary).duplicate(true)
		data["id"] = id
		animals[id] = data

		var spawn_item := norm(str(entry.get("spawn_item_id", id)))
		if spawn_item != "":
			animals_by_item[spawn_item] = id


func _load_npcs(path: String) -> void:
	npcs.clear()

	for entry in _read_json_array(path):
		if not (entry is Dictionary):
			continue
		var id := norm(str(entry.get("id", "")))
		if id == "":
			continue
		var data: Dictionary = (entry as Dictionary).duplicate(true)
		data["id"] = id
		npcs[id] = data


func _validate_references() -> void:
	for crop_id in crops_by_id:
		var crop: Dictionary = crops_by_id[crop_id]
		if not items.has(crop["item_id"]):
			push_error("DataDB: crop '%s' references missing item '%s'" % [crop_id, crop["item_id"]])
		if crop["seed_id"] != "" and not items.has(crop["seed_id"]):
			push_warning("DataDB: crop '%s' references missing seed item '%s'" % [crop_id, crop["seed_id"]])


# ------------------ lookups ------------------

func get_any_item(raw_id: String) -> ItemData:
	var key := norm(raw_id)
	if items.has(key):
		return items[key] as ItemData
	if tools.has(key):
		return tools[key] as ItemData
	return null


func get_items_in_category(category: String) -> Dictionary:
	return get_items_in_categories([category])


func get_items_in_categories(categories: Array) -> Dictionary:
	var wanted: Array[String] = []
	for cat in categories:
		wanted.append(norm(str(cat)))
	var out: Dictionary = {}
	for id in items:
		var data := items[id] as ItemData
		if data != null and norm(data.item_type) in wanted:
			out[id] = data
	return out


func get_crop_by_tile(coords: Vector2i, source_id: int) -> Variant:
	if coords == Vector2i(-1, -1):
		return null
	return crops_by_tile.get(_tile_key(source_id, coords), null)


func get_crop_by_seed(seed_name: String) -> Variant:
	var key := norm(seed_name)
	if key == "":
		return null
	return crops_by_seed.get(key, null)


func get_crop_by_full_coords(full_coords: Vector2i) -> Variant:
	for crop in crops_by_id.values():
		if crop["full_coords"] == full_coords:
			return crop
	return null


func resolve_animal_id_for_item(item_name: String) -> String:
	var key := norm(item_name)
	if key == "":
		return ""
	if animals_by_item.has(key):
		return str(animals_by_item[key])
	if animals.has(key):
		return key
	return ""


# ------------------ spritesheet builder ------------------

func build_sprite_frames(data: Dictionary) -> SpriteFrames:
	var idle_path := str(data.get("idle_texture", ""))
	var walk_path := str(data.get("walk_texture", idle_path))
	if idle_path == "" or not ResourceLoader.exists(idle_path):
		return null

	var size_arr: Array = data.get("frame_size", [16, 16])
	var fw := maxi(1, int(size_arr[0]))
	var fh := maxi(1, int(size_arr[1]))
	var fps := float(data.get("anim_fps", 5.0))

	var frames := SpriteFrames.new()
	for anim in ["idle", "run"]:
		if not frames.has_animation(anim):
			frames.add_animation(anim)
		frames.set_animation_speed(anim, fps)

	var idle_tex := load(idle_path) as Texture2D
	var walk_tex := load(walk_path) as Texture2D if (walk_path != "" and ResourceLoader.exists(walk_path)) else idle_tex

	if idle_tex != null:
		var max_idle := 1 if idle_path == walk_path else int(data.get("idle_frames", 0))
		_slice_horizontal(frames, "idle", idle_tex, fw, fh, max_idle)
	if walk_tex != null:
		_slice_horizontal(frames, "run", walk_tex, fw, fh, int(data.get("walk_frames", 0)))

	return frames


func _slice_horizontal(frames: SpriteFrames, anim: String, tex: Texture2D, fw: int, fh: int, max_frames: int = 0) -> void:
	var count := maxi(1, floori(float(tex.get_width()) / float(fw)))
	if max_frames > 0:
		count = mini(count, max_frames)
	for i in range(count):
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2(i * fw, 0, fw, fh)
		frames.add_frame(anim, atlas)
