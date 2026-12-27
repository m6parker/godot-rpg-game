extends Control

@onready var brewing_inv_container: VBoxContainer = $Panel/inventory/VBoxContainer
@onready var flame: AnimatedSprite2D = $Panel/flame
@onready var flame_button: Button = $Panel/flame_button
var flameOn: bool = false

func _ready() -> void:
	_configure_slot($Panel/ingredients_container/ingredients_slot, "brewing", 0)
	_configure_slot($Panel/ingredients_container/ingredients_slot2, "brewing", 1)
	_configure_slot($Panel/ingredients_container/ingredients_slot3, "brewing", 2)
	_configure_slot($Panel/yeild_container/yield_slot, "brewing_result", 0)
	
	Globals.brewing_updated.connect(_update_slots)
	Globals.inventory_updated.connect(_update_slots)
	$Panel/brew_button.pressed.connect(_on_brew_button_pressed)

	_initialize_inventory_display_slots()
	_update_slots()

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

	var slots = brewing_inv_container.get_children()
	for i in range(slots.size()):
		var slot = slots[i]
		if slot.has_method("display_item"):
			slot.container_type = "brewing_inv"
			slot.slot_index = i


func _extract_item(entry: Variant) -> ItemData:
	if entry is InventoryStack:
		return (entry as InventoryStack).item
	return entry as ItemData


func validate_slot_drop(type: String, index: int, item_data: Resource) -> bool:
	if type == "brewing" and index == 2:
		return Globals.is_vessel_item(_extract_item(item_data))
	return true


func _update_slots() -> void:
	if Globals.brewing_slots.size() < 3:
		return

	var slot1 := $Panel/ingredients_container/ingredients_slot
	var slot2 := $Panel/ingredients_container/ingredients_slot2
	var slot3 := $Panel/ingredients_container/ingredients_slot3
	var res_slot := $Panel/yeild_container/yield_slot

	if slot1: slot1.display_item(Globals.brewing_slots[0])
	if slot2: slot2.display_item(Globals.brewing_slots[1])
	if slot3: slot3.display_item(Globals.brewing_slots[2])

	if res_slot: res_slot.display_item(Globals.brewing_result)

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

	var can_brew := check_recipe() != null and Globals.brewing_result == null
	$Panel/brew_button.disabled = !can_brew


func _find_item_in_database(result_name: String) -> ItemData:
	return DataDB.get_any_item(result_name)

func check_recipe() -> ItemData:
	if Globals.brewing_slots.size() < 3:
		return null
		
	# make sure the last slot only has vessel/bottle items
	var slot3_entry = Globals.brewing_slots[2]
	if slot3_entry == null or not Globals.is_vessel_item(_extract_item(slot3_entry)):
		return null

	var current_ingredients: Array[String] = []
	var item1 := _extract_item(Globals.brewing_slots[0])
	var item2 := _extract_item(Globals.brewing_slots[1])
	if item1 != null:
		current_ingredients.append(item1.item_name.to_lower().strip_edges())
	if item2 != null:
		current_ingredients.append(item2.item_name.to_lower().strip_edges())
	current_ingredients.sort()

	for recipe in RecipeManager.potion_recipes:
		if current_ingredients == recipe.ingredients:
			var result_name := str(recipe.result_item_name).to_lower().strip_edges()
			var found_item := _find_item_in_database(result_name)
			if found_item != null:
				print("match found: ", found_item.item_name, " ~ texture: ", found_item.item_texture.resource_path if found_item.item_texture else "no png image!")
				return found_item
			print("recipe matched but '", result_name, "' does not exist in item json probably!")

	return null


func _on_brew_button_pressed() -> void:
	var base_recipe := check_recipe()
	if base_recipe == null:
		print("error someting went wrong!")
		return

	var finalized_potion := base_recipe.duplicate() as ItemData
	var total_stars := 0
	var ingredient_count := 0

	# only average ingredients in slots 0 and 1 (slot 2 is the bottle/vessel)
	for i in range(2):
		var stack := Globals.brewing_slots[i] as InventoryStack
		if stack != null and stack.item != null:
			var stars := Globals.get_stack_quality_stars(stack) if Globals.has_method("get_stack_quality_stars") else int(stack.get("quality_stars"))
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

	Globals.brewing_result = result_stack
	print("new potion: ", finalized_potion.item_name, " (stars: ", result_stars, ")")

	Globals.brewing_slots[0] = null
	Globals.brewing_slots[1] = null
	Globals.brewing_slots[2] = null

	Globals.inventory_updated.emit()
	Globals.brewing_updated.emit()

	Globals.increase_skill("BREWING")


func _on_flame_button_pressed() -> void:
	flameOn = !flameOn
	flame.visible = flameOn

	if flameOn:
		flame.play()
		flame_button.text = "flame off"
	else:
		flame.stop()
		flame_button.text = "flame on"
