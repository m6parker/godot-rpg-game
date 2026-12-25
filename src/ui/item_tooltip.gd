extends PanelContainer

@onready var name_label: Label = $MarginContainer/VBoxContainer/NameLabel
@onready var type_label: Label = $MarginContainer/VBoxContainer/TypeLabel

@export var cursor_offset := Vector2(16, 16)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func show_for_item(item: ItemData) -> void:
	if item == null:
		hide_tooltip()
		return
	name_label.text = item.item_name
	type_label.text = item.item_type
	reset_size()
	visible = true
	_update_position()

func hide_tooltip() -> void:
	visible = false

func _process(_delta: float) -> void:
	if visible:
		_update_position()

func _update_position() -> void:
	var mouse_pos := get_global_mouse_position()
	var viewport_size := get_viewport_rect().size
	var target_pos := mouse_pos + cursor_offset

	# keep tooltip inside viewport
	target_pos.x = clamp(target_pos.x, 0.0, max(0.0, viewport_size.x - size.x))
	target_pos.y = clamp(target_pos.y, 0.0, max(0.0, viewport_size.y - size.y))
	global_position = target_pos
