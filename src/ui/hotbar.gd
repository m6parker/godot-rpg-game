extends GridContainer

var currently_equipped_index: int = -1

func _ready() -> void:
	await get_tree().process_frame
	Globals.inventory_updated.connect(_on_hotbar_refresh)
	
	var children = get_children()
	var slot_count = 0
	for child in children:
		if child.has_method("display_item"):
			child.container_type = "hotbar"
			child.slot_index = slot_count
			
			if child.has_method("set_equipped_visual"):
				child.set_equipped_visual(false)
				
			slot_count += 1
			
	_on_hotbar_refresh()

func _on_hotbar_refresh() -> void:
	var children = get_children()
	var slot_count = 0
	var target_array: Array = Globals.hotbar_slots

	for child in children:
		if child.has_method("display_item"):
			if slot_count < target_array.size():
				child.display_item(target_array[slot_count])
			else:
				child.display_item(null)
			slot_count += 1
			
	_update_equipped_highlights()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode <= KEY_4:
			var slot_pressed: int = event.keycode - KEY_1
			if slot_pressed < get_child_count():
				equip_slot(slot_pressed)
			return

	if event is InputEventMouseButton and event.pressed:
		if Globals.get(&"crafting_open") or Globals.get(&"brewing_open"):
			return
		var slot_count := _get_slot_count()
		if slot_count <= 0:
			return

		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cycle_hotbar(-1, slot_count)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cycle_hotbar(1, slot_count)
			get_viewport().set_input_as_handled()

func _get_slot_count() -> int:
	var count := 0
	for child in get_children():
		if child.has_method("display_item"):
			count += 1
	return count

func _cycle_hotbar(delta: int, slot_count: int) -> void:
	var base := currently_equipped_index if currently_equipped_index >= 0 else 0
	var next_index := posmod(base + delta, slot_count)
	_select_slot(next_index)

func equip_slot(index: int) -> void:
	if currently_equipped_index == index:
		currently_equipped_index = -1
		_update_equipped_highlights()
		Globals.equip_item(null, -1)
		return
	_select_slot(index)

func _select_slot(index: int) -> void:
	currently_equipped_index = index
	_update_equipped_highlights()

	var equipped_item = null
	if index >= 0 and index < Globals.hotbar_slots.size():
		equipped_item = Globals.hotbar_slots[index]
	Globals.equip_item(equipped_item, currently_equipped_index)


func _update_equipped_highlights() -> void:
	var children = get_children()
	for i in range(children.size()):
		var child = children[i]
		if child.has_method("set_equipped_visual"):
			child.set_equipped_visual(i == currently_equipped_index)
