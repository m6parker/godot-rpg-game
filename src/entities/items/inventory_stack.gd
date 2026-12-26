extends Resource
class_name InventoryStack

@export var item: ItemData
@export var count: int = 1
var quality_stars: int = 1

func is_same_item(other: InventoryStack) -> bool:
	if item == null or other == null or other.item == null:
		return false
	return item.item_name == other.item.item_name


func get_quality_stars() -> int:
	return clampi(quality_stars, 0, 5)

func can_stack_with(other: InventoryStack) -> bool:
	if other == null or item == null or other.item == null:
		return false
	if item.item_name != other.item.item_name:
		return false
	if item.max_stack <= 1 or other.item.max_stack <= 1:
		return false
	return get_quality_stars() == other.get_quality_stars()
