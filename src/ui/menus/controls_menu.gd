extends Control

@export var tooltip: PanelContainer
signal back_pressed

const KEY_DESCRIPTIONS: Dictionary = {
	"e": "interact / use equipped item",
	"tab": "open notebook",
	"w": "move up",
	"a": "move left",
	"s": "move down",
	"d": "move right",
	"esc": "pause",
	"shift": "(+click) move item",
}

var _active_key_label: Label = null

func _ready() -> void:
	# Ensure the controls menu and tooltip still update if the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	var resolved_tooltip := _resolve_tooltip_node()
	if resolved_tooltip != null:
		resolved_tooltip.process_mode = Node.PROCESS_MODE_ALWAYS

	for node in find_children("*", "Label", true, false):
		var label := node as Label
		var key_text := label.text.strip_edges().to_lower()
		if KEY_DESCRIPTIONS.has(key_text):
			label.mouse_filter = Control.MOUSE_FILTER_STOP

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		_clear_tooltip()
		return

	var hit_label := _find_hovered_key_label()
	if hit_label == _active_key_label:
		return

	_active_key_label = hit_label
	if hit_label != null:
		var key_key := hit_label.text.strip_edges().to_lower()
		var title := hit_label.text.strip_edges().to_upper()
		var desc: String = KEY_DESCRIPTIONS.get(key_key, "")
		_show_tooltip(title, desc)
	else:
		_clear_tooltip()

func _find_hovered_key_label() -> Label:
	var mouse_pos := get_global_mouse_position()
	for node in find_children("*", "Label", true, false):
		var label := node as Label
		if not label.is_visible_in_tree():
			continue
		var key_text := label.text.strip_edges().to_lower()
		if KEY_DESCRIPTIONS.has(key_text) and label.get_global_rect().has_point(mouse_pos):
			return label
	return null

func _resolve_tooltip_node() -> Node:
	if tooltip != null and is_instance_valid(tooltip):
		return tooltip
	if has_node("/root/TooltipManager"):
		return get_node("/root/TooltipManager")
	var grouped := get_tree().get_first_node_in_group("item_tooltip")
	return grouped

func _show_tooltip(title: String, description: String) -> void:
	var target := _resolve_tooltip_node()
	if target == null:
		return
	if target is CanvasItem:
		(target as CanvasItem).move_to_front()
	if target.has_method("show_text"):
		target.call("show_text", title, description)
	elif target.has_method("show_tooltip"):
		target.call("show_tooltip", title, description)

func _clear_tooltip() -> void:
	var target := _resolve_tooltip_node()
	if target == null:
		return
	if target.has_method("hide_tooltip"):
		target.call("hide_tooltip")

func _exit_tree() -> void:
	_active_key_label = null
	_clear_tooltip()

func _on_back_button_pressed() -> void:
	_active_key_label = null
	_clear_tooltip()
	back_pressed.emit()

	
