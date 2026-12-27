extends CanvasLayer

const ITEM_UI_SCENE = preload("res://src/ui/shop_item.tscn")
@onready var list_container: VBoxContainer = $Panel/ScrollContainer/VBoxContainer
var active_categories: Array = ["brewing", "foraging"]


func _ready() -> void:
	load_shop_items()

func set_categories(categories: Array) -> void:
	active_categories = categories
	load_shop_items()

func set_category(category: String) -> void:
	set_categories([category])

func load_shop_items() -> void:
	if ITEM_UI_SCENE == null:
		push_error("item ui error")
		return
	for child in list_container.get_children():
		child.queue_free()
	var filtered: Dictionary = DataDB.get_items_in_categories(active_categories)
	for item_data in filtered.values():
		create_item_element(item_data)
		

func create_item_element(item_data: ItemData) -> void:
	var item_element = ITEM_UI_SCENE.instantiate()
	list_container.add_child(item_element)

	if item_element.has_method("setup"):
		item_element.setup(item_data)

	var ui_manager := _get_ui_manager()
	if ui_manager != null:
		if item_element.has_signal("buy") and not item_element.buy.is_connected(ui_manager._on_shop_item_buy):
			item_element.buy.connect(ui_manager._on_shop_item_buy)
		if item_element.has_signal("purchase_failed") and not item_element.purchase_failed.is_connected(ui_manager._on_shop_item_purchase_failed):
			item_element.purchase_failed.connect(ui_manager._on_shop_item_purchase_failed)


func _get_ui_manager() -> CanvasLayer:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_node("CanvasLayer"):
		return player.get_node("CanvasLayer") as CanvasLayer
	return null
