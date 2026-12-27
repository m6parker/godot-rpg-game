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
const BUSHES_TILESET_SOURCE_ID := 6
const CROPS_TILESET_SOURCE_ID := 7
const SOIL_TILESET_SOURCE_ID := 9
const SOIL_ATLAS_COORDS := Vector2i(0, 4)
const MAX_TOOL_REACH_PIXELS := 96.0 # 32x32 tile size

# growth stuff
const STAGE_GROWTH_TIME := 5.0 # seconds per stage
var regrow_timers: Dictionary = {}
var can_interact: bool = false
var _harvest_target: Dictionary = {}

# coords of plants
const CROP_DATABASE: Dictionary = {
	Vector2i(4, 0): {
		"crop_id": "wild_berries",
		"seed_name": "wild_berries_seeds",
		"item_name": "wild_berries",
		"source_id": BUSHES_TILESET_SOURCE_ID,
		"harvest_amount": 1,
		"empty_coords": Vector2i(4, 2),
		"seedling": Vector2i(0, 1),
		"middle_coords": Vector2i(4, 1),
		"full_coords": Vector2i(4, 0)
	},
	Vector2i(2, 0): {
		"crop_id": "blueberries",
		"seed_name": "blueberries_seeds",
		"item_name": "blueberries",
		"source_id": CROPS_TILESET_SOURCE_ID,
		"harvest_amount": 3,
		"empty_coords": Vector2i(3, 0),
		"seedling": Vector2i(0, 1),
		"middle_coords": Vector2i(1, 1),
		"full_coords": Vector2i(2, 0)
	},
	Vector2i(2, 1): {
		"crop_id": "chilli_pepper",
		"seed_name": "chilli_pepper_seeds",
		"item_name": "chilli_pepper",
		"source_id": CROPS_TILESET_SOURCE_ID,
		"harvest_amount": 1,
		"empty_coords": Vector2i(3, 1),
		"seedling": Vector2i(0, 1),
		"middle_coords": Vector2i(1, 1),
		"full_coords": Vector2i(2, 1)
	},
	Vector2i(2, 2): {
		"crop_id": "strawberry",
		"seed_name": "strawberry_seeds",
		"item_name": "strawberry",
		"source_id": CROPS_TILESET_SOURCE_ID,
		"harvest_amount": 1,
		"empty_coords": Vector2i(3, 2),
		"seedling": Vector2i(0, 1),
		"middle_coords": Vector2i(1, 1),
		"full_coords": Vector2i(2, 2)
	},
	Vector2i(2, 3): {
		"crop_id": "carrot",
		"seed_name": "carrot_seeds",
		"item_name": "carrot",
		"source_id": CROPS_TILESET_SOURCE_ID,
		"harvest_amount": 1,
		"empty_coords": Vector2i(3, 3),
		"seedling": Vector2i(0, 0),
		"middle_coords": Vector2i(1, 0),
		"full_coords": Vector2i(2, 3)
	}
}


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
	if coords == Vector2i(-1, -1):
		return null
	for crop_pos in CROP_DATABASE:
		var crop_info: Dictionary = CROP_DATABASE[crop_pos]
		if int(crop_info["source_id"]) == source_id and coords in [
			crop_info["full_coords"],
			crop_info["middle_coords"],
			crop_info["empty_coords"],
			crop_info["seedling"]
		]:
			return crop_info
	return null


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

	return {
		"cells": saved_cells,
		"tilled_soil": saved_soil
	}


func _apply_extra_state(state: Dictionary) -> void:
	var saved_cells: Dictionary = state.get("cells", {})
	regrow_timers.clear()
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


func get_seedling_coords_fallback(full_coords: Vector2i) -> Vector2i:
	for crop_pos in CROP_DATABASE:
		if CROP_DATABASE[crop_pos]["full_coords"] == full_coords:
			return CROP_DATABASE[crop_pos]["seedling"]
	return Vector2i(0, 0)


func _dispatch_equipped_action(equipped_name: String) -> bool:
	if equipped_name == "hoe":
		try_till()
		return true
	if resolve_animal_type_for_item(equipped_name) != "":
		try_spawn_animal(equipped_name)
		return true
	var seed_crop = get_crop_data_by_seed(equipped_name)
	if seed_crop != null:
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

	var equipped_name := _get_equipped_name()
	if is_lmb or is_tool_action:
		if not _dispatch_equipped_action(equipped_name):
			try_harvest()
		get_viewport().set_input_as_handled()
		return

	if not _harvest_target.is_empty():
		try_harvest()
	else:
		_dispatch_equipped_action(equipped_name)
	get_viewport().set_input_as_handled()


func _is_ui_blocking_world_input() -> bool:
	if Globals.game_paused or get_tree().paused:
		return true
	var ui_manager := get_tree().get_first_node_in_group("ui_manager")
	if ui_manager != null and ui_manager.has_method("is_any_menu_open"):
		return bool(ui_manager.call("is_any_menu_open"))
	return false


func try_spawn_animal(item_name: String) -> void:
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
	if regrow_timers.has(cell):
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


func update_preview() -> void:
	var equipped_name := _get_equipped_name()
	var seed_crop_data = get_crop_data_by_seed(equipped_name)
	if seed_crop_data == null and equipped_name != "hoe":
		plant_preview.visible = false
		return

	var target_cell := get_hovered_tile_cell(soil_tile_map_layer)
	plant_preview.global_position = soil_tile_map_layer.to_global(soil_tile_map_layer.map_to_local(target_cell))

	var in_reach := is_cell_in_reach(target_cell, soil_tile_map_layer)
	var is_valid := in_reach and (is_valid_tilling_tile(target_cell) if equipped_name == "hoe" else is_valid_planting_tile(target_cell))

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
	regrow_timers[target_cell] = {
		"time": STAGE_GROWTH_TIME,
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
	if (equipped_name == "hoe" or get_crop_data_by_seed(equipped_name) != null) and plant_preview != null and plant_preview.visible:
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
	var item_name: String = crop_info["item_name"]
	var target_item: ItemData = null
	var normalized_target := item_name.to_lower().strip_edges()

	for key in ItemDatabase.items.keys():
		if str(key).to_lower().strip_edges() == normalized_target:
			target_item = ItemDatabase.items[key]
			break

	if target_item == null:
		push_error("error: '" + item_name + "' was not found in ItemDatabase!")
		return

	var harvest_amount := int(crop_info["harvest_amount"])
	var stars := roll_harvest_quality_stars()
	if not Globals.can_fit_item(target_item, harvest_amount, stars):
		print("inventory full!")
		return

	target_layer.set_cell(cell_coords, crop_info["source_id"], crop_info["empty_coords"])
	for _i in range(harvest_amount):
		Globals.add_item(target_item, 1, stars)

	regrow_timers[cell_coords] = {
		"time": STAGE_GROWTH_TIME,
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
	var layer: TileMapLayer = timer_data["layer"]
	var stage := int(timer_data["stage"])

	if stage == 0:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["middle_coords"])
		timer_data["stage"] = 1
		timer_data["time"] = STAGE_GROWTH_TIME
	elif stage == 1:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["empty_coords"])
		timer_data["stage"] = 2
		timer_data["time"] = STAGE_GROWTH_TIME
	else:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["full_coords"])
		regrow_timers.erase(cell_coords)


func get_crop_data_by_seed(seed_name: String) -> Variant:
	if seed_name == "":
		return null
	for crop_pos in CROP_DATABASE:
		if CROP_DATABASE[crop_pos]["seed_name"] == seed_name:
			return CROP_DATABASE[crop_pos]
	return null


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
