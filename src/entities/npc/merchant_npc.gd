extends NPC
class_name MerchantNPC

@export var shop_menu: CanvasLayer
@export var use_dialogue: bool = false
@export var shop_category: String = ""

var shop_categories: Array = []
var _awaiting_shop_after_dialogue: bool = false


func _ready() -> void:
	can_wander = false
	super._ready()

	if shop_menu != null:
		shop_menu.hide()

	if use_dialogue and DialogueManager != null:
		if not DialogueManager.dialogue_finished.is_connected(_on_dialogue_finished):
			DialogueManager.dialogue_finished.connect(_on_dialogue_finished)


func apply_npc_data(id: String) -> void:
	super.apply_npc_data(id)
	var key := DataDB.norm(id)
	if not DataDB.npcs.has(key):
		return
	var data: Dictionary = DataDB.npcs[key]
	use_dialogue = bool(data.get("use_dialogue", use_dialogue))
	if data.has("shop_categories") and data["shop_categories"] is Array:
		shop_categories = data["shop_categories"]


func open_shop_ui() -> void:
	if shop_menu == null:
		return
	if not shop_categories.is_empty() and shop_menu.has_method("set_categories"):
		shop_menu.call("set_categories", shop_categories)
	elif shop_category != "" and shop_menu.has_method("set_category"):
		shop_menu.call("set_category", shop_category)
	shop_menu.show()
	
	
func _can_wander() -> bool:
	if not can_wander:
		return false
	if DialogueManager != null and DialogueManager.is_active:
		return false
	if shop_menu != null and shop_menu.visible:
		return false
	return true


func _unhandled_input(event: InputEvent) -> void:
	if not player_in_range or not event.is_action_pressed("interact"):
		return

	if DialogueManager != null and DialogueManager.is_active:
		DialogueManager.advance_dialogue()
		get_viewport().set_input_as_handled()
		return

	if shop_menu != null and shop_menu.visible:
		return

	_interact()
	get_viewport().set_input_as_handled()


func _interact() -> void:
	if shop_menu == null:
		super._interact()
		return

	if use_dialogue and npc_id != "" and DialogueManager != null:
		var lines = DialogueManager.get_dialogue_by_id(npc_id)
		if lines != null:
			_awaiting_shop_after_dialogue = true
			DialogueManager.start_dialogue(lines)
			return

	open_shop_ui()


func _on_dialogue_finished() -> void:
	if _awaiting_shop_after_dialogue:
		_awaiting_shop_after_dialogue = false
		if player_in_range:
			open_shop_ui()



func _on_player_exited_range(_body: Node2D) -> void:
	_awaiting_shop_after_dialogue = false
	if DialogueManager != null and DialogueManager.is_active:
		DialogueManager.end_dialogue()
	if shop_menu != null and shop_menu.visible:
		shop_menu.hide()
