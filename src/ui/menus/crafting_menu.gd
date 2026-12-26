extends Control


func _ready() -> void:
	Globals.crafting_updated.connect(_update_slots)
	$Panel/craft_button.pressed.connect(_on_craft_button_pressed)
	_update_slots()


func _update_slots() -> void:
	var slot1 = $Panel/ingredients_container/ingredient_slot
	var slot2 = $Panel/ingredients_container/ingredient_slot2
	var res_slot = $Panel/yeild_container/yield_slot

	if slot1:
		slot1.display_item(Globals.crafting_slots[0])
	if slot2:
		slot2.display_item(Globals.crafting_slots[1])
	if res_slot:
		slot_display_result(res_slot)

	var can_craft := check_recipe() != null and Globals.crafting_result == null
	$Panel/craft_button.disabled = !can_craft


func slot_display_result(res_slot: Node) -> void:
	if res_slot.has_method("display_item"):
		res_slot.display_item(Globals.crafting_result)


func _extract_item(entry: Variant) -> ItemData:
	if entry is InventoryStack:
		return (entry as InventoryStack).item
	return entry as ItemData


func _find_item_in_database(result_name: String) -> ItemData:
	if ItemDatabase.items.has(result_name):
		return ItemDatabase.items[result_name] as ItemData

	var target := result_name.to_lower().strip_edges()
	for key in ItemDatabase.items.keys():
		var clean_key := str(key).to_lower().strip_edges()
		var underscore_key := clean_key.replace(" ", "_")
		if clean_key == target or underscore_key == target:
			return ItemDatabase.items.get(key) as ItemData
	return null


func check_recipe() -> ItemData:
	var names: Array[String] = []
	for entry in Globals.crafting_slots:
		var item := _extract_item(entry)
		if item != null:
			names.append(item.item_name.to_lower().strip_edges())

	if names.size() < 2:
		return null

	names.sort()
	var recipe_key := ",".join(names)

	if RecipeManager.item_recipes.has(recipe_key):
		var result_name := str(RecipeManager.item_recipes[recipe_key])
		var found_item := _find_item_in_database(result_name)
		if found_item != null:
			return found_item
		print("recipe found, but result item '" + result_name + "' doesnt exist in ItemDatabase!")

	return null


func _compute_result_stars(result_item: ItemData) -> int:
	if not Globals.item_supports_quality(result_item):
		return 0

	var total_stars := 0
	var ingredient_count := 0
	for entry in Globals.crafting_slots:
		var stack := entry as InventoryStack
		if stack != null and stack.item != null and Globals.item_supports_quality(stack.item):
			total_stars += Globals.get_stack_quality_stars(stack)
			ingredient_count += 1

	if ingredient_count <= 0:
		return Globals.MIN_QUALITY_STARS

	return clampi(
		int(round(float(total_stars) / float(ingredient_count))),
		Globals.MIN_QUALITY_STARS,
		Globals.MAX_QUALITY_STARS
	)


func _on_craft_button_pressed() -> void:
	var result := check_recipe()
	if result == null:
		print("invalid ingredients!")
		return

	var result_stack := InventoryStack.new()
	result_stack.item = result
	result_stack.count = 1
	if "quality_stars" in result_stack:
		result_stack.quality_stars = _compute_result_stars(result)

	Globals.crafting_result = result_stack

	Globals.crafting_slots[0] = null
	Globals.crafting_slots[1] = null

	Globals.inventory_updated.emit()
	Globals.crafting_updated.emit()
