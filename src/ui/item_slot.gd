extends Panel

@onready var icon: TextureRect = $icon if has_node("icon") else null
@onready var hover_sprite: CanvasItem = $hover_sprite if has_node("hover_sprite") else null
@onready var count_label: Label = $count_label if has_node("count_label") else null
@export var container_type: String = "inventory"
@export var slot_index: int = -1
var is_dragging := false
var is_hovered_with_drag := false
@export var item: ItemData
@export var tooltip: PanelContainer
var current_stack: InventoryStack = null


func _ready() -> void:
	if icon:
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if hover_sprite and hover_sprite is Control:
		(hover_sprite as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if count_label:
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)


func _on_mouse_entered() -> void:
	if is_dragging:
		return
	if item != null and tooltip != null:
		var stars := Globals.get_stack_quality_stars(current_stack) if Globals.has_method("get_stack_quality_stars") else 1
		if tooltip.has_method("show_for_stack") and current_stack != null:
			tooltip.call("show_for_stack", current_stack)
		elif tooltip.has_method("show_for_item"):
			# Supports both show_for_item(item, stars) and legacy show_for_item(item)
			var method_list := tooltip.get_method_list()
			var arg_count := 1
			for m in method_list:
				if m.get("name", "") == "show_for_item":
					arg_count = (m.get("args", []) as Array).size()
					break
			if arg_count >= 2:
				tooltip.call("show_for_item", item, stars)
			else:
				tooltip.call("show_for_item", item)


func _on_mouse_exited() -> void:
	if tooltip != null:
		tooltip.hide_tooltip()


func _extract_item(data: Variant) -> ItemData:
	if data is InventoryStack:
		return (data as InventoryStack).item
	return data as ItemData


func _extract_stack(data: Variant) -> InventoryStack:
	if data is InventoryStack:
		return data as InventoryStack
	var item_res := data as ItemData
	if item_res != null:
		var stack := InventoryStack.new()
		stack.item = item_res
		stack.count = 1
		if "quality_stars" in stack and "quality" in item_res:
			stack.quality_stars = clampi(int(round(item_res.quality)), 0, 5)
		return stack
	return null


# see what player is trying to interact with
func get_target_array() -> Array:
	if container_type == "inventory" or container_type == "brewing_inv":
		return Globals.player_inventory
	elif container_type == "hotbar":
		return Globals.hotbar_slots
	elif container_type == "crafting":
		return Globals.crafting_slots
	elif container_type == "brewing":
		return Globals.brewing_slots
	elif container_type == "burner":
		return [Globals.burner_slot] if "burner_slot" in Globals else []
	elif container_type == "brewing_result":
		return [Globals.brewing_result]
	elif container_type == "result":
		return [Globals.crafting_result]
	else:
		return []


func _get_drag_data(_at_position: Vector2) -> Variant:
	var current_array = get_target_array()
	var slot_entry = null

	if container_type == "result":
		slot_entry = Globals.crafting_result
	elif container_type == "brewing_result":
		slot_entry = Globals.brewing_result
	elif container_type == "burner":
		slot_entry = Globals.burner_slot if "burner_slot" in Globals else null
	else:
		if slot_index < 0 or slot_index >= current_array.size():
			return null
		slot_entry = current_array[slot_index]

	var item_resource := _extract_item(slot_entry)
	if item_resource == null:
		return null

	is_dragging = true

	if tooltip != null:
		tooltip.hide_tooltip()

	# show item being moved under cursor
	var preview = TextureRect.new()
	preview.texture = item_resource.item_texture
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if icon:
		preview.size = icon.size
	else:
		preview.size = size

	var preview_container = Control.new()
	preview_container.add_child(preview)
	preview.position = -preview.size / 2
	set_drag_preview(preview_container)

	if icon:
		icon.modulate.a = 0.2

	return {
		"origin_node": self,
		"item_data": slot_entry,
		"origin_slot_index": slot_index
	}


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if container_type == "result" or container_type == "brewing_result":
		return false

	var valid_data = data is Dictionary and data.has("origin_node") and data.has("item_data")
	if not valid_data:
		return false

	var drag_item := _extract_item(data["item_data"])
	if owner and owner.has_method("validate_slot_drop"):
		if not owner.validate_slot_drop(container_type, slot_index, drag_item):
			return false

	if not is_hovered_with_drag:
		_show_hover_visuals()

	return true


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	var origin_node = data["origin_node"]
	var item_to_move = data["item_data"]

	if container_type == "result" or container_type == "brewing_result":
		return

	# Special-case burner slot so it writes directly to Globals.burner_slot
	if container_type == "burner":
		var origin_array = origin_node.get_target_array()
		if origin_node.container_type not in ["result", "brewing_result", "burner"]:
			if origin_node.slot_index < 0 or origin_node.slot_index >= origin_array.size():
				print_debug("Error: Origin slot index out of bounds.")
				return

		var origin_stack := _extract_stack(item_to_move)
		var existing_burner = Globals.burner_slot if "burner_slot" in Globals else null
		var burner_to_place: Variant = origin_stack if origin_stack != null else item_to_move

		if origin_stack != null and origin_stack.count > 1 and origin_node != self:
			var single := InventoryStack.new()
			single.item = origin_stack.item
			single.count = 1
			if "quality_stars" in single and "quality_stars" in origin_stack:
				single.quality_stars = origin_stack.quality_stars
			burner_to_place = single
			origin_stack.count -= 1
			if existing_burner != null:
				Globals.move_to_inventory(existing_burner, "burner", 0)
			Globals.burner_slot = burner_to_place
			_hide_hover_visuals()
			_update_all_systems()
			return

		Globals.burner_slot = burner_to_place
		if origin_node.container_type == "result":
			Globals.crafting_result = null
		elif origin_node.container_type == "brewing_result":
			Globals.brewing_result = null
		elif origin_node.container_type == "burner":
			Globals.burner_slot = burner_to_place
		else:
			origin_array[origin_node.slot_index] = existing_burner
		_hide_hover_visuals()
		_update_all_systems()
		return

	var target_array = get_target_array()
	var origin_array = origin_node.get_target_array()

	if slot_index < 0 or slot_index >= target_array.size():
		print_debug("Error: Slot index out of bounds for the target array.")
		return
	if origin_node.container_type not in ["result", "brewing_result", "burner"]:
		if origin_node.slot_index < 0 or origin_node.slot_index >= origin_array.size():
			print_debug("Error: Origin slot index out of bounds for the origin array.")
			return

	var origin_stack := _extract_stack(item_to_move)
	var target_stack := target_array[slot_index] as InventoryStack

	# station ingredient/vessel slots~ no stacking, take 1 if stacked
	if (container_type == "crafting" or container_type == "brewing") and origin_node != self:
		if target_stack != null:
			return
		if origin_stack != null and origin_stack.count > 1:
			var single := InventoryStack.new()
			single.item = origin_stack.item
			single.count = 1
			if "quality_stars" in single and "quality_stars" in origin_stack:
				single.quality_stars = origin_stack.quality_stars
			target_array[slot_index] = single
			origin_stack.count -= 1
			_hide_hover_visuals()
			_update_all_systems()
			return

	# merge matching stacks when dragging between slots
	if origin_stack != null and target_stack != null and origin_node != self:
		if target_stack.can_stack_with(origin_stack):
			var space := target_stack.item.max_stack - target_stack.count
			var transfer := mini(space, origin_stack.count)
			target_stack.count += transfer
			origin_stack.count -= transfer
			if origin_stack.count <= 0:
				if origin_node.container_type == "result":
					Globals.crafting_result = null
				elif origin_node.container_type == "brewing_result":
					Globals.brewing_result = null
				elif origin_node.container_type == "burner":
					Globals.burner_slot = null
				else:
					origin_array[origin_node.slot_index] = null
			_hide_hover_visuals()
			_update_all_systems()
			return

	var item_already_here = target_array[slot_index]
	target_array[slot_index] = origin_stack if origin_stack != null else item_to_move
	if origin_node.container_type == "result":
		Globals.crafting_result = null
	elif origin_node.container_type == "brewing_result":
		Globals.brewing_result = null
	elif origin_node.container_type == "burner":
		Globals.burner_slot = item_already_here
	else:
		origin_array[origin_node.slot_index] = item_already_here
	_hide_hover_visuals()
	_update_all_systems()


func _process(_delta: float) -> void:
	if is_hovered_with_drag:
		var mouse_pos = get_local_mouse_position()
		if not Rect2(Vector2.ZERO, size).has_point(mouse_pos):
			_hide_hover_visuals()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		_hide_hover_visuals()
		if is_dragging:
			is_dragging = false
			var drag_ok := get_viewport().gui_is_drag_successful()
			if not drag_ok:
				var mouse_pos := get_viewport().get_mouse_position()
				var panel := _get_parent_panel()
				if panel == null or not panel.get_global_rect().has_point(mouse_pos):
					Globals.drop_item_from_slot(container_type, slot_index)
			if icon:
				icon.modulate.a = 1.0


func _get_parent_panel() -> Control:
	var n := get_parent()
	while n != null:
		if n is Panel or n is PanelContainer:
			return n as Control
		n = n.get_parent()
	return null


func _show_hover_visuals() -> void:
	is_hovered_with_drag = true
	if hover_sprite:
		hover_sprite.show()


func _hide_hover_visuals() -> void:
	is_hovered_with_drag = false
	if hover_sprite:
		hover_sprite.hide()


func display_item(data: Variant) -> void:
	current_stack = data as InventoryStack
	var item_res := _extract_item(data)
	item = item_res

	if icon == null:
		return

	if item_res != null:
		icon.texture = item_res.item_texture
		icon.modulate.a = 1.0
		icon.show()
		if count_label:
			var hide_count := container_type == "crafting" or container_type == "brewing"
			var amt := current_stack.count if current_stack != null else 1
			count_label.text = str(amt) if (amt > 1 and not hide_count) else ""
			count_label.visible = amt > 1 and not hide_count
	else:
		current_stack = null
		icon.texture = null
		icon.hide()
		if count_label:
			count_label.text = ""
			count_label.hide()
		if tooltip != null:
			tooltip.hide_tooltip()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and Input.is_key_pressed(KEY_SHIFT):
			handle_shift_click()


func handle_shift_click() -> void:
	var entry := get_item_in_this_slot()
	if entry == null:
		return

	match container_type:
		"inventory", "hotbar", "brewing_inv":
			if Globals.get(&"brewing_open"):
				if Globals.move_to_brewing(entry, slot_index, container_type):
					print("moved to brewing station")
			elif Globals.get(&"crafting_open"):
				if Globals.move_to_crafting(entry, slot_index, container_type):
					print("moved to crafting station")
			elif container_type != "hotbar":
				Globals.move_to_hotbar(entry, slot_index, container_type)
			else:
				if Globals.move_to_inventory(entry, container_type, slot_index):
					print("moved to inventory")

		"crafting", "brewing", "burner", "result", "brewing_result":
			if Globals.move_to_inventory(entry, container_type, slot_index):
				print("moved to inventory")

	_update_all_systems()


func _update_all_systems() -> void:
	Globals.inventory_updated.emit()
	if Globals.has_signal("crafting_updated"):
		Globals.crafting_updated.emit()
	if Globals.has_signal("brewing_updated"):
		Globals.brewing_updated.emit()


func get_item_in_this_slot() -> Resource:
	match container_type:
		"result":
			return Globals.crafting_result
		"brewing_result":
			return Globals.brewing_result
		"burner":
			return Globals.burner_slot if "burner_slot" in Globals else null
		"crafting":
			return Globals.crafting_slots[slot_index] if slot_index < Globals.crafting_slots.size() else null
		"brewing":
			return Globals.brewing_slots[slot_index] if slot_index < Globals.brewing_slots.size() else null
		"hotbar":
			return Globals.hotbar_slots[slot_index] if slot_index < Globals.hotbar_slots.size() else null
		"inventory", "brewing_inv":
			return Globals.player_inventory[slot_index] if slot_index < Globals.player_inventory.size() else null
		_:
			return null

func _get_burner_slot() -> Variant:
	return Globals.burner_slot if "burner_slot" in Globals else null

func _set_burner_slot(value: Variant) -> void:
	if not ("burner_slot" in Globals):
		push_warning("Globals.burner_slot does not exist; cannot store burner item.")
		return
	Globals.burner_slot = value as InventoryStack

# shows which hotbar slot is equipped
func set_equipped_visual(is_equipped: bool) -> void:
	if hover_sprite:
		hover_sprite.visible = is_equipped
