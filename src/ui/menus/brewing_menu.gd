extends Control

@onready var brewing_inv_container: GridContainer = $Panel/inventory/TextureRect/VBoxContainer
@onready var flame: AnimatedSprite2D = $Panel/flame
@onready var flame_button: Button = $Panel/flame_button
@onready var brew_button: Button = $Panel/brew_button

@onready var slot1: Node = $Panel/ingredients_container/ingredients_slot
@onready var slot2: Node = $Panel/ingredients_container/ingredients_slot2
@onready var slot3: Node = $Panel/ingredients_container/ingredients_slot3
@onready var res_slot: Node = $Panel/yeild_container/yield_slot

@onready var burner_image: TextureRect = $Panel/burner_image
@onready var burner_slot: Node = $Panel/burner_slot

@onready var water_tank_image: TextureRect = $Panel/background
@export var water_tank_full_path: String = "res://assets/ui/brewing/brewingUI_water_full.png"
@export var water_tank_75_path: String = "res://assets/ui/brewing/brewingUI_water_75.png"
@export var water_tank_50_path: String = "res://assets/ui/brewing/brewingUI_water_50.png"
@export var water_tank_25_path: String = "res://assets/ui/brewing/brewingUI_water_25.png"
@export var water_tank_empty_path: String = "res://assets/ui/brewing/brewingUI_empty.png"

var _water_textures: Dictionary = {}

func _ready() -> void:
	_configure_slot(slot1, "brewing", 0)
	_configure_slot(slot2, "brewing", 1)
	_configure_slot(slot3, "brewing", 2)
	_configure_slot(res_slot, "brewing_result", 0)
	_configure_slot(burner_slot, "burner", 0)

	_cache_water_textures()

	if not Globals.brewing_updated.is_connected(_update_slots):
		Globals.brewing_updated.connect(_update_slots)
	if not Globals.inventory_updated.is_connected(_update_slots):
		Globals.inventory_updated.connect(_update_slots)
	if brew_button and not brew_button.pressed.is_connected(_on_brew_button_pressed):
		brew_button.pressed.connect(_on_brew_button_pressed)

	_initialize_inventory_display_slots()
	_update_slots()

func _get_water_level() -> float:
	if "brewing_water_level" in Globals:
		return clampf(float(Globals.brewing_water_level), 0.0, 1.0)
	return 1.0

func _set_water_level(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0)
	if "brewing_water_level" in Globals:
		Globals.brewing_water_level = clamped

func _is_flame_on() -> bool:
	return bool(Globals.brewing_flame_on) if "brewing_flame_on" in Globals else false

func _set_flame_on(value: bool) -> void:
	if "brewing_flame_on" in Globals:
		Globals.brewing_flame_on = value

func _cache_water_textures() -> void:
	var paths := {
		1.0: water_tank_full_path,
		0.75: water_tank_75_path,
		0.5: water_tank_50_path,
		0.25: water_tank_25_path,
		0.0: water_tank_empty_path,
	}
	for level in paths:
		var path: String = paths[level]
		if ResourceLoader.exists(path):
			_water_textures[level] = load(path) as Texture2D
		else:
			push_warning("Water tank texture not found: %s" % path)

func _update_water_tank() -> void:
	if water_tank_image == null:
		return

	var level := _get_water_level()
	var key := 0.0
	if level > 0.75:
		key = 1.0
	elif level > 0.5:
		key = 0.75
	elif level > 0.25:
		key = 0.5
	elif level > 0.0:
		key = 0.25

	if _water_textures.has(key):
		water_tank_image.texture = _water_textures[key]

func _configure_slot(slot: Node, type: String, idx: int) -> void:
	if slot == null:
		return
	if "container_type" in slot:
		slot.container_type = type
	if "slot_index" in slot:
		slot.slot_index = idx

func _initialize_inventory_display_slots() -> void:
	if not brewing_inv_container:
		return

	var slots := brewing_inv_container.get_children()
	for i in range(slots.size()):
		var slot := slots[i]
		if slot.has_method("display_item"):
			_configure_slot(slot, "brewing_inv", i)

func _extract_item(entry: Variant) -> ItemData:
	if entry is InventoryStack:
		return (entry as InventoryStack).item
	if entry is Dictionary and entry.has("stack"):
		return _extract_item(entry["stack"])
	return entry as ItemData

func _sync_flame_ui(has_burner: bool) -> void:
	var active := _is_flame_on() and has_burner
	_set_flame_on(active)

	if flame_button:
		flame_button.visible = has_burner
		flame_button.text = "flame off" if active else "flame on"

	if flame:
		flame.visible = active
		if active:
			if not flame.is_playing():
				flame.play()
		else:
			flame.stop()

func _update_slots() -> void:
	_update_water_tank()

	if Globals.brewing_slots.size() < 3:
		return

	if slot1:
		slot1.display_item(Globals.brewing_slots[0])
	if slot2:
		slot2.display_item(Globals.brewing_slots[1])
	if slot3:
		slot3.display_item(Globals.brewing_slots[2])

	var has_result := Globals.brewing_result != null
	if res_slot:
		res_slot.display_item(Globals.brewing_result)
		res_slot.visible = has_result
		if "mouse_filter" in res_slot:
			res_slot.mouse_filter = Control.MOUSE_FILTER_STOP if has_result else Control.MOUSE_FILTER_IGNORE

	if slot3:
		slot3.visible = !has_result

	if brewing_inv_container:
		var inv_slots := brewing_inv_container.get_children()
		for i in range(inv_slots.size()):
			var slot := inv_slots[i]
			if not slot.has_method("display_item"):
				continue
			if i < Globals.player_inventory.size():
				slot.display_item(Globals.player_inventory[i])
			else:
				slot.display_item(null)

	var has_water := _get_water_level() > 0.0
	var can_brew := check_recipe() != null and not has_result and has_water
	if brew_button:
		brew_button.disabled = !can_brew

	var burner_entry: Variant = Globals.burner_slot if "burner_slot" in Globals else null
	var has_burner := _is_bunsen_burner(burner_entry)

	if burner_slot:
		if burner_slot.has_method("display_item"):
			burner_slot.display_item(burner_entry)
		burner_slot.visible = !has_burner
		if "mouse_filter" in burner_slot:
			burner_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE if has_burner else Control.MOUSE_FILTER_STOP

	if burner_image:
		burner_image.visible = has_burner

	_sync_flame_ui(has_burner)

func _find_item_in_database(result_name: String) -> ItemData:
	return DataDB.get_any_item(result_name)

func check_recipe() -> ItemData:
	if Globals.brewing_slots.size() < 3:
		return null

	var slot3_entry: Variant = Globals.brewing_slots[2]
	var vessel_item := _extract_item(slot3_entry)
	if vessel_item == null or not Globals.is_vessel_item(vessel_item):
		return null

	var current_ingredients: Array[String] = []
	for i in range(2):
		var item := _extract_item(Globals.brewing_slots[i])
		if item != null:
			current_ingredients.append(item.item_name.to_lower().strip_edges())
	current_ingredients.sort()

	for recipe in RecipeManager.potion_recipes:
		if current_ingredients == recipe.ingredients:
			var result_name := str(recipe.result_item_name).to_lower().strip_edges()
			var found_item := _find_item_in_database(result_name)
			if found_item != null:
				return found_item
			push_warning("Recipe matched '%s', but item was not found in DataDB." % result_name)

	return null

func _on_brew_button_pressed() -> void:
	if _get_water_level() <= 0.0:
		push_warning("Water tank is empty.")
		return

	var base_recipe := check_recipe()
	if base_recipe == null:
		push_warning("Brew button pressed with no valid recipe.")
		return

	var finalized_potion := base_recipe.duplicate() as ItemData
	var total_stars := 0
	var ingredient_count := 0

	for i in range(2):
		var stack := Globals.brewing_slots[i] as InventoryStack
		if stack != null and stack.item != null:
			var stars := 0
			if Globals.has_method("get_stack_quality_stars"):
				stars = Globals.get_stack_quality_stars(stack)
			elif "quality_stars" in stack:
				stars = int(stack.quality_stars)
			if stars > 0:
				total_stars += stars
				ingredient_count += 1

	var result_stars := Globals.MIN_QUALITY_STARS
	if ingredient_count > 0:
		result_stars = clampi(
			int(round(float(total_stars) / float(ingredient_count))),
			Globals.MIN_QUALITY_STARS,
			Globals.MAX_QUALITY_STARS
		)

	var result_stack := InventoryStack.new()
	result_stack.item = finalized_potion
	result_stack.count = 1
	if "quality_stars" in result_stack:
		result_stack.quality_stars = result_stars

	Globals.brewing_slots[0] = null
	Globals.brewing_slots[1] = null
	Globals.brewing_slots[2] = null
	Globals.brewing_result = result_stack

	_set_water_level(_get_water_level() - 0.25)

	Globals.inventory_updated.emit()
	Globals.brewing_updated.emit()

	Globals.increase_skill("BREWING")

func _is_bunsen_burner(entry: Variant) -> bool:
	var item := _extract_item(entry)
	if item == null:
		return false
	if "item_name" in item and str(item.item_name).to_lower().strip_edges() == "bunsen_burner":
		return true
	if "resource_name" in item and str(item.resource_name).to_lower().strip_edges() == "bunsen_burner":
		return true
	return false

func validate_slot_drop(type: String, index: int, item_data: Variant) -> bool:
	if type == "brewing" and index == 2:
		var item := _extract_item(item_data)
		return item != null and Globals.is_vessel_item(item)
	if type == "burner":
		return _is_bunsen_burner(item_data)
	return true

func _on_flame_button_pressed() -> void:
	var burner_entry: Variant = Globals.burner_slot if "burner_slot" in Globals else null
	var has_burner := _is_bunsen_burner(burner_entry)
	if not has_burner:
		_sync_flame_ui(false)
		return

	_set_flame_on(!_is_flame_on())
	_sync_flame_ui(true)
