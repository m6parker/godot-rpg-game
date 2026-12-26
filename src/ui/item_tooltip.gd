extends PanelContainer

@onready var name_label: Label = $MarginContainer/VBoxContainer/NameLabel
@onready var type_label: Label = $MarginContainer/VBoxContainer/TypeLabel
@onready var description_label: Label = $MarginContainer/VBoxContainer/DescriptionLabel
@onready var attributes_label: Label = $MarginContainer/VBoxContainer/AttributesLabel

@export var cursor_offset := Vector2(16, 16)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	type_label.visible = false

func show_for_item(item: ItemData) -> void:
	if item == null:
		hide_tooltip()
		return

	name_label.text = item.item_name
	name_label.visible = item.item_name != ""

	#type_label.text = item.item_type
	#type_label.visible = item.item_type != ""

	description_label.text = item.description
	description_label.visible = item.description != ""

	var attr_text = str(item.quality)
	attributes_label.text = "qualtiy: " + attr_text
	attributes_label.visible = attr_text != ""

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

func show_text(title: String, description: String = "") -> void:
	if name_label != null:
		name_label.visible = false
		#name_label.text = title
		#name_label.visible = title != ""

	if type_label != null:
		type_label.text = description
		type_label.visible = description != ""

	if description_label != null:
		description_label.text = ""
		description_label.visible = false

	if attributes_label != null:
		attributes_label.text = ""
		attributes_label.visible = false

	reset_size()
	visible = true
	_update_position()

func _get_optional_string(item: Resource, prop_names: Array[String]) -> String:
	for prop in prop_names:
		var val = item.get(prop)
		if val != null and str(val) != "":
			return str(val)
	return ""
