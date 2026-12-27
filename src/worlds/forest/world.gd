extends LocationScene

@onready var player: CharacterBody2D = $player
@onready var harvestables_tile_map_layer: TileMapLayer = $worldMap/harvestables
@onready var crops_tile_map_layer: TileMapLayer = $worldMap/crops
@onready var soil_tile_map_layer: TileMapLayer = $worldMap/soil
@onready var grass_tile_map_layer: TileMapLayer = $worldMap/grass
@onready var path_tile_map_layer: TileMapLayer = $worldMap/path
@onready var cliff_tile_map_layer: TileMapLayer = $worldMap/cliff
@onready var water_crevices_tile_map_layer: TileMapLayer = $worldMap/water_crevices
@onready var cliff_edges_tile_map_layer: TileMapLayer = $worldMap/cliff_edges
@onready var bridge_tile_map_layer: TileMapLayer = $worldMap/bridge
@onready var water_tile_map_layer: TileMapLayer = $worldMap/water
@onready var house_tile_map_layer: TileMapLayer = $worldMap/house
@onready var trees_tile_map_layer: TileMapLayer = $worldMap/trees
@onready var bushes_tile_map_layer: TileMapLayer = $worldMap/bushes
@onready var bushes2_tile_map_layer: TileMapLayer = $worldMap/bushes2
@onready var fences_tile_map_layer: TileMapLayer = $worldMap/fences
@onready var plant_preview: Sprite2D = $plant_preview
@onready var crop_interactable: InteractableComponent = get_node_or_null("CropInteractable")

# tileset ids
const SOIL_TILESET_SOURCE_ID := 9
const SOIL_ATLAS_COORDS := Vector2i(0, 4)
const FENCE_TERRAIN_SET := 3
const FENCE_TERRAIN_ID := 0 # index of fences terrain inside terrain set 3
const FENCE_MAX_HP := 3
const MAX_TOOL_REACH_PIXELS := 96.0 # 32x32 tile size

# growth stuff
const STAGE_GROWTH_TIME := 5.0 # default seconds per stage
var regrow_timers: Dictionary = {}
var chopped_trees: Array[Vector2i] = []
var placed_fences: Array[Vector2i] = []
var fence_hp: Dictionary = {}
var fence_gates: Dictionary = {} # cell (Vector2i) -> {"source_id": int, "closed": Vector2i, "open": Vector2i, "is_open": bool}
var can_interact: bool = false
var _harvest_target: Dictionary = {}


func _ready() -> void:
	if location_key == "":
		location_key = "World"
	super._ready()
	if crop_interactable == null:
		push_warning("CropInteractable node not found under world scene.")


func _exit_tree() -> void:
	if is_instance_valid(crop_interactable) and crop_interactable.has_method("set_bubble_for_player"):
		crop_interactable.set_bubble_for_player(player, false)
	super._exit_tree()


func _process(delta: float) -> void:
	var cells: Array = regrow_timers.keys()
	for cell_variant in cells:
		var cell: Vector2i = cell_variant
		if not regrow_timers.has(cell):
			continue
		regrow_timers[cell]["time"] -= delta
		if regrow_timers[cell]["time"] <= 0.0:
			advance_growth_stage(cell)

	sync_harvest_indicator()
	update_harvest_highlight(delta)
	update_preview()


func _get_equipped_name() -> String:
	var equipped_item := Globals.get_equipped_item()
	return equipped_item.item_name.to_lower() if equipped_item != null else ""


func find_crop_in_database(coords: Vector2i, source_id: int) -> Variant:
	return DataDB.get_crop_by_tile(coords, source_id)


func get_seedling_coords_fallback(full_coords: Vector2i) -> Vector2i:
	var crop = DataDB.get_crop_by_full_coords(full_coords)
	return crop["seedling"] if crop != null else Vector2i(0, 0)


func get_crop_data_by_seed(seed_name: String) -> Variant:
	return DataDB.get_crop_by_seed(seed_name)


func is_fence_item(item_name: String) -> bool:
	var n := item_name.strip_edges().to_lower()
	return n == "fence" or n.ends_with("_fence") or n.ends_with(" fence")


func is_gate_item(item_name: String) -> bool:
	var n := item_name.strip_edges().to_lower()
	return n == "gate" or n == "fence_gate" or n == "fence gate" or n.ends_with("_gate") or n.ends_with(" gate")


func _get_fence_neighbors(cell: Vector2i) -> Array[Vector2i]:
	return [
		cell + Vector2i.UP,
		cell + Vector2i.DOWN,
		cell + Vector2i.LEFT,
		cell + Vector2i.RIGHT
	]


func _is_fence_or_gate_at(cell: Vector2i) -> bool:
	return placed_fences.has(cell) or fence_gates.has(cell) or _has_tile_at(fences_tile_map_layer, cell)


func _pick_gate_coords(cell: Vector2i) -> Dictionary:
	var has_up := _is_fence_or_gate_at(cell + Vector2i.UP)
	var has_down := _is_fence_or_gate_at(cell + Vector2i.DOWN)
	var has_left := _is_fence_or_gate_at(cell + Vector2i.LEFT)
	var has_right := _is_fence_or_gate_at(cell + Vector2i.RIGHT)

	# vertical below one fence
	if has_up and not has_down and not has_left and not has_right:
		return {"closed": Vector2i(1, 1), "open": Vector2i(1, 2)}

	# vertical between two fences or above one fence
	if (has_up and has_down) or (has_down and not has_up and not has_left and not has_right):
		return {"closed": Vector2i(0, 1), "open": Vector2i(0, 2)}

	# horizontal
	return {"closed": Vector2i(3, 2), "open": Vector2i(3, 1)}


func on_tree_chopped(cell: Vector2i) -> void:
	if not chopped_trees.has(cell):
		chopped_trees.append(cell)


func on_fence_removed(cell: Vector2i) -> void:
	placed_fences.erase(cell)
	fence_hp.erase(cell)
	fence_gates.erase(cell)

	if fences_tile_map_layer == null:
		return

	var remaining_neighbors: Array[Vector2i] = []
	for neighbor in _get_fence_neighbors(cell):
		if fence_gates.has(neighbor):
			continue
		if _has_tile_at(fences_tile_map_layer, neighbor) or placed_fences.has(neighbor):
			remaining_neighbors.append(neighbor)

	if not remaining_neighbors.is_empty():
		fences_tile_map_layer.set_cells_terrain_connect(
			remaining_neighbors,
			FENCE_TERRAIN_SET,
			FENCE_TERRAIN_ID,
			false
		)


func _collect_layer_states(layer: TileMapLayer, layer_name: String, saved_cells: Dictionary) -> void:
	for cell_variant in layer.get_used_cells():
		var cell: Vector2i = cell_variant
		var cell_key := "%d,%d" % [cell.x, cell.y]
		if saved_cells.has(cell_key):
			continue
		var coords := layer.get_cell_atlas_coords(cell)
		var source_id := layer.get_cell_source_id(cell)
		var crop_data = find_crop_in_database(coords, source_id)
		if crop_data != null:
			saved_cells[cell_key] = {
				"is_growing": false,
				"is_harvested": coords == crop_data["empty_coords"],
				"source_id": source_id,
				"layer": layer_name,
				"full_coords": [crop_data["full_coords"].x, crop_data["full_coords"].y],
				"empty_coords": [crop_data["empty_coords"].x, crop_data["empty_coords"].y]
			}


func _collect_extra_state() -> Dictionary:
	var saved_cells := {}

	for cell_variant in regrow_timers.keys():
		var cell: Vector2i = cell_variant
		var timer_data: Dictionary = regrow_timers[cell]
		var cell_key := "%d,%d" % [cell.x, cell.y]
		var layer_name := "harvestables" if timer_data["layer"] == harvestables_tile_map_layer else "crops"
		saved_cells[cell_key] = {
			"is_growing": true,
			"time": timer_data["time"],
			"stage": timer_data["stage"],
			"source_id": timer_data["source_id"],
			"layer": layer_name,
			"middle_coords": [timer_data["middle_coords"].x, timer_data["middle_coords"].y],
			"empty_coords": [timer_data["empty_coords"].x, timer_data["empty_coords"].y],
			"full_coords": [timer_data["full_coords"].x, timer_data["full_coords"].y]
		}

	_collect_layer_states(crops_tile_map_layer, "crops", saved_cells)
	_collect_layer_states(harvestables_tile_map_layer, "harvestables", saved_cells)

	var saved_soil := []
	for cell_variant in soil_tile_map_layer.get_used_cells():
		var cell: Vector2i = cell_variant
		var tile_data := soil_tile_map_layer.get_cell_tile_data(cell)
		if tile_data and tile_data.get_custom_data("is_soil") == true:
			saved_soil.append([cell.x, cell.y])

	var saved_chopped_trees := []
	for cell in chopped_trees:
		saved_chopped_trees.append([cell.x, cell.y])

	var saved_fences := []
	for cell in placed_fences:
		saved_fences.append([cell.x, cell.y])

	var saved_gates := []
	for cell_variant in fence_gates.keys():
		var cell: Vector2i = cell_variant
		var gate: Dictionary = fence_gates[cell]
		var closed: Vector2i = gate.get("closed", Vector2i(3, 2))
		var open: Vector2i = gate.get("open", Vector2i(3, 1))
		saved_gates.append({
			"x": cell.x,
			"y": cell.y,
			"source_id": int(gate.get("source_id", 0)),
			"closed": [closed.x, closed.y],
			"open": [open.x, open.y],
			"is_open": bool(gate.get("is_open", false))
		})

	return {
		"cells": saved_cells,
		"tilled_soil": saved_soil,
		"chopped_trees": saved_chopped_trees,
		"placed_fences": saved_fences,
		"fence_gates": saved_gates
	}


func _apply_extra_state(state: Dictionary) -> void:
	var saved_cells: Dictionary = state.get("cells", {})
	regrow_timers.clear()
	chopped_trees.clear()
	placed_fences.clear()
	fence_hp.clear()
	fence_gates.clear()
	crops_tile_map_layer.clear()
	harvestables_tile_map_layer.clear()

	for cell_arr in state.get("tilled_soil", []):
		soil_tile_map_layer.set_cell(Vector2i(cell_arr[0], cell_arr[1]), SOIL_TILESET_SOURCE_ID, SOIL_ATLAS_COORDS)

	for cell_key in saved_cells.keys():
		var coords_arr := str(cell_key).split(",")
		var cell := Vector2i(int(coords_arr[0]), int(coords_arr[1]))
		var data: Dictionary = saved_cells[cell_key]
		var target_layer := harvestables_tile_map_layer if data.get("layer") == "harvestables" else crops_tile_map_layer
		var source_id := int(data["source_id"])

		if data.get("is_growing", false):
			var mid := Vector2i(data["middle_coords"][0], data["middle_coords"][1])
			var emp := Vector2i(data["empty_coords"][0], data["empty_coords"][1])
			var ful := Vector2i(data["full_coords"][0], data["full_coords"][1])
			var stage := int(data["stage"])

			regrow_timers[cell] = {
				"time": float(data["time"]),
				"stage": stage,
				"source_id": source_id,
				"layer": target_layer,
				"middle_coords": mid,
				"empty_coords": emp,
				"full_coords": ful
			}

			var atlas := emp
			if stage == 0:
				atlas = get_seedling_coords_fallback(ful)
			elif stage == 1:
				atlas = mid
			target_layer.set_cell(cell, source_id, atlas)
		else:
			var key := "empty_coords" if data.get("is_harvested", false) else "full_coords"
			target_layer.set_cell(cell, source_id, Vector2i(data[key][0], data[key][1]))

	var raw_chopped: Variant = state.get("chopped_trees", [])
	if raw_chopped is Array:
		for cell_arr in raw_chopped:
			if cell_arr is Array and cell_arr.size() >= 2:
				var cell := Vector2i(int(cell_arr[0]), int(cell_arr[1]))
				if not chopped_trees.has(cell):
					chopped_trees.append(cell)
				if trees_tile_map_layer != null:
					trees_tile_map_layer.erase_cell(cell)

	var raw_gates: Variant = state.get("fence_gates", [])
	if raw_gates is Array:
		for entry in raw_gates:
			if not (entry is Dictionary):
				continue
			var cell := Vector2i(int(entry.get("x", 0)), int(entry.get("y", 0)))
			var closed_arr: Array = entry.get("closed", [3, 2])
			var open_arr: Array = entry.get("open", [3, 1])
			var gate := {
				"source_id": int(entry.get("source_id", 0)),
				"closed": Vector2i(int(closed_arr[0]), int(closed_arr[1])),
				"open": Vector2i(int(open_arr[0]), int(open_arr[1])),
				"is_open": bool(entry.get("is_open", false))
			}
			fence_gates[cell] = gate
			if fences_tile_map_layer != null:
				var atlas: Vector2i = gate["open"] if gate["is_open"] else gate["closed"]
				fences_tile_map_layer.set_cell(cell, int(gate["source_id"]), atlas)

	var raw_fences: Variant = state.get("placed_fences", [])
	if raw_fences is Array:
		var restore_cells: Array[Vector2i] = []
		for cell_arr in raw_fences:
			if cell_arr is Array and cell_arr.size() >= 2:
				var cell := Vector2i(int(cell_arr[0]), int(cell_arr[1]))
				if fence_gates.has(cell):
					continue
				if not placed_fences.has(cell):
					placed_fences.append(cell)
				restore_cells.append(cell)
		if not restore_cells.is_empty() and fences_tile_map_layer != null:
			fences_tile_map_layer.set_cells_terrain_connect(restore_cells, FENCE_TERRAIN_SET, FENCE_TERRAIN_ID, false)


func _dispatch_equipped_action(equipped_name: String) -> bool:
	var target_pos := get_global_mouse_position()
	if equipped_name == "hoe":
		_play_item_swing(target_pos)
		try_till()
		return true
	if equipped_name == "axe":
		_play_item_swing(target_pos)
		try_chop_tree()
		return true
	if is_gate_item(equipped_name):
		_play_item_swing(target_pos)
		try_place_gate(equipped_name)
		return true
	if is_fence_item(equipped_name):
		_play_item_swing(target_pos)
		try_place_fence(equipped_name)
		return true
	if resolve_animal_type_for_item(equipped_name) != "":
		_play_item_swing(target_pos)
		try_spawn_animal(equipped_name)
		return true
	var seed_crop = get_crop_data_by_seed(equipped_name)
	if seed_crop != null:
		_play_item_swing(target_pos)
		try_plant(seed_crop)
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if _is_ui_blocking_world_input():
		return

	var is_lmb := false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		is_lmb = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT

	var is_tool_action := InputMap.has_action("use_tool") and event.is_action_pressed("use_tool", false)
	var is_interact := event.is_action_pressed("interact", false)
	if not (is_lmb or is_tool_action or is_interact):
		return

	if is_interact:
		if try_toggle_gate():
			get_viewport().set_input_as_handled()
			return
		if not _harvest_target.is_empty():
			try_harvest()
		else:
			_dispatch_equipped_action(_get_equipped_name())
		get_viewport().set_input_as_handled()
		return

	var equipped_name := _get_equipped_name()
	if not _dispatch_equipped_action(equipped_name):
		if not try_toggle_gate():
			try_harvest()
	get_viewport().set_input_as_handled()


func _is_ui_blocking_world_input() -> bool:
	if Globals.game_paused or get_tree().paused:
		return true
	var ui_manager := get_tree().get_first_node_in_group("ui_manager")
	if ui_manager != null and ui_manager.has_method("is_any_menu_open"):
		return bool(ui_manager.call("is_any_menu_open"))
	return false


func try_spawn_animal(item_name: String) -> void:
	print(DataDB.resolve_animal_id_for_item(item_name))
	if not try_spawn_animal_from_item(item_name, player.global_position, player.z_index, "FARMING"):
		push_warning("Failed to spawn animal for item '" + item_name + "' in " + location_key)


func get_hovered_tile_cell(layer: TileMapLayer = soil_tile_map_layer) -> Vector2i:
	return layer.local_to_map(layer.to_local(get_global_mouse_position()))


func is_cell_in_reach(cell: Vector2i, layer: TileMapLayer = soil_tile_map_layer) -> bool:
	var cell_center := layer.to_global(layer.map_to_local(cell))
	return player.global_position.distance_to(cell_center) <= MAX_TOOL_REACH_PIXELS


func _has_tile_at(layer: TileMapLayer, cell: Vector2i) -> bool:
	if layer == null:
		return false
	return layer.get_cell_source_id(cell) != -1 and layer.get_cell_atlas_coords(cell) != Vector2i(-1, -1)


func _safe_custom_data(tile_data: TileData, layer_name: String, layer: TileMapLayer = null) -> Variant:
	if tile_data == null:
		return null
	if tile_data.has_custom_data(layer_name):
		return tile_data.get_custom_data(layer_name)
	if layer != null and layer.tile_set != null:
		var tile_set := layer.tile_set
		for i in range(tile_set.get_custom_layers_count()):
			if tile_set.get_custom_layer_name(i) == layer_name:
				return tile_data.get_custom_data_by_layer_id(i)
	return null


func is_valid_tilling_tile(cell: Vector2i) -> bool:
	# 1. Must be a painted grass tile on the grass layer
	if not _has_tile_at(grass_tile_map_layer, cell):
		return false
	var grass_data := grass_tile_map_layer.get_cell_tile_data(cell)
	var is_grass: Variant = _safe_custom_data(grass_data, "is_grass")
	if is_grass != null and not bool(is_grass):
		return false

	# 2. Must not already be soil or explicitly non-tillable
	var soil_data := soil_tile_map_layer.get_cell_tile_data(cell)
	if soil_data != null:
		if bool(_safe_custom_data(soil_data, "is_soil")):
			return false
		var tillable: Variant = _safe_custom_data(soil_data, "is_tillable")
		if tillable != null and not bool(tillable):
			return false

	# 3. Must not have an active growth timer or anything on blocking layers
	if regrow_timers.has(cell) or fence_gates.has(cell):
		return false

	var blocking_layers: Array[TileMapLayer] = [
		crops_tile_map_layer,
		harvestables_tile_map_layer,
		trees_tile_map_layer,
		fences_tile_map_layer,
		bushes_tile_map_layer,
		bushes2_tile_map_layer,
		house_tile_map_layer,
		water_tile_map_layer,
		water_crevices_tile_map_layer,
		cliff_tile_map_layer,
		cliff_edges_tile_map_layer,
		bridge_tile_map_layer,
		path_tile_map_layer
	]
	for layer in blocking_layers:
		if _has_tile_at(layer, cell):
			return false

	return true


func try_till() -> void:
	var target_cell := get_hovered_tile_cell(soil_tile_map_layer)
	if not is_cell_in_reach(target_cell, soil_tile_map_layer):
		print("Too far to till!")
		return
	if not is_valid_tilling_tile(target_cell):
		print("Cannot till here!")
		return
	soil_tile_map_layer.set_cell(target_cell, SOIL_TILESET_SOURCE_ID, SOIL_ATLAS_COORDS)
	Globals.increase_skill("FARMING")


func is_valid_fence_tile(cell: Vector2i) -> bool:
	if fences_tile_map_layer == null:
		return false
	if fence_gates.has(cell) or _has_tile_at(fences_tile_map_layer, cell):
		return false
	var blocking_layers: Array[TileMapLayer] = [
		crops_tile_map_layer,
		harvestables_tile_map_layer,
		trees_tile_map_layer,
		bushes_tile_map_layer,
		bushes2_tile_map_layer,
		house_tile_map_layer,
		water_tile_map_layer,
		water_crevices_tile_map_layer,
		cliff_tile_map_layer,
		cliff_edges_tile_map_layer,
		bridge_tile_map_layer
	]
	for layer in blocking_layers:
		if _has_tile_at(layer, cell):
			return false
	return true


func try_place_fence(_item_name: String = "") -> bool:
	if fences_tile_map_layer == null:
		return false
	var target_cell := get_hovered_tile_cell(fences_tile_map_layer)
	if not is_cell_in_reach(target_cell, fences_tile_map_layer):
		print("Too far to place fence!")
		return false
	if not is_valid_fence_tile(target_cell):
		print("Cannot place fence here!")
		return false

	var cells_to_connect: Array[Vector2i] = [target_cell]
	for neighbor in _get_fence_neighbors(target_cell):
		if fence_gates.has(neighbor):
			continue
		if _has_tile_at(fences_tile_map_layer, neighbor) or placed_fences.has(neighbor):
			cells_to_connect.append(neighbor)

	fences_tile_map_layer.set_cells_terrain_connect(cells_to_connect, FENCE_TERRAIN_SET, FENCE_TERRAIN_ID, false)

	if not placed_fences.has(target_cell):
		placed_fences.append(target_cell)

	Globals.remove_equipped_item(1)
	return true


func try_place_gate(_item_name: String = "") -> bool:
	if fences_tile_map_layer == null:
		return false

	var cell := get_hovered_tile_cell(fences_tile_map_layer)
	if not is_cell_in_reach(cell, fences_tile_map_layer):
		print("Too far to place gate!")
		return false

	if not placed_fences.has(cell) and not _has_tile_at(fences_tile_map_layer, cell):
		print("Place a fence first!")
		return false

	if fence_gates.has(cell):
		print("Already a gate!")
		return false

	var source_id := fences_tile_map_layer.get_cell_source_id(cell)
	if source_id == -1:
		return false

	var coords := _pick_gate_coords(cell)
	placed_fences.erase(cell)
	fence_hp.erase(cell)

	fence_gates[cell] = {
		"source_id": source_id,
		"closed": coords["closed"],
		"open": coords["open"],
		"is_open": false
	}

	fences_tile_map_layer.set_cell(cell, source_id, coords["closed"])
	Globals.remove_equipped_item(1)
	return true


func try_toggle_gate() -> bool:
	if fences_tile_map_layer == null:
		return false

	var candidates: Array[Vector2i] = [get_hovered_tile_cell(fences_tile_map_layer)]
	var player_cell := fences_tile_map_layer.local_to_map(fences_tile_map_layer.to_local(player.global_position))
	for offset in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var c: Vector2i = player_cell + offset
		if not candidates.has(c):
			candidates.append(c)

	for cell in candidates:
		if not fence_gates.has(cell):
			continue
		if not is_cell_in_reach(cell, fences_tile_map_layer):
			continue
		var gate: Dictionary = fence_gates[cell]
		gate["is_open"] = not bool(gate.get("is_open", false))
		var atlas: Vector2i = gate["open"] if gate["is_open"] else gate["closed"]
		fences_tile_map_layer.set_cell(cell, int(gate["source_id"]), atlas)
		fence_gates[cell] = gate
		return true

	return false


func update_preview() -> void:
	var equipped_name := _get_equipped_name()
	var seed_crop_data = get_crop_data_by_seed(equipped_name)
	var is_fence := is_fence_item(equipped_name)
	var is_gate := is_gate_item(equipped_name)
	if seed_crop_data == null and equipped_name != "hoe" and not is_fence and not is_gate:
		plant_preview.visible = false
		return

	var ref_layer := fences_tile_map_layer if (is_fence or is_gate) else soil_tile_map_layer
	var target_cell := get_hovered_tile_cell(ref_layer)
	plant_preview.global_position = ref_layer.to_global(ref_layer.map_to_local(target_cell))

	var in_reach := is_cell_in_reach(target_cell, ref_layer)
	var is_valid := false
	if in_reach:
		if equipped_name == "hoe":
			is_valid = is_valid_tilling_tile(target_cell)
		elif is_fence:
			is_valid = is_valid_fence_tile(target_cell)
		elif is_gate:
			is_valid = not fence_gates.has(target_cell) and (placed_fences.has(target_cell) or _has_tile_at(fences_tile_map_layer, target_cell))
		else:
			is_valid = is_valid_planting_tile(target_cell)

	plant_preview.visible = true
	if is_valid:
		plant_preview.modulate = Color(0, 1, 0, 0.5)
	elif not in_reach:
		plant_preview.modulate = Color(1, 0.7, 0, 0.35)
	else:
		plant_preview.modulate = Color(1, 0, 0, 0.5)


func try_plant(crop_info: Dictionary) -> void:
	var target_cell := get_hovered_tile_cell(crops_tile_map_layer)
	if not is_cell_in_reach(target_cell, crops_tile_map_layer):
		print("Too far to plant!")
		return
	if not is_valid_planting_tile(target_cell):
		print("cannot plant here!")
		return

	crops_tile_map_layer.set_cell(target_cell, crop_info["source_id"], crop_info["seedling"])
	var growth_time := float(crop_info.get("growth_time", STAGE_GROWTH_TIME))
	regrow_timers[target_cell] = {
		"time": growth_time,
		"growth_time": growth_time,
		"stage": 0,
		"middle_coords": crop_info["middle_coords"],
		"empty_coords": crop_info["empty_coords"],
		"full_coords": crop_info["full_coords"],
		"source_id": crop_info["source_id"],
		"layer": crops_tile_map_layer
	}
	Globals.remove_equipped_item()
	Globals.increase_skill("FARMING")


func is_valid_planting_tile(cell: Vector2i) -> bool:
	var ground_data := soil_tile_map_layer.get_cell_tile_data(cell)
	if ground_data == null or not bool(_safe_custom_data(ground_data, "is_soil")):
		return false
	return crops_tile_map_layer.get_cell_atlas_coords(cell) == Vector2i(-1, -1) and not regrow_timers.has(cell)


func update_harvest_highlight(_delta: float) -> void:
	if harvest_highlight == null:
		return
	if _harvest_target.is_empty() or _is_ui_blocking_world_input():
		harvest_highlight.visible = false
		return

	var equipped_name := _get_equipped_name()
	if (equipped_name == "hoe" or is_fence_item(equipped_name) or is_gate_item(equipped_name) or get_crop_data_by_seed(equipped_name) != null) and plant_preview != null and plant_preview.visible:
		harvest_highlight.visible = false
		return

	var target_layer: TileMapLayer = _harvest_target["layer"]
	var target_cell: Vector2i = _harvest_target["cell"]
	harvest_highlight.global_position = target_layer.to_global(target_layer.map_to_local(target_cell))
	harvest_highlight.visible = true


func _find_harvestable_in_layer(layer: TileMapLayer) -> Dictionary:
	var offsets: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0),
		Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)
	]
	var base_cell := layer.local_to_map(layer.to_local(player.global_position))
	for offset in offsets:
		var cell: Vector2i = base_cell + offset
		if regrow_timers.has(cell):
			continue
		var coords := layer.get_cell_atlas_coords(cell)
		var source_id := layer.get_cell_source_id(cell)
		var crop = find_crop_in_database(coords, source_id)
		if crop != null and coords == crop["full_coords"]:
			return {"cell": cell, "crop": crop, "layer": layer}
	return {}


func find_harvestable_crop() -> Dictionary:
	var wild := _find_harvestable_in_layer(harvestables_tile_map_layer)
	if not wild.is_empty():
		return wild
	return _find_harvestable_in_layer(crops_tile_map_layer)


func sync_harvest_indicator() -> void:
	_harvest_target = find_harvestable_crop()
	var crop_ready := not _harvest_target.is_empty()
	can_interact = crop_ready
	if "can_interact" in player:
		player.can_interact = crop_ready

	if not is_instance_valid(crop_interactable) or not crop_interactable.has_method("set_bubble_for_player"):
		return

	var other_owner_active := false
	if "active_interact_owner" in Globals and Globals.active_interact_owner != null:
		if is_instance_valid(Globals.active_interact_owner) and Globals.active_interact_owner != crop_interactable:
			other_owner_active = true

	var show_bubble := crop_ready and not other_owner_active and not Globals.can_craft and not Globals.can_brew
	crop_interactable.set_bubble_for_player(player, show_bubble)


func try_harvest() -> void:
	if _harvest_target.is_empty():
		return
	harvest_tile(_harvest_target["cell"], _harvest_target["crop"], _harvest_target["layer"])
	if is_instance_valid(crop_interactable) and crop_interactable.has_method("set_bubble_for_player"):
		crop_interactable.set_bubble_for_player(player, false)
	sync_harvest_indicator()


func harvest_tile(cell_coords: Vector2i, crop_info: Dictionary, target_layer: TileMapLayer) -> void:
	var item_id := str(crop_info["item_id"])
	var target_item := DataDB.get_any_item(item_id)
	if target_item == null:
		push_error("error: '" + item_id + "' was not found in DataDB!")
		return

	var harvest_amount := int(crop_info["harvest_amount"])
	var stars := roll_harvest_quality_stars()
	if not Globals.can_fit_item(target_item, harvest_amount, stars):
		print("inventory full!")
		return

	target_layer.set_cell(cell_coords, crop_info["source_id"], crop_info["empty_coords"])
	for _i in range(harvest_amount):
		Globals.add_item(target_item, 1, stars)

	var growth_time := float(crop_info.get("growth_time", STAGE_GROWTH_TIME))
	regrow_timers[cell_coords] = {
		"time": growth_time,
		"growth_time": growth_time,
		"stage": 2,
		"middle_coords": crop_info["middle_coords"],
		"empty_coords": crop_info["empty_coords"],
		"full_coords": crop_info["full_coords"],
		"source_id": crop_info["source_id"],
		"layer": target_layer
	}
	Globals.increase_skill("FARMING")


func advance_growth_stage(cell_coords: Vector2i) -> void:
	var timer_data: Dictionary = regrow_timers[cell_coords]
	var step_time := float(timer_data.get("growth_time", STAGE_GROWTH_TIME))
	var layer: TileMapLayer = timer_data["layer"]
	var stage := int(timer_data["stage"])

	if stage == 0:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["middle_coords"])
		timer_data["stage"] = 1
		timer_data["time"] = step_time
	elif stage == 1:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["empty_coords"])
		timer_data["stage"] = 2
		timer_data["time"] = step_time
	else:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["full_coords"])
		regrow_timers.erase(cell_coords)


func roll_harvest_quality_stars() -> int:
	var farming_lvl := int(Globals.playerSkills.get("FARMING", 0))
	var roll := randf()
	var three_star_chance := clampf(0.08 + farming_lvl * 0.015, 0.08, 0.35)
	var two_star_chance := clampf(0.27 + farming_lvl * 0.02, 0.27, 0.50)

	if roll < three_star_chance:
		return 3
	if roll < three_star_chance + two_star_chance:
		return 2
	return 1
