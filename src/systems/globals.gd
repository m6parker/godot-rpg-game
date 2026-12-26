extends Node

# link signals
signal inventory_updated
@warning_ignore("unused_signal")
signal hotbar_updated
@warning_ignore("unused_signal")
signal crafting_updated
@warning_ignore("unused_signal")
signal brewing_updated
signal skill_updated()
signal skill_increased(skill_type: String, amount: int)
signal gold_changed(new_amount: int)
signal night_state_changed(is_night: bool)

const MIN_QUALITY_STARS := 1
const MAX_QUALITY_STARS := 3

@export var day_duration: float = 120.0 # seconds per day
var time: float = 0.5
var is_night: bool = false
var game_paused: bool = true
var world_states: Dictionary = {}
var is_loading_save: bool = false

# setup player
var player_name: String = "player_name"
var world: String = "World"
var target_transition_marker: String = ""
var PLAYER_INVENTORY_SIZE = 9 # ui slots in basket
var player_position: Vector2 = Vector2.ZERO
var current_scene_path: String = "" # track where player is

# ui state
var can_craft: bool = false
var can_brew: bool = false
var crafting_open: bool = false
var brewing_open: bool = false
var active_interact_owner: Variant = null

# player data
# todo: for saving / loading game
var playerStats = {
	"health": 100,
	"level": 1,
	"gold": 10
}

var playerSkills = {
	"FORAGING": 0,
	"COMBAT": 0,
	"BREWING": 0,
	"FARMING": 0
}

# inv, craft, brew arrays
var player_inventory: Array = []
var crafting_slots: Array = []
var brewing_slots: Array = []
var hotbar_slots: Array = []

var crafting_result: Resource = null
var brewing_result: Resource = null

var equipped_item: Resource = null
var equipped_slot_index: int = -1


func _ready() -> void:
	_load_item_database(ITEMS_JSON_PATH, item_database)
	_load_item_database(TOOTS_JSON_PATH, tool_database)

	_setup_inventory(PLAYER_INVENTORY_SIZE)

	# 2 crafting slots, maybe add more later
	crafting_slots.resize(2)
	crafting_slots.fill(null)

	# 3 slots for brewing station
	brewing_slots.resize(3)
	brewing_slots.fill(null)

	hotbar_slots.resize(4)
	hotbar_slots.fill(null)


func _setup_inventory(size: int) -> void:
	player_inventory.resize(size)
	player_inventory.fill(null)


const WORLD_ITEM_SCENE: PackedScene = preload("res://src/entities/items/item.tscn")


func normalize_quality_stars(raw_quality: Variant, default_stars: int = 1) -> int:
	if raw_quality == null:
		return clampi(default_stars, 0, MAX_QUALITY_STARS)
	if raw_quality is int:
		return clampi(raw_quality, 0, MAX_QUALITY_STARS)
	if raw_quality is float:
		if is_nan(raw_quality) or raw_quality <= 0.0:
			return clampi(default_stars, 0, MAX_QUALITY_STARS)
		return clampi(int(round(raw_quality)), 0, MAX_QUALITY_STARS)
	return clampi(default_stars, 0, MAX_QUALITY_STARS)


func get_stack_quality_stars(stack: InventoryStack, default_stars: int = 1) -> int:
	if stack == null:
		return 0
	if stack.item != null and not item_supports_quality(stack.item):
		return 0
	if stack.has_method("get_quality_stars"):
		return clampi(int(stack.call("get_quality_stars")), 0, MAX_QUALITY_STARS)
	if "quality_stars" in stack:
		return normalize_quality_stars(stack.quality_stars, default_stars)
	if stack.item != null and "quality" in stack.item:
		return normalize_quality_stars(stack.item.quality, default_stars)
	return clampi(default_stars, 0, MAX_QUALITY_STARS)


func _stacks_match_for_merge(target_stack: InventoryStack, incoming_stack: InventoryStack) -> bool:
	if target_stack == null or incoming_stack == null:
		return false
	if target_stack.item == null or incoming_stack.item == null:
		return false
	if target_stack.has_method("can_stack_with"):
		return bool(target_stack.call("can_stack_with", incoming_stack))
	if target_stack.item.item_name != incoming_stack.item.item_name:
		return false
	if target_stack.item.max_stack <= 1 or incoming_stack.item.max_stack <= 1:
		return false
	return get_stack_quality_stars(target_stack) == get_stack_quality_stars(incoming_stack)


func drop_item_from_slot(source_type: String, source_index: int) -> void:
	var source_array := _get_array_for_container(source_type)
	var stack: InventoryStack = null

	if source_type == "result":
		stack = crafting_result as InventoryStack
		crafting_result = null
	elif source_type == "brewing_result":
		stack = brewing_result as InventoryStack
		brewing_result = null
	elif not source_array.is_empty() and source_index >= 0 and source_index < source_array.size():
		stack = source_array[source_index] as InventoryStack
		source_array[source_index] = null
		if source_type == "hotbar":
			_clear_equipped_if_hotbar_slot(source_index)

	if stack == null or stack.item == null:
		return

	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null:
		push_warning("drop_item_from_slot: no node in 'player' group found; falling back to (0, 0)")

	var drop_pos := Vector2.ZERO
	if player != null:
		var facing_offset := Vector2.ZERO
		if "animated_sprite" in player and player.animated_sprite != null:
			facing_offset.x = -24.0 if player.animated_sprite.flip_h else 24.0
		drop_pos = player.global_position + facing_offset + Vector2(randf_range(-8.0, 8.0), randf_range(6.0, 16.0))

	var parent := get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	var drop_parent := parent.get_node_or_null("DroppedItems")
	if drop_parent == null:
		drop_parent = parent

	var drop_id := str(Time.get_ticks_usec()) + "_" + str(randi())
	var dropped := WORLD_ITEM_SCENE.instantiate() as Node2D
	dropped.add_to_group("dropped_item")
	drop_parent.add_child(dropped)
	dropped.global_position = drop_pos
	dropped.z_index = 2
	dropped.set("drop_id", drop_id)
	dropped.call("setup_from_stack", stack, 0.5, drop_id)
	var scene_key := world if parent == get_tree().current_scene and world != "" else _get_scene_state_key(parent)
	register_dropped_world_item(dropped, stack, drop_id, scene_key)

	inventory_updated.emit()
	if source_type == "hotbar" and has_signal("hotbar_updated"):
		hotbar_updated.emit()
	if has_signal("crafting_updated"):
		crafting_updated.emit()
	if has_signal("brewing_updated"):
		brewing_updated.emit()


func add_stack(stack: InventoryStack) -> bool:
	if stack == null or stack.item == null or stack.count <= 0:
		return false
	var stars := get_stack_quality_stars(stack)
	return add_item(stack.item, stack.count, stars)


func add_item(item_resource: ItemData, amount: int = 1, quality_stars: int = 1) -> bool:
	if item_resource == null or amount <= 0:
		return false

	var normalized_stars := 0 if not item_supports_quality(item_resource) else normalize_quality_stars(quality_stars, MIN_QUALITY_STARS)
	var remaining := amount
	var changed := false

	# merge items into stacks only when item_name AND star rating match
	if item_resource.max_stack > 1:
		for i in range(player_inventory.size()):
			var stack := player_inventory[i] as InventoryStack
			if stack != null and stack.item != null and stack.item.item_name == item_resource.item_name:
				if get_stack_quality_stars(stack) != normalized_stars:
					continue
				var space := stack.item.max_stack - stack.count
				if space > 0:
					var to_add := mini(space, remaining)
					stack.count += to_add
					remaining -= to_add
					changed = true
					if remaining <= 0:
						break

	# leftovers into empty slots with their own star rating
	while remaining > 0:
		var empty_index := player_inventory.find(null)
		if empty_index == -1:
			break
		var stack_cap := maxi(1, item_resource.max_stack)
		var to_add := mini(stack_cap, remaining)
		var new_stack := InventoryStack.new()
		new_stack.item = item_resource
		new_stack.count = to_add
		if "quality_stars" in new_stack:
			new_stack.quality_stars = normalized_stars
		player_inventory[empty_index] = new_stack
		remaining -= to_add
		changed = true

	if changed:
		inventory_updated.emit()

	return remaining == 0


func can_fit_item(item_resource: ItemData, amount: int = 1, quality_stars: int = 1) -> bool:
	if item_resource == null or amount <= 0:
		return false

	var normalized_stars := normalize_quality_stars(quality_stars, MIN_QUALITY_STARS)
	var stack_cap := maxi(1, item_resource.max_stack)
	var space := 0

	for slot in player_inventory:
		var stack := slot as InventoryStack
		if stack == null:
			space += stack_cap
		elif stack.item != null and stack.item.item_name == item_resource.item_name:
			if stack_cap > 1 and get_stack_quality_stars(stack) == normalized_stars:
				space += maxi(0, stack.item.max_stack - stack.count)
		if space >= amount:
			return true
	return false


func increase_skill(skill_type: String, amount: int = 1) -> void:
	if amount <= 0:
		return
	var key := skill_type.to_upper()
	if playerSkills.has(key):
		playerSkills[key] += amount
		skill_updated.emit()
		skill_increased.emit(key, amount)


func equip_item(stack: Resource, currently_equipped_index: int) -> void:
	var inv_stack := stack as InventoryStack
	if inv_stack != null and inv_stack.item != null:
		print("using item ", inv_stack.item.item_name)
		equipped_item = inv_stack.item
		equipped_slot_index = currently_equipped_index
	else:
		print("empty hotbar slot")
		equipped_item = null
		equipped_slot_index = -1


func get_equipped_item() -> ItemData:
	return equipped_item as ItemData


func remove_equipped_item(amount: int = 1) -> void:
	if equipped_slot_index < 0 or equipped_slot_index >= hotbar_slots.size():
		return

	var stack := hotbar_slots[equipped_slot_index] as InventoryStack
	if stack == null:
		equipped_item = null
		return

	stack.count -= amount
	if stack.count <= 0:
		hotbar_slots[equipped_slot_index] = null
		equipped_item = null
		equipped_slot_index = -1

	inventory_updated.emit()


func _process(delta: float) -> void:
	if !game_paused:
		time += delta / day_duration
		if time >= 1.0:
			time = 0.0
		var new_night_state = (time < 0.2 or time > 0.8)
		if new_night_state != is_night:
			is_night = new_night_state
			night_state_changed.emit(is_night)

# ------------------ store ----------------------------

func can_afford(amount: int) -> bool:
	return playerStats.get("gold", 0) >= amount

func deduct_gold(amount: int) -> void:
	playerStats["gold"] = playerStats.get("gold", 0) - amount
	gold_changed.emit(playerStats["gold"])

func has_empty_inventory_slot() -> bool:
	return player_inventory.find(null) != -1

# ------------- shift clicking -----------------------

func _get_array_for_container(container_type: String) -> Array:
	match container_type:
		"inventory", "brewing_inv":
			return player_inventory
		"hotbar":
			return hotbar_slots
		"crafting":
			return crafting_slots
		"brewing":
			return brewing_slots
		_:
			return []


func _clear_equipped_if_hotbar_slot(slot_idx: int) -> void:
	if equipped_slot_index == slot_idx and hotbar_slots[slot_idx] == null:
		equipped_item = null
		equipped_slot_index = -1


func _move_stack_into_array(source_array: Array, source_index: int, target_array: Array) -> bool:
	if source_index < 0 or source_index >= source_array.size():
		return false

	var entry = source_array[source_index]
	if entry == null:
		return false

	var source_stack := entry as InventoryStack
	if source_stack == null:
		var item_res := entry as ItemData
		if item_res == null:
			return false
		source_stack = InventoryStack.new()
		source_stack.item = item_res
		source_stack.count = 1
		if "quality_stars" in source_stack:
			source_stack.quality_stars = MIN_QUALITY_STARS
		source_array[source_index] = source_stack

	if source_stack.item == null:
		return false

	var moved_any := false

	# merge into matching stacks (same item_name AND same star rating)
	for i in range(target_array.size()):
		var target_stack := target_array[i] as InventoryStack
		if target_stack != null and _stacks_match_for_merge(target_stack, source_stack):
			var space := target_stack.item.max_stack - target_stack.count
			var transfer := mini(space, source_stack.count)
			target_stack.count += transfer
			source_stack.count -= transfer
			moved_any = true
			if source_stack.count <= 0:
				source_array[source_index] = null
				return true

	# leftovers to empty slot
	var empty_index := target_array.find(null)
	if empty_index != -1:
		target_array[empty_index] = source_stack
		source_array[source_index] = null
		return true

	return moved_any


func move_to_hotbar(_item: Resource, inv_index: int, source_type: String = "inventory") -> bool:
	var source_array := _get_array_for_container(source_type)
	if source_array.is_empty():
		return false
	return _move_stack_into_array(source_array, inv_index, hotbar_slots)


func _is_vessel_item(item: ItemData) -> bool:
	if item == null:
		return false
	var lower_name := item.item_name.to_lower()
	if lower_name == "" and item.resource_path != "":
		lower_name = item.resource_path.get_file().get_basename().to_lower()
	return "bottle" in lower_name or "vial" in lower_name or "flask" in lower_name
	
func _is_seed_item(item: ItemData) -> bool:
	if item == null:
		return false
	var lower_name := item.item_name.to_lower()
	if lower_name == "" and item.resource_path != "":
		lower_name = item.resource_path.get_file().get_basename().to_lower()
	return "seed" in lower_name
	

func item_supports_quality(item: ItemData) -> bool:
	if item == null:
		return false
	if _is_vessel_item(item) || _is_seed_item(item):
		return false
	return true
	
func _take_one_from_slot(source_array: Array, source_index: int, source_type: String) -> InventoryStack:
	if source_index < 0 or source_index >= source_array.size():
		return null
	var source_stack := source_array[source_index] as InventoryStack
	if source_stack == null or source_stack.item == null or source_stack.count <= 0:
		return null

	var single := InventoryStack.new()
	single.item = source_stack.item
	single.count = 1
	if "quality_stars" in single:
		single.quality_stars = get_stack_quality_stars(source_stack)

	source_stack.count -= 1
	if source_stack.count <= 0:
		source_array[source_index] = null
		if source_type == "hotbar":
			_clear_equipped_if_hotbar_slot(source_index)

	return single


func move_to_crafting(_item: Resource, inv_index: int, source_type: String = "inventory") -> bool:
	var source_array := _get_array_for_container(source_type)
	if source_array.is_empty():
		return false

	# find first empty slot
	var empty_slot := crafting_slots.find(null)
	if empty_slot == -1:
		return false

	var single := _take_one_from_slot(source_array, inv_index, source_type)
	if single == null:
		return false

	crafting_slots[empty_slot] = single
	return true


func move_to_brewing(_item: Resource, inventory_index: int, source_type: String = "inventory") -> bool:
	var source_array := _get_array_for_container(source_type)
	if source_array.is_empty() or inventory_index < 0 or inventory_index >= source_array.size():
		return false

	var source_stack := source_array[inventory_index] as InventoryStack
	if source_stack == null or source_stack.item == null:
		return false

	var is_vessel := _is_vessel_item(source_stack.item)

	# vessels go into slot 2
	if is_vessel:
		if brewing_slots.size() <= 2 or brewing_slots[2] != null:
			return false
		var single := _take_one_from_slot(source_array, inventory_index, source_type)
		if single == null:
			return false
		brewing_slots[2] = single
		return true

	# ingredients go into slots 0 or 1
	var target_idx := -1
	for i in range(mini(2, brewing_slots.size())):
		if brewing_slots[i] == null:
			target_idx = i
			break
	if target_idx == -1:
		return false

	var single := _take_one_from_slot(source_array, inventory_index, source_type)
	if single == null:
		return false

	brewing_slots[target_idx] = single
	return true


func _merge_stack_into_array(source_array: Array, source_index: int, target_array: Array) -> bool:
	if source_index < 0 or source_index >= source_array.size():
		return false
	var source_stack := source_array[source_index] as InventoryStack
	if source_stack == null or source_stack.item == null:
		return false

	var merged_any := false
	for i in range(target_array.size()):
		var target_stack := target_array[i] as InventoryStack
		if target_stack != null and _stacks_match_for_merge(target_stack, source_stack):
			var space := target_stack.item.max_stack - target_stack.count
			var transfer := mini(space, source_stack.count)
			target_stack.count += transfer
			source_stack.count -= transfer
			merged_any = true
			if source_stack.count <= 0:
				source_array[source_index] = null
				return true
	return merged_any


func move_to_inventory(_item: Resource, source_type: String, source_index: int) -> bool:
	var moved := false
	match source_type:
		"hotbar":
			moved = _move_stack_into_array(hotbar_slots, source_index, player_inventory)
			if moved:
				_clear_equipped_if_hotbar_slot(source_index)
		"crafting":
			# try inventory
			moved = _move_stack_into_array(crafting_slots, source_index, player_inventory)
			# send to hotbar if inventory is full
			if crafting_slots[source_index] != null:
				moved = _move_stack_into_array(crafting_slots, source_index, hotbar_slots) or moved
		"brewing":
			moved = _move_stack_into_array(brewing_slots, source_index, player_inventory)
		"result":
			var res_stack := crafting_result as InventoryStack
			if res_stack != null and add_stack(res_stack):
				crafting_result = null
				moved = true
		"brewing_result":
			var res_stack := brewing_result as InventoryStack
			if res_stack != null and add_stack(res_stack):
				brewing_result = null
				moved = true
	return moved

# ------------------ save / load ----------------------------

const SAVE_PATH = "user://savegame.json"
const ITEMS_JSON_PATH = "res://data/items.json"
const TOOTS_JSON_PATH = "res://data/tools.json"
var item_database: Dictionary = {}
var tool_database: Dictionary = {}

func _load_item_database(path: String, database: Dictionary) -> void:
	if not FileAccess.file_exists(path):
		print_debug("json file not found at: ", path)
		return

	var file = FileAccess.open(path, FileAccess.READ)
	var json_string = file.get_as_text()
	file.close()

	var json = JSON.new()
	if json.parse(json_string) == OK:
		var items_list = json.get_data()
		if items_list is Array:
			for item_data in items_list:
				var item_name = item_data.get("name", "")
				if item_name != "":
					database[item_name] = item_data
	else:
		print("parse error: ", json.get_error_message())

func create_item_by_name(name_id: String) -> ItemData:
	if name_id == "" or not item_database.has(name_id):
		print("no item '" + name_id + "' inside items.json!")
		return null

	var data = item_database[name_id]
	var item = ItemData.new()
	item.item_name = data.get("name", "")
	item.price = int(data.get("price", 0))
	item.description = data.get("description", "")
	item.item_type = data.get("type", "")

	var texture_path = "res://assets/items/" + item.item_type.to_lower() + "/" + item.item_name.to_lower() + ".png"
	if ResourceLoader.exists(texture_path):
		item.item_texture = load(texture_path)
	else:
		print("missing texture file for item: ", texture_path)

	return item

func resume_game() -> void:
	pass

# puts all save info into dictionary to save as json
func save_game() -> void:
	# saving world tiles (planted plants)
	var current_scene = get_tree().current_scene
	if current_scene and current_scene.has_method("save_world_state"):
		current_scene.save_world_state()
	if current_scene is LocationScene and current_scene.location_key != "":
		world = current_scene.location_key

	# get player position
	var player_node = current_scene.find_child("player", true, false) if current_scene else null
	if player_node:
		player_position = player_node.global_position

	# get path of scene
	if current_scene:
		current_scene_path = current_scene.scene_file_path

	var save_data = {
		"player_name": player_name,
		"time": time,
		"world": world,
		"current_scene_path": current_scene_path,
		"player_position": {"x": player_position.x, "y": player_position.y},
		"player_stats": playerStats,
		"player_skills": playerSkills,
		"player_inventory": _inventory_to_paths(player_inventory),
		"hotbar_slots": _inventory_to_paths(hotbar_slots),
		"crafting_slots": _inventory_to_paths(crafting_slots),
		"brewing_slots": _inventory_to_paths(brewing_slots),
		"world_states": world_states
	}

	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		var json_string = JSON.stringify(save_data, "\t")
		file.store_string(json_string)
		file.close()
		print("game saved!")
	else:
		print("error saving game: ", FileAccess.get_open_error())


func load_game() -> void:
	is_loading_save = true

	if not FileAccess.file_exists(SAVE_PATH):
		print("no save file")
		is_loading_save = false
		return

	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file:
		var json_string = file.get_as_text()
		file.close()

		var json = JSON.new()
		var parse_result = json.parse(json_string)

		if parse_result == OK:
			var save_data = json.get_data()

			# restore basics
			player_name = save_data.get("player_name", "player_name")
			time = save_data.get("time", 0.5)
			world = save_data.get("world", "World")
			world_states = save_data.get("world_states", {})

			# restore position coords
			current_scene_path = save_data.get("current_scene_path", "")
			var pos_data = save_data.get("player_position", {"x": 0.0, "y": 0.0})
			player_position = Vector2(pos_data.get("x", 0.0), pos_data.get("y", 0.0))

			# restore dictionaries
			var loaded_stats = save_data.get("player_stats", {})
			for key in loaded_stats.keys():
				if playerStats.has(key):
					playerStats[key] = int(loaded_stats[key]) if loaded_stats[key] is float or loaded_stats[key] is int else loaded_stats[key]

			var loaded_skills = save_data.get("player_skills", {})
			for key in loaded_skills.keys():
				var upper_key = key.to_upper()
				if playerSkills.has(upper_key):
					playerSkills[upper_key] = int(loaded_skills[key])

			# restore items
			player_inventory = _paths_to_inventory(save_data.get("player_inventory", []), PLAYER_INVENTORY_SIZE)
			hotbar_slots = _paths_to_inventory(save_data.get("hotbar_slots", []), 4)
			crafting_slots = _paths_to_inventory(save_data.get("crafting_slots", []), 2)
			brewing_slots = _paths_to_inventory(save_data.get("brewing_slots", []), 3)

			# prevent bugs
			equipped_item = null
			equipped_slot_index = -1

			# go to saved scene
			if current_scene_path != "" and ResourceLoader.exists(current_scene_path):
				get_tree().change_scene_to_file(current_scene_path)
			else:
				var fallback_path = "res://worlds/forest/world.tscn"
				get_tree().change_scene_to_file(fallback_path)

			_deferred_ui_refresh.call_deferred(true)
		else:
			print("JSON Parse Error: ", json.get_error_message(), " at line ", json.get_error_line())
			is_loading_save = false
	else:
		is_loading_save = false

func _get_scene_state_key(scene: Node = null) -> String:
	var target := scene if scene != null else get_tree().current_scene
	if target == get_tree().current_scene and world != "":
		return world
	if target == null:
		return world
	if target.scene_file_path != "":
		return target.scene_file_path
	return target.name


func _ensure_scene_world_state(scene_key: String) -> Dictionary:
	if not world_states.has(scene_key) or not (world_states[scene_key] is Dictionary):
		world_states[scene_key] = {
			"cells": {},
			"tilled_soil": [],
			"dropped_items": [],
			"collected_ids": [],
			"animals": []
		}
	var state: Dictionary = world_states[scene_key]
	if not state.has("animals") or not (state["animals"] is Array):
		state["animals"] = []
	if not state.has("dropped_items") or not (state["dropped_items"] is Array):
		state["dropped_items"] = []
	if not state.has("collected_ids") or not (state["collected_ids"] is Array):
		state["collected_ids"] = []
	return state


func register_dropped_world_item(node: Node2D, stack: InventoryStack, drop_id: String, scene_key: String = "") -> void:
	var key := scene_key if scene_key != "" else _get_scene_state_key()
	var state := _ensure_scene_world_state(key)
	var items: Array = state["dropped_items"]

	var quality_stars := get_stack_quality_stars(stack)

	for entry in items:
		if entry is Dictionary and entry.get("id", "") == drop_id:
			entry["x"] = node.global_position.x
			entry["y"] = node.global_position.y
			entry["count"] = stack.count
			entry["quality_stars"] = quality_stars
			return

	items.append({
		"id": drop_id,
		"name": stack.item.item_name,
		"count": stack.count,
		"quality_stars": quality_stars,
		"x": node.global_position.x,
		"y": node.global_position.y
	})


func mark_world_item_collected(drop_id: String, scene_key: String = "") -> void:
	if drop_id == "":
		return
	var key := scene_key if scene_key != "" else _get_scene_state_key()
	var state := _ensure_scene_world_state(key)

	var collected: Array = state["collected_ids"]
	if not collected.has(drop_id):
		collected.append(drop_id)

	var items: Array = state["dropped_items"]
	for i in range(items.size() - 1, -1, -1):
		var entry = items[i]
		if entry is Dictionary and entry.get("id", "") == drop_id:
			items.remove_at(i)


func capture_scene_dropped_items(scene: Node = null, scene_key_override: String = "") -> void:
	var target := scene if scene != null else get_tree().current_scene
	if target == null:
		return

	var key := scene_key_override if scene_key_override != "" else _get_scene_state_key(target)
	var state := _ensure_scene_world_state(key)
	var collected: Array = state["collected_ids"]
	var captured: Array = []
	var seen_ids := {}

	for node in get_tree().get_nodes_in_group("dropped_item"):
		if not is_instance_valid(node) or not (node is Node2D):
			continue
		if target != null and not target.is_ancestor_of(node):
			continue

		var drop_id: String = node.get("drop_id") if "drop_id" in node else ""
		if drop_id == "" or collected.has(drop_id):
			continue

		var stack: InventoryStack = node.call("get_stack_data") if node.has_method("get_stack_data") else null
		if stack == null or stack.item == null:
			continue

		var quality_stars := get_stack_quality_stars(stack)
		seen_ids[drop_id] = true
		captured.append({
			"id": drop_id,
			"name": stack.item.item_name,
			"count": stack.count,
			"quality_stars": quality_stars,
			"x": (node as Node2D).global_position.x,
			"y": (node as Node2D).global_position.y
		})

	if not captured.is_empty():
		state["dropped_items"] = captured
	else:
		# keep uncollected entries
		var existing: Array = state.get("dropped_items", [])
		var kept: Array = []
		for entry in existing:
			if entry is Dictionary:
				var eid: String = entry.get("id", "")
				if eid != "" and not collected.has(eid):
					kept.append(entry)
		state["dropped_items"] = kept


func restore_scene_dropped_items(scene: Node = null, scene_key_override: String = "") -> void:
	var target := scene if scene != null else get_tree().current_scene
	if target == null:
		return

	var key := scene_key_override if scene_key_override != "" else _get_scene_state_key(target)
	if not world_states.has(key) or not (world_states[key] is Dictionary):
		return

	var state: Dictionary = world_states[key]
	var collected: Array = state.get("collected_ids", [])
	var items: Array = state.get("dropped_items", [])

	for existing in get_tree().get_nodes_in_group("dropped_item"):
		if is_instance_valid(existing) and target.is_ancestor_of(existing):
			existing.queue_free()

	var drop_parent := target.get_node_or_null("DroppedItems")
	if drop_parent == null:
		drop_parent = target

	for entry in items:
		if not (entry is Dictionary):
			continue
		var drop_id: String = entry.get("id", "")
		if drop_id == "" or collected.has(drop_id):
			continue

		var item_name: String = entry.get("name", "")
		var item_res := create_any_item_by_name(item_name) as ItemData
		if item_res == null:
			continue

		var stars := normalize_quality_stars(entry.get("quality_stars", entry.get("quality", MIN_QUALITY_STARS)), MIN_QUALITY_STARS)
		var stack := InventoryStack.new()
		stack.item = item_res
		stack.count = int(entry.get("count", 1))
		if "quality_stars" in stack:
			stack.quality_stars = stars

		var dropped := WORLD_ITEM_SCENE.instantiate() as Node2D
		dropped.add_to_group("dropped_item")
		drop_parent.add_child(dropped)
		dropped.z_index = 2
		dropped.global_position = Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))
		dropped.set("drop_id", drop_id)
		dropped.call("setup_from_stack", stack, 0.0, drop_id)


func _deferred_ui_refresh(should_reposition_player: bool = false) -> void:
	await get_tree().process_frame
	if should_reposition_player:
		var current_scene = get_tree().current_scene
		if not current_scene:
			await get_tree().process_frame
			current_scene = get_tree().current_scene

		if current_scene:
			var player_node = current_scene.find_child("player", true, false)
			if player_node:
				player_node.global_position = player_position
			else:
				print_debug("error cant find player")
		else:
			print_debug("error")

	inventory_updated.emit()
	if has_signal("hotbar_updated"):
		hotbar_updated.emit()
	if has_signal("crafting_updated"):
		crafting_updated.emit()
	if has_signal("brewing_updated"):
		brewing_updated.emit()
	gold_changed.emit(playerStats.get("gold", 0))
	is_loading_save = false


# turns [InventoryStack, null] into [{"name": "acorn", "count": 3, "quality_stars": 4}, null]
func _inventory_to_paths(inventory_array: Array) -> Array:
	var saved_array: Array = []
	for slot in inventory_array:
		var stack := slot as InventoryStack
		if stack != null and stack.item != null and stack.item.item_name != "":
			saved_array.append({
				"name": stack.item.item_name,
				"count": stack.count,
				"quality_stars": get_stack_quality_stars(stack)
			})
		else:
			saved_array.append(null)
	return saved_array


# turns [{"name": "acorn", "count": 3, "quality_stars": 4}, null] back into InventoryStack entries
func _paths_to_inventory(saved_array: Array, fixed_size: int) -> Array:
	var new_inventory: Array = []
	new_inventory.resize(fixed_size)
	new_inventory.fill(null)

	for i in range(mini(saved_array.size(), fixed_size)):
		var entry = saved_array[i]
		if entry is Dictionary:
			var item_name: String = entry.get("name", "")
			var count: int = int(entry.get("count", 1))
			var item_res := create_any_item_by_name(item_name) as ItemData
			if item_res != null:
				var stack := InventoryStack.new()
				stack.item = item_res
				stack.count = count
				if "quality_stars" in stack:
					stack.quality_stars = normalize_quality_stars(
						entry.get("quality_stars", entry.get("quality", MIN_QUALITY_STARS)),
						MIN_QUALITY_STARS
					)
				new_inventory[i] = stack
		elif entry is String and entry != "":
			var item_res := create_any_item_by_name(entry) as ItemData
			if item_res != null:
				var stack := InventoryStack.new()
				stack.item = item_res
				stack.count = 1
				if "quality_stars" in stack:
					stack.quality_stars = MIN_QUALITY_STARS
				new_inventory[i] = stack

	return new_inventory

# creates tools and items from just the name
func create_any_item_by_name(name_id: String) -> Resource:
	if name_id == "":
		return null

	# check item db
	if item_database.has(name_id):
		var data = item_database[name_id]
		var item = ItemData.new()
		item.item_name = data.get("name", "")
		item.price = int(data.get("price", 0))
		item.description = data.get("description", "")
		item.item_type = data.get("type", "")

		var texture_path = "res://assets/items/" + item.item_type.to_lower() + "/" + item.item_name.to_lower() + ".png"
		if ResourceLoader.exists(texture_path):
			item.item_texture = load(texture_path)
		return item

	# check tool db
	elif tool_database.has(name_id):
		var data = tool_database[name_id]
		var tool_item = ItemData.new()
		tool_item.item_name = data.get("name", "")
		tool_item.price = int(data.get("price", 0))
		tool_item.description = data.get("description", "")
		tool_item.item_type = data.get("type", "")

		var texture_path = "res://assets/tools/" + tool_item.item_name.to_lower() + ".png"
		if ResourceLoader.exists(texture_path):
			tool_item.item_texture = load(texture_path)
		return tool_item

	return null
