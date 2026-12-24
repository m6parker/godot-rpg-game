extends Resource
class_name InventoryStack

@export var item: ItemData
@export var count: int = 1

func is_same_item(other: InventoryStack) -> bool:
	if item == null or other == null or other.item == null:
		return false
	return item.item_name == other.item.item_name

func can_stack_with(other: InventoryStack) -> bool:
	if not is_same_item(other):
		return false
	return item.max_stack > 1 and count < item.max_stack
