extends CharacterBody2D

@export var move_speed: float = 150.0
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var ui: CanvasLayer = $hud

@onready var hand_anchor: Marker2D = $HandAnchor
@onready var held_tool_sprite: Sprite2D = $HandAnchor/HeldToolSprite

var _last_equipped_item: ItemData = null
var _swing_tween: Tween = null
var _facing_left: bool = true
var _walk_swing_time: float = 0.0
@export var tool_grip_offset: Vector2 = Vector2(4.0, -5.0)



func _ready() -> void:
	$CollectionArea.area_entered.connect(_on_item_collected)
	Globals.skill_increased.connect(_on_skill_increased)
	Globals.player_died.connect(_on_player_died)
	_ensure_tool_behind_sprite()
	if held_tool_sprite:
		held_tool_sprite.visible = false
		held_tool_sprite.scale = Vector2(0.5, 0.5)
	if hand_anchor and animated_sprite:
		hand_anchor.position.y = min(hand_anchor.position.y, animated_sprite.position.y - 4.0)

func _process(_delta: float) -> void:
	_sync_held_tool()
	_update_hand_facing(_delta)

func _on_player_died() -> void:
	print("you died!")

func _ensure_tool_behind_sprite() -> void:
	if hand_anchor == null or animated_sprite == null:
		return
	var target_idx := maxi(0, animated_sprite.get_index() - 1)
	if hand_anchor.get_index() != target_idx:
		move_child(hand_anchor, target_idx)
		
func _update_hand_facing(delta: float) -> void:
	_ensure_tool_behind_sprite()
	if hand_anchor == null or held_tool_sprite == null or not held_tool_sprite.visible:
		return

	_facing_left = velocity.x < 0.0 if abs(velocity.x) > 1.0 else animated_sprite.flip_h

	hand_anchor.scale.x = 1.0 if _facing_left else -1.0
	held_tool_sprite.scale = Vector2(0.5, 0.5)
	held_tool_sprite.flip_h = false

	held_tool_sprite.offset = Vector2.ZERO
	held_tool_sprite.position = -tool_grip_offset

	if _swing_tween != null and _swing_tween.is_running():
		return

	if velocity.length() > 1.0:
		_walk_swing_time += delta * 10.0
		var t := (sin(_walk_swing_time) + 1.0) * 0.5
		hand_anchor.rotation = deg_to_rad(55.0 * t)
	else:
		_walk_swing_time = 0.0
		hand_anchor.rotation = lerpf(hand_anchor.rotation, 0.0, clampf(delta * 15.0, 0.0, 1.0))

func play_tool_swing(face_dir: Vector2 = Vector2.ZERO) -> void:
	if hand_anchor == null or held_tool_sprite == null:
		return

	if abs(face_dir.x) > 0.01:
		_facing_left = face_dir.x < 0.0
		if animated_sprite != null:
			animated_sprite.flip_h = _facing_left
		hand_anchor.scale.x = 1.0 if _facing_left else -1.0

	if not held_tool_sprite.visible or held_tool_sprite.texture == null:
		return

	if _swing_tween != null and _swing_tween.is_running():
		_swing_tween.kill()

	held_tool_sprite.scale = Vector2(0.5, 0.5)
	held_tool_sprite.flip_h = false
	held_tool_sprite.offset = Vector2.ZERO
	held_tool_sprite.position = -tool_grip_offset

	hand_anchor.rotation = deg_to_rad(-35.0)
	_swing_tween = create_tween()
	_swing_tween.tween_property(hand_anchor, "rotation", deg_to_rad(45.0), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_swing_tween.tween_property(hand_anchor, "rotation", 0.0, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
func _get_equipped_item_data() -> ItemData:
	var equipped: Variant = Globals.get_equipped_item()
	if equipped is InventoryStack:
		return (equipped as InventoryStack).item
	return equipped as ItemData


func _sync_held_tool() -> void:
	if held_tool_sprite == null:
		return

	var menu_blocking: bool = Globals.game_paused or get_tree().paused or (ui != null and ui.is_any_menu_open())
	var equipped: ItemData = _get_equipped_item_data()

	if equipped != _last_equipped_item:
		_last_equipped_item = equipped
		held_tool_sprite.texture = equipped.item_texture if equipped != null else null

	held_tool_sprite.visible = not menu_blocking and held_tool_sprite.texture != null



func _physics_process(_delta: float) -> void:
	if ui.is_any_menu_open():
		velocity = Vector2.ZERO
		animated_sprite.play("idle")
		move_and_slide()
		return

	var input_direction := Input.get_vector("left", "right", "up", "down")
	velocity = input_direction * move_speed

	if input_direction.length() > 0:
		animated_sprite.play("run")
		animated_sprite.flip_h = input_direction.x < 0
	else:
		animated_sprite.play("idle")

	move_and_slide()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		ui.toggle_pause_menu()

	if event.is_action_pressed("notebook"):
		ui.toggle_notebook()

	if event.is_action_pressed("inventory"):
		ui.toggle_inventory()

	if event.is_action_pressed("skill_tree"):
		ui.toggle_skill_tree()

	if event.is_action_pressed("interact"):
		if Globals.can_craft:
			ui.toggle_craft_station()
		elif Globals.can_brew:
			ui.toggle_brew_station()
	
	if not (event is InputEventMouseButton):
		return
	if not event.pressed:
		return

	if Globals.get(&"crafting_open") or Globals.get(&"brewing_open"):
		return


func _on_item_collected(area: Area2D) -> void:
	if not area.has_method("get_item_data"):
		return
	if "can_pickup" in area and not area.can_pickup:
		return

	var stack: InventoryStack = area.get_stack_data() if area.has_method("get_stack_data") else null
	var data: ItemData = area.get_item_data()
	var added := false
	var picked_count := 1

	if stack != null and stack.item != null:
		picked_count = stack.count
		if Globals.has_method("add_stack"):
			added = Globals.add_stack(stack)
		else:
			added = Globals.add_item(stack.item, stack.count)
	elif data != null:
		added = Globals.add_item(data)

	if added and data != null:
		print("picking up item!")
		if "drop_id" in area and area.drop_id != "":
			Globals.mark_world_item_collected(area.drop_id)
		area.collect()

		Globals.inventory_updated.emit()
		ui.show_notification("+" + str(picked_count) + " " + data.item_name)


func _on_skill_increased(skill_type: String, amount: int) -> void:
	ui.show_notification("+" + str(amount) + " " + skill_type.capitalize())
