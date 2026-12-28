extends Control
class_name BarnyardEntry

signal selected(entry: BarnyardEntry)

@export var item_data: ItemData:
	set(value):
		item_data = value
		_sync_visuals()

@export var thumbnail: Texture2D:
	set(value):
		thumbnail = value
		_sync_visuals()

@onready var icon: TextureRect = $Icon
@onready var selection_border: TextureRect = $SelectionBorder
@onready var price_label: Label = $price_label

var is_selected: bool = false:
	set(value):
		is_selected = value
		_update_highlight()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	_sync_visuals()
	_update_highlight()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		selected.emit(self)
		accept_event()

func get_preview_texture() -> Texture2D:
	if thumbnail != null:
		return thumbnail
	if item_data != null:
		return item_data.item_texture
	return null

func get_display_name() -> String:
	if item_data != null and item_data.item_name != "":
		return item_data.item_name
	return name

func get_display_description() -> String:
	if item_data != null and item_data.description != "":
		return item_data.description
	return name
	
func get_display_price() -> String:
	if item_data != null and str(item_data.price) != "":
		return str(item_data.price) + " gold"
	return name

func _sync_visuals() -> void:
	if icon == null:
		return
	icon.texture = get_preview_texture()
	price_label.text = get_display_price()

func _update_highlight() -> void:
	if selection_border != null:
		selection_border.visible = is_selected
