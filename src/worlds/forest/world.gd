extends LocationScene

@onready var player: CharacterBody2D = $player
@onready var harvestables_tile_map_layer: TileMapLayer = $worldMap/harvestables
@onready var crops_tile_map_layer: TileMapLayer = $worldMap/crops
@onready var soil_tile_map_layer: TileMapLayer = $worldMap/soil
@onready var plant_preview: Sprite2D = $plant_preview
@onready var crop_interactable: InteractableComponent = get_node_or_null("CropInteractable")

# tileset ids
const BUSHES_TILESET_SOURCE_ID = 6
const CROPS_TILESET_SOURCE_ID = 7
const SOIL_TILESET_SOURCE_ID = 9
const SOIL_ATLAS_COORDS = Vector2i(0, 4)
const MAX_TOOL_REACH_PIXELS := 96.0 # 32x32 tile size

# growth stuff
const STAGE_GROWTH_TIME = 5.0 # seconds per stage
var regrow_timers: Dictionary = {}
var can_interact: bool = false
var _harvest_target: Dictionary = {}

# coords of plants
const CROP_DATABASE: Dictionary = {
	Vector2i(4, 0): {
		"crop_id": "wild_berries",
		"seed_name": "",
		"item_name": "wild_berries",
		"source_id": BUSHES_TILESET_SOURCE_ID,
		"harvest_amount": 1,
		"empty_coords": Vector2i(4, 2),
		"seedling": Vector2i(0,1),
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
		"seedling": Vector2i(0,1),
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
		"seedling": Vector2i(0,1),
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
		"seedling": Vector2i(0,1),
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
		"seedling": Vector2i(0,0),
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
	# growth loop
	for cell in regrow_timers.keys().duplicate():
		regrow_timers[cell]["time"] -= delta
		if regrow_timers[cell]["time"] <= 0:
			advance_growth_stage(cell)

	sync_harvest_indicator()
	update_harvest_highlight(delta)
	# update highlight color
	update_preview()

func find_crop_in_database(coords: Vector2i, source_id: int) -> Variant:
	if coords == Vector2i(-1, -1):
		return null
	for crop_pos in CROP_DATABASE:
		var crop_info = CROP_DATABASE[crop_pos]
		if crop_info["source_id"] == source_id:
			if crop_info["full_coords"] == coords or \
			   crop_info["middle_coords"] == coords or \
			   crop_info["empty_coords"] == coords or \
			   crop_info["seedling"] == coords:
				return crop_info
	return null

func _collect_extra_state() -> Dictionary:
	var saved_cells := {}

	# save everything thats growing
	for cell in regrow_timers.keys():
		var timer_data = regrow_timers[cell]
		var cell_key = str(cell.x) + "," + str(cell.y)

		var layer_name = "crops"
		if timer_data["layer"] == harvestables_tile_map_layer:
			layer_name = "harvestables"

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

	# check layers for fully grown or harvested plants
	for cell in crops_tile_map_layer.get_used_cells():
		var cell_key = str(cell.x) + "," + str(cell.y)
		if saved_cells.has(cell_key):
			continue

		var coords = crops_tile_map_layer.get_cell_atlas_coords(cell)
		var source_id = crops_tile_map_layer.get_cell_source_id(cell)
		var crop_data = find_crop_in_database(coords, source_id)

		if crop_data != null:
			var is_harvested = (coords == crop_data["empty_coords"])
			saved_cells[cell_key] = {
				"is_growing": false,
				"is_harvested": is_harvested,
				"source_id": source_id,
				"layer": "crops",
				"full_coords": [crop_data["full_coords"].x, crop_data["full_coords"].y],
				"empty_coords": [crop_data["empty_coords"].x, crop_data["empty_coords"].y]
			}

	# check for harvested wild bushes
	for cell in harvestables_tile_map_layer.get_used_cells():
		var cell_key = str(cell.x) + "," + str(cell.y)
		if saved_cells.has(cell_key):
			continue

		var coords = harvestables_tile_map_layer.get_cell_atlas_coords(cell)
		var source_id = harvestables_tile_map_layer.get_cell_source_id(cell)
		var crop_data = find_crop_in_database(coords, source_id)

		if crop_data != null:
			var is_harvested = (coords == crop_data["empty_coords"])
			saved_cells[cell_key] = {
				"is_growing": false,
				"is_harvested": is_harvested,
				"source_id": source_id,
				"layer": "harvestables",
				"full_coords": [crop_data["full_coords"].x, crop_data["full_coords"].y],
				"empty_coords": [crop_data["empty_coords"].x, crop_data["empty_coords"].y]
			}

	# save soil
	var saved_soil := []
	for cell in soil_tile_map_layer.get_used_cells():
		var tile_data = soil_tile_map_layer.get_cell_tile_data(cell)
		if tile_data and tile_data.get_custom_data("is_soil") == true:
			saved_soil.append([cell.x, cell.y])

	return {
		"cells": saved_cells,
		"tilled_soil": saved_soil
	}

func _apply_extra_state(state: Dictionary) -> void:
	var saved_cells = state.get("cells", {})

	regrow_timers.clear()
	crops_tile_map_layer.clear()
	harvestables_tile_map_layer.clear()

	# till saved soil before replanting crops
	var saved_soil = state.get("tilled_soil", [])
	for cell_arr in saved_soil:
		var soil_cell = Vector2i(cell_arr[0], cell_arr[1])
		soil_tile_map_layer.set_cell(soil_cell, SOIL_TILESET_SOURCE_ID, SOIL_ATLAS_COORDS)

	for cell_key in saved_cells.keys():
		var coords_arr = cell_key.split(",")
		var cell = Vector2i(int(coords_arr[0]), int(coords_arr[1]))
		var data = saved_cells[cell_key]

		var target_layer = crops_tile_map_layer
		if data["layer"] == "harvestables":
			target_layer = harvestables_tile_map_layer

		var source_id = int(data["source_id"])
		var is_growing = data.get("is_growing", false)

		if is_growing:
			var mid = Vector2i(data["middle_coords"][0], data["middle_coords"][1])
			var emp = Vector2i(data["empty_coords"][0], data["empty_coords"][1])
			var ful = Vector2i(data["full_coords"][0], data["full_coords"][1])
			var current_stage = int(data["stage"])

			regrow_timers[cell] = {
				"time": float(data["time"]),
				"stage": current_stage,
				"source_id": source_id,
				"layer": target_layer,
				"middle_coords": mid,
				"empty_coords": emp,
				"full_coords": ful
			}

			var current_atlas = emp
			if current_stage == 0:
				current_atlas = get_seedling_coords_fallback(ful)
			elif current_stage == 1:
				current_atlas = mid
			elif current_stage == 2:
				current_atlas = emp

			target_layer.set_cell(cell, source_id, current_atlas)
		else:
			var is_harvested = data.get("is_harvested", false)
			if is_harvested:
				var emp = Vector2i(data["empty_coords"][0], data["empty_coords"][1])
				target_layer.set_cell(cell, source_id, emp)
			else:
				var ful = Vector2i(data["full_coords"][0], data["full_coords"][1])
				target_layer.set_cell(cell, source_id, ful)

func get_seedling_coords_fallback(full_coords: Vector2i) -> Vector2i:
	for crop_pos in CROP_DATABASE:
		if CROP_DATABASE[crop_pos]["full_coords"] == full_coords:
			return CROP_DATABASE[crop_pos]["seedling"]
	return Vector2i(0, 0)


func _unhandled_input(event: InputEvent) -> void:
	if _is_ui_blocking_world_input():
		return

	var is_lmb: bool = false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		is_lmb = mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT

	var is_tool_action: bool = InputMap.has_action("use_tool") and event.is_action_pressed("use_tool", false)
	var is_interact: bool = event.is_action_pressed("interact", false)

	if not (is_lmb or is_tool_action or is_interact):
		return

	var equipped_item = Globals.get_equipped_item()
	var equipped_name: String = equipped_item.item_name.to_lower() if equipped_item else ""

	if is_lmb or is_tool_action:
		if equipped_name == "hoe":
			try_till()
		elif resolve_animal_type_for_item(equipped_name) != "":
			try_spawn_animal(equipped_name)
		elif get_crop_data_by_seed(equipped_name) != null:
			try_plant(get_crop_data_by_seed(equipped_name))
		else:
			try_harvest()
		get_viewport().set_input_as_handled()
		return

	# E / interact: harvest if a crop is ready, otherwise allow tool/seed/animal fallback
	if not _harvest_target.is_empty():
		try_harvest()
	elif equipped_name == "hoe":
		try_till()
	elif resolve_animal_type_for_item(equipped_name) != "":
		try_spawn_animal(equipped_name)
	elif get_crop_data_by_seed(equipped_name) != null:
		try_plant(get_crop_data_by_seed(equipped_name))
	get_viewport().set_input_as_handled()


func _is_ui_blocking_world_input() -> bool:
	if Globals.game_paused or get_tree().paused:
		return true
	var ui_manager := get_tree().get_first_node_in_group("ui_manager")
	if ui_manager != null and ui_manager.has_method("is_any_menu_open"):
		return bool(ui_manager.call("is_any_menu_open"))
	return false


func _use_equipped_tool() -> void:
	var equipped_item = Globals.get_equipped_item()
	var equipped_name = equipped_item.item_name.to_lower() if equipped_item else ""

	if equipped_name == "hoe":
		try_till()
	elif resolve_animal_type_for_item(equipped_name) != "":
		try_spawn_animal(equipped_name)
	elif get_crop_data_by_seed(equipped_name) != null:
		try_plant(get_crop_data_by_seed(equipped_name))
		

func try_spawn_animal(item_name: String) -> void:
	var spawned := try_spawn_animal_from_item(item_name, player.global_position, player.z_index, "FARMING")
	if not spawned:
		push_warning("Failed to spawn animal for item '" + item_name + "' in " + location_key)

func get_hovered_tile_cell(layer: TileMapLayer = soil_tile_map_layer) -> Vector2i:
	var mouse_world := get_global_mouse_position()
	var local_pos := layer.to_local(mouse_world)
	return layer.local_to_map(local_pos)


func is_cell_in_reach(cell: Vector2i, layer: TileMapLayer = soil_tile_map_layer) -> bool:
	var cell_center := layer.to_global(layer.map_to_local(cell))
	return player.global_position.distance_to(cell_center) <= MAX_TOOL_REACH_PIXELS



func is_valid_tilling_tile(cell: Vector2i) -> bool:
	# check if already soil
	var current_soil_data = soil_tile_map_layer.get_cell_tile_data(cell)
	if current_soil_data != null and current_soil_data.get_custom_data("is_soil") == true:
		return false # Already tillable soil

	# check if grass
	if current_soil_data != null:
		var is_tillable = current_soil_data.get_custom_data("is_tillable")
		if not is_tillable:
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
	var equipped_item = Globals.get_equipped_item()
	var equipped_name: String = equipped_item.item_name.to_lower() if equipped_item else ""
	var seed_crop_data = get_crop_data_by_seed(equipped_name)

	# hide preview if seeds or hoe is not equipped
	if seed_crop_data == null and equipped_name != "hoe":
		plant_preview.visible = false
		return

	var target_cell := get_hovered_tile_cell(soil_tile_map_layer)
	var cell_local_pos := soil_tile_map_layer.map_to_local(target_cell)
	plant_preview.global_position = soil_tile_map_layer.to_global(cell_local_pos)

	var in_reach := is_cell_in_reach(target_cell, soil_tile_map_layer)
	var is_valid := false
	if equipped_name == "hoe":
		is_valid = in_reach and is_valid_tilling_tile(target_cell)
	else:
		is_valid = in_reach and is_valid_planting_tile(target_cell)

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
	print("planted:", target_cell, " layer y_sort:", crops_tile_map_layer.y_sort_enabled, " z:", crops_tile_map_layer.z_index, " player z:", player.z_index)
	regrow_timers[target_cell] = {
		"time": STAGE_GROWTH_TIME,
		"stage": 0,
		"middle_coords": crop_info["middle_coords"],
		"empty_coords": crop_info['empty_coords'],
		"full_coords": crop_info["full_coords"],
		"source_id": crop_info["source_id"],
		"layer": crops_tile_map_layer
	}

	Globals.remove_equipped_item()
	Globals.increase_skill("FARMING")
	
func is_valid_planting_tile(cell: Vector2i) -> bool:
	var ground_data = soil_tile_map_layer.get_cell_tile_data(cell)
	var is_soil_tile = false
	if ground_data != null:
		is_soil_tile = ground_data.get_custom_data("is_soil")
	if not is_soil_tile:
		return false
	var current_tile_coords = crops_tile_map_layer.get_cell_atlas_coords(cell)
	if current_tile_coords != Vector2i(-1, -1) or regrow_timers.has(cell):
		return false

	return true

func update_harvest_highlight(_delta: float) -> void:
	if harvest_highlight == null:
		return

	if _harvest_target.is_empty() or _is_ui_blocking_world_input():
		harvest_highlight.visible = false
		return

	var target_layer: TileMapLayer = _harvest_target["layer"]
	var target_cell: Vector2i = _harvest_target["cell"]

	var equipped_item = Globals.get_equipped_item()
	var equipped_name: String = equipped_item.item_name.to_lower() if equipped_item else ""
	if equipped_name == "hoe" or get_crop_data_by_seed(equipped_name) != null:
		if plant_preview != null and plant_preview.visible:
			harvest_highlight.visible = false
			return

	harvest_highlight.global_position = target_layer.to_global(target_layer.map_to_local(target_cell))
	harvest_highlight.visible = true
	#var player_node := _find_player_node()
	#if player_node != null:
		#harvest_highlight.z_index = player_node.z_index - 1

func find_harvestable_crop() -> Dictionary:
	var offsets = [
		Vector2i(0, 0),
		Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0),
		Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)
	]

	var h_cell = harvestables_tile_map_layer.local_to_map(
		harvestables_tile_map_layer.to_local(player.global_position)
	)
	for offset in offsets:
		var cell = h_cell + offset
		if regrow_timers.has(cell):
			continue
		var h_coords = harvestables_tile_map_layer.get_cell_atlas_coords(cell)
		var h_source = harvestables_tile_map_layer.get_cell_source_id(cell)
		var wild_crop = find_crop_in_database(h_coords, h_source)
		if wild_crop != null and h_coords == wild_crop["full_coords"]:
			return {"cell": cell, "crop": wild_crop, "layer": harvestables_tile_map_layer}

	var c_cell = crops_tile_map_layer.local_to_map(
		crops_tile_map_layer.to_local(player.global_position)
	)
	for offset in offsets:
		var cell = c_cell + offset
		if regrow_timers.has(cell):
			continue
		var c_coords = crops_tile_map_layer.get_cell_atlas_coords(cell)
		var c_source = crops_tile_map_layer.get_cell_source_id(cell)
		var planted_crop = find_crop_in_database(c_coords, c_source)
		if planted_crop != null and c_coords == planted_crop["full_coords"]:
			return {"cell": cell, "crop": planted_crop, "layer": crops_tile_map_layer}

	return {}

func sync_harvest_indicator() -> void:
	_harvest_target = find_harvestable_crop()
	var crop_ready = not _harvest_target.is_empty()
	can_interact = crop_ready

	if "can_interact" in player:
		player.can_interact = crop_ready

	if not is_instance_valid(crop_interactable) or not crop_interactable.has_method("set_bubble_for_player"):
		return

	var other_owner_active := false
	if "active_interact_owner" in Globals and Globals.active_interact_owner != null:
		if is_instance_valid(Globals.active_interact_owner) and Globals.active_interact_owner != crop_interactable:
			other_owner_active = true

	if other_owner_active or Globals.can_craft or Globals.can_brew:
		crop_interactable.set_bubble_for_player(player, false)
		return

	crop_interactable.set_bubble_for_player(player, crop_ready)

func try_harvest() -> void:
	if _harvest_target.is_empty():
		return

	harvest_tile(
		_harvest_target["cell"],
		_harvest_target["crop"],
		_harvest_target["layer"]
	)
	if is_instance_valid(crop_interactable) and crop_interactable.has_method("set_bubble_for_player"):
		crop_interactable.set_bubble_for_player(player, false)
	sync_harvest_indicator()

func harvest_tile(cell_coords: Vector2i, crop_info: Dictionary, target_layer: TileMapLayer) -> void:
	var item_name: String = crop_info["item_name"]
	var target_item: ItemData = null

	for key in ItemDatabase.items.keys():
		if key.to_lower() == item_name.to_lower().strip_edges():
			target_item = ItemDatabase.items[key]
			break

	if target_item == null:
		push_error("error: '" + item_name + "' was not found in ItemDatabase!")
		return

	var harvest_amount: int = int(crop_info["harvest_amount"])
	var stars := roll_harvest_quality_stars()

	if not Globals.can_fit_item(target_item, harvest_amount, stars):
		print("inventory full!")
		return

	# revert to harvested empty
	target_layer.set_cell(cell_coords, crop_info["source_id"], crop_info["empty_coords"])

	for i in range(harvest_amount):
		Globals.add_item(target_item, 1, stars)

	# growth cycle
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
	print("skills: ", Globals.playerSkills)


func advance_growth_stage(cell_coords: Vector2i) -> void:
	var timer_data = regrow_timers[cell_coords]
	var layer = timer_data["layer"]

	if timer_data["stage"] == 0:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["middle_coords"])
		timer_data["stage"] = 1
		timer_data["time"] = STAGE_GROWTH_TIME
	elif timer_data["stage"] == 1:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["empty_coords"])
		timer_data["stage"] = 2
		timer_data["time"] = STAGE_GROWTH_TIME
	elif timer_data["stage"] == 2:
		layer.set_cell(cell_coords, timer_data["source_id"], timer_data["full_coords"])
		regrow_timers.erase(cell_coords)

# find crop based off seeds name
func get_crop_data_by_seed(seed_name: String) -> Variant:
	if seed_name == "":
		return null
	for crop_pos in CROP_DATABASE:
		if CROP_DATABASE[crop_pos]["seed_name"] == seed_name:
			return CROP_DATABASE[crop_pos]
	return null


func roll_harvest_quality_stars() -> int:
	var farming_lvl: int = int(Globals.playerSkills.get("FARMING", 0))
	var roll := randf()

	# Simple 1–3 star curve that improves slightly with FARMING skill
	var three_star_chance := clampf(0.08 + farming_lvl * 0.015, 0.08, 0.35)
	var two_star_chance := clampf(0.27 + farming_lvl * 0.02, 0.27, 0.50)

	if roll < three_star_chance:
		return 3
	if roll < three_star_chance + two_star_chance:
		return 2
	return 1
