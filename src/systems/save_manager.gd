class_name SaveManager
extends RefCounted

var _g: Node

func _init(globals_node: Node) -> void:
	_g = globals_node

func drop_item_from_slot(source_type: String, source_index: int) -> void:
	var inv_mgr: InventoryManager = _g._inventory_mgr
	var source_array := inv_mgr._array_for_container(source_type)
	var stack: InventoryStack = null

	if source_type == "result":
		stack = _g.crafting_result as InventoryStack
		_g.crafting_result = null
	elif source_type == "brewing_result":
		stack = _g.brewing_result as InventoryStack
		_g.brewing_result = null
	elif not source_array.is_empty() and source_index >= 0 and source_index < source_array.size():
		stack = source_array[source_index] as InventoryStack
		source_array[source_index] = null
		if source_type == "hotbar":
			inv_mgr._clear_equipped_if_hotbar_slot(source_index)

	if stack == null or stack.item == null:
		return

	var tree := _g.get_tree()
	var player := tree.get_first_node_in_group("player") as Node2D
	var drop_pos := Vector2.ZERO
	if player != null:
		var facing_x := -24.0 if ("animated_sprite" in player and player.animated_sprite != null and player.animated_sprite.flip_h) else 24.0
		drop_pos = player.global_position + Vector2(facing_x + randf_range(-8.0, 8.0), randf_range(6.0, 16.0))

	var parent := tree.current_scene if tree.current_scene != null else tree.root
	var drop_parent := parent.get_node_or_null("DroppedItems")
	if drop_parent == null:
		drop_parent = parent

	var drop_id := str(Time.get_ticks_usec()) + "_" + str(randi())
	var dropped := _g.WORLD_ITEM_SCENE.instantiate() as Node2D
	dropped.add_to_group("dropped_item")
	drop_parent.add_child(dropped)
	dropped.global_position = drop_pos
	dropped.z_index = 2
	dropped.set("drop_id", drop_id)
	dropped.call("setup_from_stack", stack, 0.5, drop_id)
	
	var scene_key: String = _g.world if parent == tree.current_scene and _g.world != "" else _scene_state_key(parent)
	register_dropped_world_item(dropped, stack, drop_id, scene_key)

	_g.inventory_updated.emit()
	if source_type == "hotbar":
		_g.hotbar_updated.emit()
	_g.crafting_updated.emit()
	_g.brewing_updated.emit()

func save_game() -> void:
	var tree := _g.get_tree()
	var current_scene := tree.current_scene
	if current_scene and current_scene.has_method("save_world_state"):
		current_scene.save_world_state()
	if current_scene is LocationScene and current_scene.location_key != "":
		_g.world = current_scene.location_key

	var player_node := current_scene.find_child("player", true, false) if current_scene else null
	if player_node:
		_g.player_position = player_node.global_position
	if current_scene:
		_g.current_scene_path = current_scene.scene_file_path
	if player_node is Node2D:
		_g.player_position = (player_node as Node2D).global_position
	else:
		push_warning("SaveManager.save_game: could not find player node; keeping cached player_position")

	var inv_mgr: InventoryManager = _g._inventory_mgr
	var save_data := {
		"player_name": _g.player_name,
		"time": _g.time,
		"world": _g.world,
		"current_scene_path": _g.current_scene_path,
		"player_position": {"x": _g.player_position.x, "y": _g.player_position.y},
		"player_stats": _g.playerStats,
		"player_skills": _g.playerSkills,
		"player_inventory": inv_mgr.inventory_to_save_array(_g.player_inventory),
		"hotbar_slots": inv_mgr.inventory_to_save_array(_g.hotbar_slots),
		"crafting_slots": inv_mgr.inventory_to_save_array(_g.crafting_slots),
		"brewing_slots": inv_mgr.inventory_to_save_array(_g.brewing_slots),
		"world_states": _g.world_states,
		"brewing_water_level": _g.brewing_water_level,
		"brewing_flame_on": _g.brewing_flame_on,
		"burner_slot": inv_mgr.inventory_to_save_array([_g.burner_slot]),
		"brewing_result": inv_mgr.inventory_to_save_array([_g.brewing_result]),
	}

	var file := FileAccess.open(_g.SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(save_data, "\t"))
		file.close()
		print("game saved!")
	else:
		print("error saving game: ", FileAccess.get_open_error())

func load_game() -> void:
	_g.is_loading_save = true
	if not FileAccess.file_exists(_g.SAVE_PATH):
		print("no save file")
		_g.is_loading_save = false
		return

	var file := FileAccess.open(_g.SAVE_PATH, FileAccess.READ)
	if file == null:
		_g.is_loading_save = false
		return
	var raw_text := file.get_as_text()
	file.close()

	var parsed = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		print("JSON Parse Error in save file")
		_g.is_loading_save = false
		return

	var save_data: Dictionary = parsed
	_g.player_name = str(save_data.get("player_name", "player_name"))
	_g.time = float(save_data.get("time", 0.5))
	_g.world = str(save_data.get("world", "World"))
	_g.world_states = save_data.get("world_states", {})
	_g.current_scene_path = str(save_data.get("current_scene_path", ""))

	var pos_data: Dictionary = save_data.get("player_position", {"x": 0.0, "y": 0.0})
	_g.player_position = Vector2(float(pos_data.get("x", 0.0)), float(pos_data.get("y", 0.0)))

	var loaded_stats: Dictionary = save_data.get("player_stats", {})
	for key in loaded_stats.keys():
		if _g.playerStats.has(key):
			_g.playerStats[key] = int(loaded_stats[key]) if (loaded_stats[key] is float or loaded_stats[key] is int) else loaded_stats[key]

	var loaded_skills: Dictionary = save_data.get("player_skills", {})
	for key in loaded_skills.keys():
		var upper_key := str(key).to_upper()
		if _g.playerSkills.has(upper_key):
			_g.playerSkills[upper_key] = int(loaded_skills[key])

	var inv_mgr: InventoryManager = _g._inventory_mgr
	_g.player_inventory = inv_mgr.save_array_to_inventory(save_data.get("player_inventory", []), _g.PLAYER_INVENTORY_SIZE)
	_g.hotbar_slots = inv_mgr.save_array_to_inventory(save_data.get("hotbar_slots", []), 4)
	_g.crafting_slots = inv_mgr.save_array_to_inventory(save_data.get("crafting_slots", []), 2)
	_g.brewing_slots = inv_mgr.save_array_to_inventory(save_data.get("brewing_slots", []), 3)

	_g.brewing_water_level = clampf(float(save_data.get("brewing_water_level", 1.0)), 0.0, 1.0)
	_g.brewing_flame_on = bool(save_data.get("brewing_flame_on", false))
	_g.burner_slot = inv_mgr.save_array_to_inventory(save_data.get("burner_slot", []), 1)[0]
	_g.brewing_result = inv_mgr.save_array_to_inventory(save_data.get("brewing_result", []), 1)[0]
	
	_g.equipped_item = null
	_g.equipped_slot_index = -1

	var tree := _g.get_tree()
	var target_path: String = _g.current_scene_path if (_g.current_scene_path != "" and ResourceLoader.exists(_g.current_scene_path)) else "res://worlds/forest/world.tscn"
	tree.change_scene_to_file(target_path)
	_deferred_ui_refresh.call_deferred(true)

func register_dropped_world_item(node: Node2D, stack: InventoryStack, drop_id: String, scene_key: String = "") -> void:
	var key := scene_key if scene_key != "" else _scene_state_key()
	var state := _ensure_scene_world_state(key)
	var items: Array = state["dropped_items"]
	var stars: int = _g._inventory_mgr.get_stack_quality_stars(stack)

	for entry in items:
		if entry is Dictionary and entry.get("id", "") == drop_id:
			entry["x"] = node.global_position.x
			entry["y"] = node.global_position.y
			entry["count"] = stack.count
			entry["quality_stars"] = stars
			return

	items.append({
		"id": drop_id,
		"name": stack.item.item_name,
		"count": stack.count,
		"quality_stars": stars,
		"x": node.global_position.x,
		"y": node.global_position.y
	})

func mark_world_item_collected(drop_id: String, scene_key: String = "") -> void:
	if drop_id == "":
		return
	var state := _ensure_scene_world_state(scene_key if scene_key != "" else _scene_state_key())
	var collected: Array = state["collected_ids"]
	if not collected.has(drop_id):
		collected.append(drop_id)

	var items: Array = state["dropped_items"]
	for i in range(items.size() - 1, -1, -1):
		var entry = items[i]
		if entry is Dictionary and entry.get("id", "") == drop_id:
			items.remove_at(i)

func capture_scene_dropped_items(scene: Node = null, scene_key_override: String = "") -> void:
	var tree := _g.get_tree()
	var target := scene if scene != null else tree.current_scene
	if target == null:
		return

	var key := scene_key_override if scene_key_override != "" else _scene_state_key(target)
	var state := _ensure_scene_world_state(key)
	var collected: Array = state["collected_ids"]
	var captured := []

	for node in tree.get_nodes_in_group("dropped_item"):
		if not is_instance_valid(node) or not (node is Node2D) or not target.is_ancestor_of(node):
			continue
		var drop_id: String = str(node.get("drop_id")) if "drop_id" in node else ""
		if drop_id == "" or collected.has(drop_id):
			continue
		var stack: InventoryStack = node.call("get_stack_data") if node.has_method("get_stack_data") else null
		if stack == null or stack.item == null:
			continue
		captured.append({
			"id": drop_id,
			"name": stack.item.item_name,
			"count": stack.count,
			"quality_stars": _g._inventory_mgr.get_stack_quality_stars(stack),
			"x": (node as Node2D).global_position.x,
			"y": (node as Node2D).global_position.y
		})

	if not captured.is_empty():
		state["dropped_items"] = captured
	else:
		var kept := []
		for entry in state.get("dropped_items", []):
			if entry is Dictionary:
				var eid := str(entry.get("id", ""))
				if eid != "" and not collected.has(eid):
					kept.append(entry)
		state["dropped_items"] = kept

func restore_scene_dropped_items(scene: Node = null, scene_key_override: String = "") -> void:
	var tree := _g.get_tree()
	var target := scene if scene != null else tree.current_scene
	if target == null:
		return

	var key := scene_key_override if scene_key_override != "" else _scene_state_key(target)
	if not _g.world_states.has(key) or not (_g.world_states[key] is Dictionary):
		return

	var state: Dictionary = _g.world_states[key]
	var collected: Array = state.get("collected_ids", [])
	for existing in tree.get_nodes_in_group("dropped_item"):
		if is_instance_valid(existing) and target.is_ancestor_of(existing):
			existing.queue_free()

	var drop_parent := target.get_node_or_null("DroppedItems")
	if drop_parent == null:
		drop_parent = target

	var inv_mgr: InventoryManager = _g._inventory_mgr
	for entry in state.get("dropped_items", []):
		if not (entry is Dictionary):
			continue
		var drop_id := str(entry.get("id", ""))
		if drop_id == "" or collected.has(drop_id):
			continue
		var item_res := _g.create_any_item_by_name(str(entry.get("name", ""))) as ItemData
		if item_res == null:
			continue

		var raw_stars: Variant = entry.get("quality_stars", entry.get("quality", _g.MIN_QUALITY_STARS))
		var stack := InventoryStack.new()
		stack.item = item_res
		stack.count = int(entry.get("count", 1))
		if "quality_stars" in stack:
			stack.quality_stars = 0 if not inv_mgr.item_supports_quality(item_res) else inv_mgr.normalize_quality_stars(raw_stars, _g.MIN_QUALITY_STARS)

		var dropped := _g.WORLD_ITEM_SCENE.instantiate() as Node2D
		dropped.add_to_group("dropped_item")
		drop_parent.add_child(dropped)
		dropped.z_index = 2
		dropped.global_position = Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))
		dropped.set("drop_id", drop_id)
		dropped.call("setup_from_stack", stack, 0.0, drop_id)

func _scene_state_key(scene: Node = null) -> String:
	var tree := _g.get_tree()
	var target := scene if scene != null else tree.current_scene
	if target == tree.current_scene and _g.world != "":
		return _g.world
	if target == null:
		return _g.world
	return target.scene_file_path if target.scene_file_path != "" else target.name

func _ensure_scene_world_state(scene_key: String) -> Dictionary:
	if not _g.world_states.has(scene_key) or not (_g.world_states[scene_key] is Dictionary):
		_g.world_states[scene_key] = {
			"cells": {},
			"tilled_soil": [],
			"dropped_items": [],
			"collected_ids": [],
			"animals": []
		}
	var state: Dictionary = _g.world_states[scene_key]
	for k in ["animals", "dropped_items", "collected_ids"]:
		if not state.has(k) or not (state[k] is Array):
			state[k] = []
	return state

func _deferred_ui_refresh(should_reposition_player: bool = false) -> void:
	var tree := _g.get_tree()
	await tree.process_frame
	await tree.process_frame # let LocationScene._ready() and call_deferred restores finish

	if should_reposition_player:
		var current_scene := tree.current_scene
		if current_scene:
			var player_node := _find_player_node(current_scene)
			if player_node is Node2D:
				(player_node as Node2D).global_position = _g.player_position

	_g.inventory_updated.emit()
	_g.hotbar_updated.emit()
	_g.crafting_updated.emit()
	_g.brewing_updated.emit()
	_g.gold_changed.emit(_g.playerStats.get("gold", 0))
	_g.is_loading_save = false

func _find_player_node(root: Node) -> Node:
	var p := root.find_child("player", true, false)
	if p != null:
		return p
	var grouped := root.get_tree().get_nodes_in_group("player")
	return grouped[0] if not grouped.is_empty() else null
