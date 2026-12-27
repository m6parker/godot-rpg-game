extends Node2D
class_name LocationScene

@export var location_key: String = "World"
@export var sheep_scene: PackedScene
@export var chicken_scene: PackedScene
@export var animal_scene: PackedScene # single generic animal.tscn (e.g. copy sheep.tscn)

var animal_scenes: Dictionary = {} # runtime registry: normalized_id -> PackedScene

const TILE_SIZE_PX := 32.0
var harvest_highlight: Sprite2D = null
var _harvest_pulse_time: float = 0.0

var _has_saved_on_exit: bool = false
var _is_saving_state: bool = false

func _ready() -> void:
	Globals.world = location_key
	Globals.restore_scene_dropped_items.call_deferred(self, location_key)
	_apply_transition_spawn()
	load_location_state()
	_setup_harvest_highlight()

func _exit_tree() -> void:
	if Globals.is_loading_save or _has_saved_on_exit:
		return
	_has_saved_on_exit = true
	save_location_state()

func _apply_transition_spawn() -> void:
	if Globals.is_loading_save:
		Globals.target_transition_marker = ""
		return
	if Globals.target_transition_marker == "":
		return
	var player_node := find_child("player", true, false) as Node2D
	if player_node == null:
		player_node = get_tree().get_first_node_in_group("player") as Node2D
	var marker := find_child(Globals.target_transition_marker, true, false) as Node2D
	if player_node != null and marker != null:
		player_node.global_position = marker.global_position
	else:
		push_warning("LocationScene: missing player or spawn marker '" + Globals.target_transition_marker + "' in " + location_key)
	Globals.target_transition_marker = ""

# Override in subclasses (e.g. world.gd) to return {"cells": ..., "tilled_soil": ...}
func _collect_extra_state() -> Dictionary:
	return {}

# Override in subclasses to apply extra state on load
func _apply_extra_state(_state: Dictionary) -> void:
	pass

func resolve_animal_type_for_item(item_name: String) -> String:
	return DataDB.resolve_animal_id_for_item(item_name)

func register_animal_scene(animal_type: String, scene: PackedScene) -> void:
	var key := DataDB.norm(animal_type)
	if key != "" and scene != null:
		animal_scenes[key] = scene

func _get_animal_scene(animal_id: String) -> PackedScene:
	var key := DataDB.norm(animal_id)
	if DataDB.animals.has(key):
		var custom_path := str(DataDB.animals[key].get("scene", ""))
		if custom_path != "" and ResourceLoader.exists(custom_path):
			return load(custom_path) as PackedScene
	if animal_scenes.has(key) and animal_scenes[key] is PackedScene:
		return animal_scenes[key]
	if animal_scene != null:
		return animal_scene
	if key == "sheep" or key.ends_with("_sheep"):
		return sheep_scene
	if key == "chicken" or key.ends_with("_chicken"):
		return chicken_scene
	return null

func spawn_animal_at(animal_type: String, spawn_pos: Vector2, z_override: int = -999999, extra_data: Dictionary = {}) -> Node2D:
	var normalized_id := DataDB.norm(animal_type)
	var scene := _get_animal_scene(normalized_id)
	if scene == null:
		push_warning("LocationScene: no scene mapped for animal '" + normalized_id + "' in " + location_key)
		return null

	var npc_parent := get_node_or_null("NPCs")
	if npc_parent == null:
		npc_parent = self

	var animal := scene.instantiate() as Node2D
	if animal == null:
		return null

	animal.add_to_group("spawned_animal")
	animal.set_meta("animal_type", normalized_id)
	if "animal_id" in animal:
		animal.set("animal_id", normalized_id) # set BEFORE add_child so _ready() loads JSON immediately

	npc_parent.add_child(animal)
	animal.global_position = spawn_pos

	if z_override != -999999:
		animal.z_index = z_override
	if "starting_position" in animal:
		animal.set("starting_position", spawn_pos)
	if "target_position" in animal:
		animal.set("target_position", spawn_pos)
	if not extra_data.is_empty() and animal.has_method("apply_save_data"):
		animal.call("apply_save_data", extra_data)

	return animal

func try_spawn_animal_from_item(item_name: String, spawn_pos: Vector2, z_override: int = -999999, skill_type: String = "FARMING") -> bool:
	var animal_type := resolve_animal_type_for_item(item_name)
	if animal_type == "":
		return false

	var animal := spawn_animal_at(animal_type, spawn_pos, z_override)
	if animal == null:
		return false

	Globals.remove_equipped_item(1)
	if skill_type != "":
		Globals.increase_skill(skill_type)
	return true

func _collect_saved_animals() -> Array:
	var saved_animals := []
	for node in get_tree().get_nodes_in_group("spawned_animal"):
		if is_instance_valid(node) and node is Node2D and is_ancestor_of(node):
			var animal_2d := node as Node2D
			var entry := {
				"type": str(animal_2d.get_meta("animal_type", "sheep")).to_lower(),
				"x": animal_2d.global_position.x,
				"y": animal_2d.global_position.y
			}
			if animal_2d.has_method("export_save_data"):
				var custom_data = animal_2d.call("export_save_data")
				if custom_data is Dictionary:
					entry["data"] = custom_data
			saved_animals.append(entry)
	return saved_animals

func _restore_saved_animals(state: Dictionary) -> void:
	for existing in get_tree().get_nodes_in_group("spawned_animal"):
		if is_instance_valid(existing) and is_ancestor_of(existing):
			existing.queue_free()

	var saved_animals: Array = state.get("animals", [])
	var player_node := find_child("player", true, false) as Node2D
	var restore_z := player_node.z_index if player_node != null else 0

	for entry in saved_animals:
		if not (entry is Dictionary):
			continue
		var animal_type := str(entry.get("type", "sheep")).to_lower()
		var pos := Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))
		var extra_data: Dictionary = entry.get("data", {}) if entry.get("data", {}) is Dictionary else {}
		spawn_animal_at(animal_type, pos, restore_z, extra_data)

func save_location_state(force_animals: bool = false) -> void:
	if _is_saving_state:
		return
	if _has_saved_on_exit and not force_animals:
		return
	_is_saving_state = true

	Globals.capture_scene_dropped_items(self, location_key)

	var existing: Dictionary = {}
	if Globals.world_states.has(location_key) and Globals.world_states[location_key] is Dictionary:
		existing = Globals.world_states[location_key]

	var merged: Dictionary = existing.duplicate(true)
	var extra := _collect_extra_state()
	for k in extra.keys():
		merged[k] = extra[k]

	var collected_animals := _collect_saved_animals()
	if force_animals or is_inside_tree():
		merged["animals"] = collected_animals
	elif not merged.has("animals"):
		merged["animals"] = []

	if not merged.has("dropped_items") or not (merged["dropped_items"] is Array):
		merged["dropped_items"] = []
	if not merged.has("collected_ids") or not (merged["collected_ids"] is Array):
		merged["collected_ids"] = []

	Globals.world_states[location_key] = merged
	_is_saving_state = false

func load_location_state() -> void:
	if not Globals.world_states.has(location_key) or not (Globals.world_states[location_key] is Dictionary):
		return
	var state: Dictionary = Globals.world_states[location_key]
	_apply_extra_state(state)
	_restore_saved_animals(state)

# Backwards-compatible hook for door.gd and Globals.save_game()
func save_world_state() -> void:
	var is_explicit_save := is_inside_tree() and not _has_saved_on_exit
	save_location_state(is_explicit_save)

func _setup_harvest_highlight() -> void:
	harvest_highlight = Sprite2D.new()
	harvest_highlight.name = "HarvestHighlight"
	harvest_highlight.visible = false
	harvest_highlight.z_as_relative = false
	harvest_highlight.z_index = 1

	var size := int(TILE_SIZE_PX)
	var border_px := 1
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var border_color := Color(0.0, 0.922, 0.306, 0.518)

	for x in range(size):
		for y in range(size):
			var on_border := x < border_px or x >= size - border_px or y < border_px or y >= size - border_px
			if on_border:
				img.set_pixel(x, y, border_color)

	harvest_highlight.texture = ImageTexture.create_from_image(img)
	harvest_highlight.modulate = Color.WHITE
	add_child(harvest_highlight)
