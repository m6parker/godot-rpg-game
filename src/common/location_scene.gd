extends Node2D
class_name LocationScene

@export var location_key: String = "World"
@export var sheep_scene: PackedScene
@export var chicken_scene: PackedScene
@export var animal_scene: PackedScene # single generic animal.tscn (e.g. copy sheep.tscn)

# tree chopping stuff
const TREE_MAX_HP := 3
const TREE_WOOD_ITEM_ID := "wood"
const TREE_WOOD_DROP_MIN := 3
const TREE_WOOD_DROP_MAX := 6
const TREE_SKILL_NAME := "FORAGING"
var tree_hp: Dictionary = {}
const FENCE_MAX_HP := 3
var fence_hp: Dictionary = {}

# item swing animation
const SWING_DURATION := 0.22
const SWING_DISTANCE := 18.0

var animal_scenes: Dictionary = {} # runtime registry: normalized_id -> PackedScene

const TILE_SIZE_PX := 32.0
var harvest_highlight: Sprite2D = null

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

func _process(delta: float) -> void:
	if has_method("sync_harvest_indicator"):
		call("sync_harvest_indicator")
	if has_method("update_harvest_highlight"):
		call("update_harvest_highlight", delta)
	if has_method("update_preview"):
		call("update_preview")

func _dispatch_equipped_action(equipped_name: String) -> bool:
	var target_pos := get_global_mouse_position()
	_play_item_swing(target_pos)
	if equipped_name == "hoe" and has_method("try_till"):
		call("try_till")
		return true
	if equipped_name == "axe":
		try_chop_tree()
		return true
	if resolve_animal_type_for_item(equipped_name) != "":
		if has_method("try_spawn_animal"):
			call("try_spawn_animal", equipped_name)
		else:
			var player_node := _get_player_node()
			var pos := player_node.global_position if player_node != null else Vector2.ZERO
			var z_val := player_node.z_index if player_node != null else 0
			try_spawn_animal_from_item(equipped_name, pos, z_val, "FARMING")
		return true
	if has_method("get_crop_data_by_seed"):
		var seed_crop = call("get_crop_data_by_seed", equipped_name)
		if seed_crop != null and has_method("try_plant"):
			call("try_plant", seed_crop)
			return true
	return false


func _get_equipped_item_texture() -> Texture2D:
	var item := Globals.get_equipped_item()
	if item == null:
		return null
	for prop in ["item_texture", "icon", "texture", "sprite", "item_icon", "atlas_texture"]:
		if prop in item:
			var val: Variant = item.get(prop)
			if val is Texture2D:
				return val as Texture2D
	push_warning("LocationScene: no Texture2D property found on equipped item '%s'" % str(item))
	return null


func _play_item_swing(target_world_pos: Vector2) -> void:
	var player_node := _get_player_node()
	if player_node == null:
		return

	var dir := target_world_pos - player_node.global_position
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	else:
		dir = dir.normalized()

	if player_node.has_method("play_tool_swing"):
		player_node.call("play_tool_swing", dir)

func _get_trees_tile_map_layer() -> TileMapLayer:
	if "trees_tile_map_layer" in self and self.trees_tile_map_layer is TileMapLayer:
		return self.trees_tile_map_layer
	return get_node_or_null("worldMap/trees") as TileMapLayer

func _get_player_node() -> Node2D:
	if "player" in self and self.player is Node2D:
		return self.player
	var p := find_child("player", true, false) as Node2D
	if p == null:
		p = get_tree().get_first_node_in_group("player") as Node2D
	return p

func _get_fences_tile_map_layer() -> TileMapLayer:
	if "fences_tile_map_layer" in self and self.fences_tile_map_layer is TileMapLayer:
		return self.fences_tile_map_layer
	return get_node_or_null("worldMap/fences") as TileMapLayer

func try_chop_tree() -> void:
	var trees_layer := _get_trees_tile_map_layer()
	var player_node := _get_player_node()
	if player_node == null:
		return

	var mouse_pos := get_global_mouse_position()
	var max_reach := float(self.MAX_TOOL_REACH_PIXELS) if "MAX_TOOL_REACH_PIXELS" in self else 96.0

	if trees_layer != null:
		var hovered_cell := trees_layer.local_to_map(trees_layer.to_local(mouse_pos))
		var cell_center := trees_layer.to_global(trees_layer.map_to_local(hovered_cell))
		if trees_layer.get_cell_source_id(hovered_cell) != -1 and trees_layer.get_cell_atlas_coords(hovered_cell) != Vector2i(-1, -1):
			if player_node.global_position.distance_to(cell_center) > max_reach:
				print("Too far to chop!")
				return

			var current_hp := int(tree_hp.get(hovered_cell, TREE_MAX_HP)) - 1
			if current_hp > 0:
				tree_hp[hovered_cell] = current_hp
				return

			tree_hp.erase(hovered_cell)
			_fell_tree(trees_layer, hovered_cell)
			return

	_try_break_fence_with_axe(player_node, mouse_pos, max_reach)

func _try_break_fence_with_axe(player_node: Node2D, mouse_pos: Vector2, max_reach: float) -> void:
	var fences_layer := _get_fences_tile_map_layer()
	if fences_layer == null:
		return

	var fence_cell := fences_layer.local_to_map(fences_layer.to_local(mouse_pos))
	if fences_layer.get_cell_source_id(fence_cell) == -1 or fences_layer.get_cell_atlas_coords(fence_cell) == Vector2i(-1, -1):
		return

	var cell_center := fences_layer.to_global(fences_layer.map_to_local(fence_cell))
	if player_node.global_position.distance_to(cell_center) > max_reach:
		print("Too far to break fence!")
		return

	var max_hp := int(self.FENCE_MAX_HP) if "FENCE_MAX_HP" in self else TREE_MAX_HP
	var hp_map: Dictionary = self.fence_hp if "fence_hp" in self and self.fence_hp is Dictionary else tree_hp
	var current_hp := int(hp_map.get(fence_cell, max_hp)) - 1
	if current_hp > 0:
		hp_map[fence_cell] = current_hp
		return

	hp_map.erase(fence_cell)
	fences_layer.erase_cell(fence_cell)

	if has_method("on_fence_removed"):
		call("on_fence_removed", fence_cell)

	var fence_item := DataDB.get_any_item("fence")
	if fence_item != null and Globals.can_fit_item(fence_item, 1, Globals.MIN_QUALITY_STARS):
		Globals.add_item(fence_item, 1, Globals.MIN_QUALITY_STARS)

func _fell_tree(trees_layer: TileMapLayer, cell: Vector2i) -> void:
	var wood_item := DataDB.get_any_item(TREE_WOOD_ITEM_ID)
	if wood_item == null:
		push_error("error: '" + TREE_WOOD_ITEM_ID + "' was not found in DataDB!")
		return

	var drop_amount := randi_range(TREE_WOOD_DROP_MIN, TREE_WOOD_DROP_MAX)
	var stars := 1
	if has_method("roll_harvest_quality_stars"):
		stars = int(call("roll_harvest_quality_stars"))

	if Globals.can_fit_item(wood_item, drop_amount, stars):
		for _i in range(drop_amount):
			Globals.add_item(wood_item, 1, stars)
	else:
		var added := 0
		for _i in range(drop_amount):
			if Globals.can_fit_item(wood_item, 1, stars):
				Globals.add_item(wood_item, 1, stars)
				added += 1
		if added == 0:
			print("inventory full!")
			return

	trees_layer.erase_cell(cell)
	if has_method("on_tree_chopped"):
		call("on_tree_chopped", cell)
	if Globals.playerSkills.has(TREE_SKILL_NAME):
		Globals.increase_skill(TREE_SKILL_NAME)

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
	fence_hp.clear()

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
	tree_hp.clear()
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
