class_name InventoryManager
extends RefCounted

var _g: Node


func _init(globals_node: Node) -> void:
	_g = globals_node

func is_vessel_item(item: ItemData) -> bool:
	var n := _item_slug(item)
	return "bottle" in n or "vial" in n or "flask" in n

func is_seed_item(item: ItemData) -> bool:
	return "seed" in _item_slug(item)

func is_tool_item(item: ItemData) -> bool:
	if item == null:
		return false
	if item.item_type.to_lower().strip_edges() == "tool":
		return true
	return DataDB.tools.has(DataDB.norm(item.item_name))

func is_building_item(item: ItemData) -> bool:
	var n := _item_slug(item)
	return "wood" in n or "fence" in n

func item_supports_quality(item: ItemData) -> bool:
	if item == null:
		return false
	return not is_vessel_item(item) and not is_seed_item(item) and not is_tool_item(item) and not is_building_item(item)

func normalize_quality_stars(raw_quality: Variant, default_stars: int = 1) -> int:
	var max_stars: int = _g.MAX_QUALITY_STARS
	if raw_quality == null:
		return clampi(default_stars, 0, max_stars)
	if raw_quality is int:
		return clampi(raw_quality, 0, max_stars)
	if raw_quality is float:
		if is_nan(raw_quality) or raw_quality <= 0.0:
			return clampi(default_stars, 0, max_stars)
		return clampi(int(round(raw_quality)), 0, max_stars)
	return clampi(default_stars, 0, max_stars)

func get_stack_quality_stars(stack: InventoryStack, default_stars: int = 1) -> int:
	if stack == null:
		return 0
	if stack.item != null and not item_supports_quality(stack.item):
		return 0
	if stack.has_method("get_quality_stars"):
		return clampi(int(stack.call("get_quality_stars")), 0, _g.MAX_QUALITY_STARS)
	if "quality_stars" in stack:
		return normalize_quality_stars(stack.quality_stars, default_stars)
	if stack.item != null and "quality" in stack:
		return normalize_quality_stars(stack.item.quality, default_stars)
	return normalize_quality_stars(default_stars, default_stars)

func stacks_match_for_merge(target_stack: InventoryStack, incoming_stack: InventoryStack) -> bool:
	if target_stack == null or incoming_stack == null or target_stack == incoming_stack:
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

func add_stack(stack: InventoryStack) -> bool:
	if stack == null or stack.item == null or stack.count <= 0:
		return false
	return add_item(stack.item, stack.count, get_stack_quality_stars(stack))

func add_item(item_resource: ItemData, amount: int = 1, quality_stars: int = 1) -> bool:
	if item_resource == null or amount <= 0:
		return false

	var stars := 0 if not item_supports_quality(item_resource) else normalize_quality_stars(quality_stars, _g.MIN_QUALITY_STARS)
	var remaining := amount
	var changed := false
	var inv: Array = _g.player_inventory

	if item_resource.max_stack > 1:
		for entry in inv:
			var stack := entry as InventoryStack
			if stack != null and stack.item != null and stack.item.item_name == item_resource.item_name:
				if get_stack_quality_stars(stack) != stars:
					continue
				var space := stack.item.max_stack - stack.count
				if space > 0:
					var to_add := mini(space, remaining)
					stack.count += to_add
					remaining -= to_add
					changed = true
					if remaining <= 0:
						break

	while remaining > 0:
		var empty_index := inv.find(null)
		if empty_index == -1:
			break
		var cap := maxi(1, item_resource.max_stack)
		var to_add := mini(cap, remaining)
		var new_stack := InventoryStack.new()
		new_stack.item = item_resource
		new_stack.count = to_add
		if "quality_stars" in new_stack:
			new_stack.quality_stars = stars
		inv[empty_index] = new_stack
		remaining -= to_add
		changed = true

	if changed:
		_g.inventory_updated.emit()
	return remaining == 0

func can_fit_item(item_resource: ItemData, amount: int = 1, quality_stars: int = 1) -> bool:
	if item_resource == null or amount <= 0:
		return false
	var stars := 0 if not item_supports_quality(item_resource) else normalize_quality_stars(quality_stars, _g.MIN_QUALITY_STARS)
	var cap := maxi(1, item_resource.max_stack)
	var space := 0

	for slot in _g.player_inventory:
		var stack := slot as InventoryStack
		if stack == null:
			space += cap
		elif stack.item != null and stack.item.item_name == item_resource.item_name:
			if cap > 1 and get_stack_quality_stars(stack) == stars:
				space += maxi(0, item_resource.max_stack - stack.count)
		if space >= amount:
			return true
	return false

func equip_item(stack: Resource, slot_index: int) -> void:
	var inv_stack := stack as InventoryStack
	if inv_stack != null and inv_stack.item != null:
		_g.equipped_item = inv_stack.item
		_g.equipped_slot_index = slot_index
	else:
		_g.equipped_item = null
		_g.equipped_slot_index = -1

func remove_equipped_item(amount: int = 1) -> void:
	var idx: int = _g.equipped_slot_index
	if idx < 0 or idx >= _g.hotbar_slots.size():
		return
	var stack := _g.hotbar_slots[idx] as InventoryStack
	if stack == null:
		_g.equipped_item = null
		_g.equipped_slot_index = -1
		return
	stack.count -= amount
	if stack.count <= 0:
		_g.hotbar_slots[idx] = null
		_g.equipped_item = null
		_g.equipped_slot_index = -1
	_g.inventory_updated.emit()

func move_to_hotbar(_item: Resource, inv_index: int, source_type: String = "inventory") -> bool:
	var src := _array_for_container(source_type)
	if src.is_empty():
		return false
	var moved := _move_stack_into_array(src, inv_index, _g.hotbar_slots)
	if moved and source_type == "hotbar":
		_sync_equipped_after_hotbar_change(inv_index)
	return moved

func move_to_crafting(_item: Resource, inv_index: int, source_type: String = "inventory") -> bool:
	var src := _array_for_container(source_type)
	var empty_slot: int = _g.crafting_slots.find(null)
	if src.is_empty() or empty_slot == -1:
		return false
	var single := _take_one_from_slot(src, inv_index, source_type)
	if single == null:
		return false
	_g.crafting_slots[empty_slot] = single
	return true

func move_to_brewing(_item: Resource, inventory_index: int, source_type: String = "inventory") -> bool:
	var src := _array_for_container(source_type)
	if src.is_empty() or inventory_index < 0 or inventory_index >= src.size():
		return false
	var source_stack := src[inventory_index] as InventoryStack
	if source_stack == null or source_stack.item == null:
		return false

	if is_vessel_item(source_stack.item):
		if _g.brewing_slots.size() <= 2 or _g.brewing_slots[2] != null:
			return false
		var single := _take_one_from_slot(src, inventory_index, source_type)
		if single == null:
			return false
		_g.brewing_slots[2] = single
		return true

	var target_idx := -1
	for i in range(mini(2, _g.brewing_slots.size())):
		if _g.brewing_slots[i] == null:
			target_idx = i
			break
	if target_idx == -1:
		return false
	var single := _take_one_from_slot(src, inventory_index, source_type)
	if single == null:
		return false
	_g.brewing_slots[target_idx] = single
	return true

func move_to_inventory(_item: Resource, source_type: String, source_index: int) -> bool:
	match source_type:
		"hotbar":
			var moved := _move_stack_into_array(_g.hotbar_slots, source_index, _g.player_inventory)
			if moved:
				_sync_equipped_after_hotbar_change(source_index)
			return moved
		"crafting":
			var moved := _move_stack_into_array(_g.crafting_slots, source_index, _g.player_inventory)
			if _g.crafting_slots[source_index] != null:
				moved = _move_stack_into_array(_g.crafting_slots, source_index, _g.hotbar_slots) or moved
			return moved
		"brewing":
			return _move_stack_into_array(_g.brewing_slots, source_index, _g.player_inventory)
		"result":
			var res := _g.crafting_result as InventoryStack
			if res != null and add_stack(res):
				_g.crafting_result = null
				return true
		"brewing_result":
			var res := _g.brewing_result as InventoryStack
			if res != null and add_stack(res):
				_g.brewing_result = null
				return true
	return false

func inventory_to_save_array(arr: Array) -> Array:
	var out := []
	for slot in arr:
		var stack := slot as InventoryStack
		if stack != null and stack.item != null and stack.item.item_name != "":
			out.append({
				"name": stack.item.item_name,
				"count": stack.count,
				"quality_stars": get_stack_quality_stars(stack)
			})
		else:
			out.append(null)
	return out

func save_array_to_inventory(saved_array: Array, fixed_size: int) -> Array:
	var out := []
	out.resize(fixed_size)
	out.fill(null)

	for i in range(mini(saved_array.size(), fixed_size)):
		var entry = saved_array[i]
		var item_name := ""
		var count := 1
		var raw_stars: Variant = 0

		if entry is Dictionary:
			item_name = str(entry.get("name", ""))
			count = int(entry.get("count", 1))
			raw_stars = entry.get("quality_stars", entry.get("quality", 0))
		elif entry is String and entry != "":
			item_name = entry

		if item_name == "":
			continue
		var item_res := _g.create_any_item_by_name(item_name) as ItemData
		if item_res == null:
			continue

		var stack := InventoryStack.new()
		stack.item = item_res
		stack.count = count
		if "quality_stars" in stack:
			stack.quality_stars = 0 if not item_supports_quality(item_res) else normalize_quality_stars(raw_stars, _g.MIN_QUALITY_STARS)
		out[i] = stack
	return out

func _array_for_container(container_type: String) -> Array:
	match container_type:
		"inventory", "brewing_inv":
			return _g.player_inventory
		"hotbar":
			return _g.hotbar_slots
		"crafting":
			return _g.crafting_slots
		"brewing":
			return _g.brewing_slots
		_:
			return []

func _clear_equipped_if_hotbar_slot(slot_idx: int) -> void:
	if _g.equipped_slot_index == slot_idx and _g.hotbar_slots[slot_idx] == null:
		_g.equipped_item = null
		_g.equipped_slot_index = -1

func _sync_equipped_after_hotbar_change(slot_idx: int) -> void:
	if _g.equipped_slot_index != slot_idx:
		return
	if slot_idx < 0 or slot_idx >= _g.hotbar_slots.size():
		_g.equipped_item = null
		_g.equipped_slot_index = -1
		return
	var stack := _g.hotbar_slots[slot_idx] as InventoryStack
	if stack == null or stack.item == null or stack.item != _g.equipped_item:
		_g.equipped_item = null
		_g.equipped_slot_index = -1

func _take_one_from_slot(src: Array, source_index: int, source_type: String) -> InventoryStack:
	if source_index < 0 or source_index >= src.size():
		return null
	var source_stack := src[source_index] as InventoryStack
	if source_stack == null or source_stack.item == null or source_stack.count <= 0:
		return null

	var single := InventoryStack.new()
	single.item = source_stack.item
	single.count = 1
	if "quality_stars" in single:
		single.quality_stars = get_stack_quality_stars(source_stack)

	source_stack.count -= 1
	if source_stack.count <= 0:
		src[source_index] = null
		if source_type == "hotbar":
			_clear_equipped_if_hotbar_slot(source_index)
	return single

func _move_stack_into_array(src: Array, source_index: int, dst: Array) -> bool:
	if source_index < 0 or source_index >= src.size() or src[source_index] == null:
		return false

	var source_stack := src[source_index] as InventoryStack
	if source_stack == null:
		var item_res := src[source_index] as ItemData
		if item_res == null:
			return false
		source_stack = InventoryStack.new()
		source_stack.item = item_res
		source_stack.count = 1
		if "quality_stars" in source_stack:
			source_stack.quality_stars = 0 if not item_supports_quality(item_res) else _g.MIN_QUALITY_STARS
		src[source_index] = source_stack

	if source_stack.item == null:
		return false

	var moved_any := false
	for entry in dst:
		var target_stack := entry as InventoryStack
		if target_stack != null and stacks_match_for_merge(target_stack, source_stack):
			var space := target_stack.item.max_stack - target_stack.count
			if space > 0:
				var transfer := mini(space, source_stack.count)
				target_stack.count += transfer
				source_stack.count -= transfer
				moved_any = true
				if source_stack.count <= 0:
					src[source_index] = null
					if src == _g.hotbar_slots:
						_sync_equipped_after_hotbar_change(source_index)
					return true

	var empty_index := dst.find(null)
	if empty_index != -1:
		dst[empty_index] = source_stack
		src[source_index] = null
		if src == _g.hotbar_slots:
			_sync_equipped_after_hotbar_change(source_index)
		return true
	return moved_any

func _item_slug(item: ItemData) -> String:
	if item == null:
		return ""
	if item.item_name != "":
		return item.item_name.to_lower()
	return item.resource_path.get_file().get_basename().to_lower() if item.resource_path != "" else ""
