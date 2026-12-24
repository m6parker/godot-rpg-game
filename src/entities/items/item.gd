@tool
extends Area2D

@export var item_key_name: String = "acorn":
	set(new_name):
		item_key_name = new_name
		if Engine.is_editor_hint():
			_update_sprite_preview()

var runtime_data: ItemData
var stack_override: InventoryStack = null
var can_pickup: bool = true
var drop_id: String = ""

func _ready() -> void:
	if not Engine.is_editor_hint():
		if stack_override != null and stack_override.item != null:
			runtime_data = stack_override.item
			if runtime_data.item_name != "":
				item_key_name = runtime_data.item_name
		else:
			_fetch_item_from_database()

		if runtime_data:
			$Sprite2D.texture = runtime_data.item_texture
		else:
			print("worldItem '" + item_key_name + "' failed to pull from ItemDatabase!")


func setup_from_stack(stack: InventoryStack, delay_pickup: float = 0.5, custom_drop_id: String = "") -> void:
	if stack == null or stack.item == null:
		return
	if custom_drop_id != "":
		drop_id = custom_drop_id
	elif drop_id == "":
		drop_id = str(Time.get_ticks_usec()) + "_" + str(randi())

	stack_override = stack
	runtime_data = stack.item
	if runtime_data.item_name != "":
		item_key_name = runtime_data.item_name
	if has_node("Sprite2D"):
		$Sprite2D.texture = runtime_data.item_texture
	if delay_pickup > 0.0:
		can_pickup = false
		await get_tree().create_timer(delay_pickup).timeout
		if not is_inside_tree():
			return
		can_pickup = true


# called by the player's CollectionArea
func get_item_data() -> ItemData:
	return runtime_data


func get_stack_data() -> InventoryStack:
	if stack_override != null:
		return stack_override
	if runtime_data == null:
		return null
	var fallback := InventoryStack.new()
	fallback.item = runtime_data
	fallback.count = 1
	return fallback


func collect() -> void:
	# todo: sound or particle effect here later
	queue_free()


func _fetch_item_from_database() -> void:
	for key in ItemDatabase.items.keys():
		if key.to_lower() == item_key_name.to_lower().strip_edges():
			runtime_data = ItemDatabase.items[key]
			break


func _update_sprite_preview() -> void:
	var sprite = get_node_or_null("Sprite2D")
	if sprite == null:
		return
		
	# todo - eventually separate the items by categories for organization
	var expected_path = "res://assets/items/" + item_key_name.to_lower().strip_edges() + ".png"
	if ResourceLoader.exists(expected_path):
		sprite.texture = load(expected_path)
	else:
		# default to the acorn image if something goes wrong and the image cannot be found
		if ResourceLoader.exists("res://assets/items/acorn.png"):
			sprite.texture = load("res://assets/items/acorn.png")
