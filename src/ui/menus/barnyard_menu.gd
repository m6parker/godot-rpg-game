extends CanvasLayer

signal buy(item: ItemData)
signal purchase_failed(reason: String)

@onready var list_container: GridContainer = $TextureRect/ScrollContainer/VBoxContainer
@onready var photo: TextureRect = $TextureRect/background2/photo_container as TextureRect
@onready var animal_type: Label = $TextureRect/animal_type_label
@onready var animal_desc: Label = $TextureRect/animal_desc_label
@onready var buy_button: BaseButton = get_node_or_null("TextureRect/buy_button") as BaseButton

const ENTRY_SCENE := preload("res://src/ui/barnyard_entry.tscn")

var selected_entry: BarnyardEntry = null

func _ready() -> void:
	if buy_button != null and not buy_button.pressed.is_connected(_on_buy_button_pressed):
		buy_button.pressed.connect(_on_buy_button_pressed)

	_wire_entries()

	if _get_entry_count() == 0:
		_populate_from_datadb()
		_wire_entries()

	var first := _get_first_entry()
	if first != null:
		_select_entry(first)
	else:
		_clear_preview()

func _get_entry_count() -> int:
	var count := 0
	for child in list_container.get_children():
		if child is BarnyardEntry:
			count += 1
	return count

func _get_first_entry() -> BarnyardEntry:
	for child in list_container.get_children():
		if child is BarnyardEntry:
			return child as BarnyardEntry
	return null

func _wire_entries() -> void:
	for child in list_container.get_children():
		if child is BarnyardEntry:
			var entry := child as BarnyardEntry
			if not entry.selected.is_connected(_select_entry):
				entry.selected.connect(_select_entry)

func _populate_from_datadb() -> void:
	var farm_items: Dictionary = DataDB.get_items_in_category("animals")
	for item_data in farm_items.values():
		if not (item_data is ItemData):
			continue
		var entry := ENTRY_SCENE.instantiate() as BarnyardEntry
		entry.item_data = item_data as ItemData
		list_container.add_child(entry)

func _select_entry(target: BarnyardEntry) -> void:
	selected_entry = target

	for child in list_container.get_children():
		if child is BarnyardEntry:
			var entry := child as BarnyardEntry
			entry.is_selected = (entry == target)

	if photo != null:
		photo.texture = target.get_preview_texture()
		photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	if animal_type != null:
		animal_type.text = target.get_display_name()
	if animal_desc != null:
		if target.has_method("get_display_description"):
			animal_desc.text = target.call("get_display_description")
		elif target.item_data != null:
			animal_desc.text = target.item_data.description
		else:
			animal_desc.text = ""

	_refresh_buy_button()

func _clear_preview() -> void:
	selected_entry = null
	if photo != null:
		photo.texture = null
	if animal_type != null:
		animal_type.text = ""
	if animal_desc != null:
		animal_desc.text = ""
	_refresh_buy_button()

func _refresh_buy_button() -> void:
	if buy_button == null:
		return
	var item := selected_entry.item_data if selected_entry != null else null
	buy_button.disabled = item == null

func _on_buy_button_pressed() -> void:
	if selected_entry == null or selected_entry.item_data == null:
		return

	var current_item: ItemData = selected_entry.item_data
	var price := 0
	if "price" in current_item:
		price = current_item.price

	if not Globals.can_afford(price):
		purchase_failed.emit("broke!")
		print("not enough gold!")
		return

	if not Globals.can_fit_item(current_item, 1):
		purchase_failed.emit("inventory full!")
		print("inventory is full!")
		return

	if not Globals.add_item(current_item):
		purchase_failed.emit("inventory full!")
		print("inventory is full!")
		return

	Globals.deduct_gold(price)
	buy.emit(current_item)
	#print("successfully bought: ", current_item.item_name)
