extends CharacterBody2D

@export var move_speed: float = 150.0
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var ui: CanvasLayer = $CanvasLayer


func _ready() -> void:
	$CollectionArea.area_entered.connect(_on_item_collected)
	#Globals.skill_updated.connect(_on_skill_updated)
	Globals.skill_increased.connect(_on_skill_increased)


func _physics_process(_delta: float) -> void:
	# ask ui manager is ui is blicking anything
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
		ui.show_notification("+" + str(picked_count) + " " + data.item_name) # "+ item_type" for + Farming skill
		
		#Globals.increase_skill(data.item_type)
		#ui.update_skills_notebook()

#
#func _on_skill_updated(skill_type: String, amount: int) -> void:
	#ui.show_notification("+" + str(amount) + " " + skill_type.capitalize())
	
func _on_skill_increased(skill_type: String, amount: int) -> void:
	ui.show_notification("+" + str(amount) + " " + skill_type.capitalize())
