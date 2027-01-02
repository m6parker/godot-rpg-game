extends CanvasLayer

@onready var notebook: Panel = $notebook/skills_page
@onready var inventory: Panel = $notebook/inventory_page
@onready var skill_tree: Control = $skill_tree
@onready var foraging_count: Label = $notebook/skills_page/SkillsGrid/ForagingPanel/count
@onready var brewing_count: Label = $notebook/skills_page/SkillsGrid/BrewingPanel/count
@onready var farming_count: Label = $notebook/skills_page/SkillsGrid/FarmingPanel/count
@onready var player_name_label: Label = $notebook/inventory_page/player_name
@onready var notification_container: VBoxContainer = $NotificationContainer
@onready var foraging_info: Panel = $notebook/skills_page/foraging_info
@onready var brewing_info: Panel = $notebook/skills_page/brewing_info
@onready var farming_info: Panel = $notebook/skills_page/farming_info
@onready var forestry_info: Panel = $notebook/skills_page/forestry_info
@onready var husbandry_info: Panel = $notebook/skills_page/husbandry_info
@onready var combat_info: Panel = $notebook/skills_page/combat_info

# gold
@onready var gold_label: Label = $notebook/inventory_page/gold/gold_label
@onready var gold_count_label: Label = $notebook/inventory_page/gold/gold_count_label

# body
@onready var brain_slot: TextureRect = $notebook/inventory_page/VBoxContainer/brain_slot
@onready var heart_slot: TextureRect = $notebook/inventory_page/VBoxContainer/heart_slot
@onready var skeletal_slot: TextureRect = $notebook/inventory_page/VBoxContainer/skeletal_slot
@onready var flesh_slot: TextureRect = $notebook/inventory_page/VBoxContainer/flesh_slot
@onready var brain_icon: TextureRect = $notebook/inventory_page/VBoxContainer/brain_slot/brain_icon
@onready var heart_icon: TextureRect = $notebook/inventory_page/VBoxContainer/heart_slot/heart_icon
@onready var skeletal_icon: TextureRect = $notebook/inventory_page/VBoxContainer/skeletal_slot/skeletal_icon
@onready var flesh_icon: TextureRect = $notebook/inventory_page/VBoxContainer/flesh_slot/flesh_icon

# health hearts
@onready var heart1: TextureRect = $health_stats/HBoxContainer/heart1
@onready var heart2: TextureRect = $health_stats/HBoxContainer/heart2
@onready var heart3: TextureRect = $health_stats/HBoxContainer/heart3
const HEART_FULL: Texture2D = preload("res://assets/ui/heart.png")
const HEART_EMPTY: Texture2D = preload("res://assets/ui/heart_empty.png")

@onready var notification_scene: PackedScene = preload("res://src/ui/skill_notification.tscn")
@onready var craft_station_scene: PackedScene = preload("res://src/ui/menus/crafting_menu.tscn")
@onready var brewing_station_scene: PackedScene = preload("res://src/ui/menus/brewing_menu.tscn")
@onready var pause_menu_scene: PackedScene = preload("res://src/ui/menus/pause_menu.tscn")
@onready var death_screen_scene: PackedScene = preload("res://src/ui/menus/death_screen.tscn") # verify path

var craft_instance: Control = null
var brew_instance: Control = null
var pause_instance: Control = null
var death_instance: Control = null
const HOVER_SPRITE_NAME := "hover_sprite"
@export var tooltip: Control

func _ready() -> void:
	_setup_texture_button_hovers(self)
	_setup_hud_tooltips()
	player_name_label.text = Globals.player_name
	Globals.gold_changed.connect(update_gold_ui)
	Globals.skill_updated.connect(update_skills_notebook)
	Globals.health_changed.connect(update_hearts_ui)
	Globals.player_died.connect(show_death_screen)
	update_gold_ui()
	update_skills_notebook()
	update_hearts_ui(
		int(Globals.playerStats.get("health", 0)),
		int(Globals.playerStats.get("max_health", 100))
	)

func _setup_hud_tooltips() -> void:
	# player body
	var body_tooltips := [
		{ "rect": brain_slot, "icon": brain_icon, "title": "brain", "desc": "brain." },
		{ "rect": heart_slot, "icon": heart_icon, "title": "heart", "desc": "heart." },
		{ "rect": skeletal_slot, "icon": skeletal_icon, "title": "skeletal", "desc": "skeletal." },
		{ "rect": flesh_slot, "icon": flesh_icon, "title": "flesh", "desc": "flesh." },
	]

	for entry in body_tooltips:
		var rect := entry["rect"] as TextureRect
		var icon_rect := entry["icon"] as Control
		if icon_rect != null:
			icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bind_rect_tooltip(rect, entry["title"], entry["desc"])

	# updated dynamically in update_hearts_ui
	for h in [heart1, heart2, heart3]:
		_bind_rect_tooltip(h, "health", "")


func _bind_rect_tooltip(rect: TextureRect, title: String, desc: String) -> void:
	if rect == null:
		return
	rect.mouse_filter = Control.MOUSE_FILTER_STOP
	if not rect.mouse_entered.is_connected(_on_hud_rect_mouse_entered):
		rect.mouse_entered.connect(_on_hud_rect_mouse_entered.bind(rect, title, desc))
	if not rect.mouse_exited.is_connected(_on_hud_rect_mouse_exited):
		rect.mouse_exited.connect(_on_hud_rect_mouse_exited)


func _on_hud_rect_mouse_entered(rect: TextureRect, title: String, desc: String) -> void:
	if tooltip == null:
		return
	var final_desc := desc
	if rect == heart1 or rect == heart2 or rect == heart3:
		var hp := int(Globals.playerStats.get("health", 0))
		var max_hp := int(Globals.playerStats.get("max_health", 100))
		final_desc = "%d / %d HP" % [hp, max_hp]
	if tooltip.has_method("show_text"):
		tooltip.call("show_text", title, final_desc)


func _on_hud_rect_mouse_exited() -> void:
	if tooltip != null and tooltip.has_method("hide_tooltip"):
		tooltip.call("hide_tooltip")

func _setup_texture_button_hovers(root: Node) -> void:
	for child in root.get_children():
		if child is TextureButton:
			var hover_node := child.get_node_or_null(HOVER_SPRITE_NAME) as CanvasItem
			if hover_node != null:
				hover_node.visible = false
				var btn := child as TextureButton
				btn.mouse_entered.connect(_set_hover_visible.bind(hover_node, true))
				btn.mouse_exited.connect(_set_hover_visible.bind(hover_node, false))
				# Optional: also show on keyboard/controller focus
				btn.focus_entered.connect(_set_hover_visible.bind(hover_node, true))
				btn.focus_exited.connect(_set_hover_visible.bind(hover_node, false))
		_setup_texture_button_hovers(child)


func _set_hover_visible(hover_node: CanvasItem, is_visible: bool) -> void:
	if is_instance_valid(hover_node):
		hover_node.visible = is_visible
		
func update_hearts_ui(current_health: int, max_health: int) -> void:
	var hearts := [heart1, heart2, heart3]
	var heart_count := hearts.size()
	if max_health <= 0 or current_health <= 0:
		for h in hearts:
			h.texture = HEART_EMPTY
		return

	# 100% = 3, 67 = 3, 66 = 2, 34 = 2, 33 = 1
	var filled_hearts := clampi(
		ceili((float(current_health) / float(max_health)) * heart_count),
		0,
		heart_count
	)

	for i in range(heart_count):
		hearts[i].texture = HEART_FULL if i < filled_hearts else HEART_EMPTY


# check if movement should be blocked
func is_any_menu_open() -> bool:
	var craft_open := craft_instance != null and craft_instance.visible
	var brew_open := brew_instance != null and brew_instance.visible
	var pause_open := pause_instance != null and pause_instance.visible
	var death_open := death_instance != null and death_instance.visible
	return notebook.visible or inventory.visible or craft_open or brew_open or pause_open or death_open


func update_gold_ui(new_amount: int = -1) -> void:
	var current_gold := new_amount if new_amount != -1 else int(Globals.playerStats.get("gold", 0))
	gold_count_label.text = str(current_gold)


func show_notification(text: String) -> void:
	var instance := notification_scene.instantiate()
	instance.get_node("Panel/description").text = text
	notification_container.add_child(instance)


func update_skills_notebook() -> void:
	foraging_count.text = str(Globals.playerSkills["FORAGING"])
	brewing_count.text = str(Globals.playerSkills["BREWING"])
	farming_count.text = str(Globals.playerSkills["FARMING"])


# ---------------- ui toggling ------------------------------

func show_death_screen() -> void:
	if death_instance == null:
		death_instance = death_screen_scene.instantiate() as Control
		add_child(death_instance)
		if death_instance.has_signal("respawn_requested") and not death_instance.respawn_requested.is_connected(_on_death_respawn_requested):
			death_instance.respawn_requested.connect(_on_death_respawn_requested)
		if death_instance.has_signal("main_menu_requested") and not death_instance.main_menu_requested.is_connected(_on_death_main_menu_requested):
			death_instance.main_menu_requested.connect(_on_death_main_menu_requested)

	_close_stations()
	notebook.visible = false
	inventory.visible = false
	skill_tree.visible = false

	Globals.game_paused = true
	get_tree().paused = true
	if death_instance.has_method("show_screen"):
		death_instance.show_screen()
	else:
		death_instance.visible = true


func _on_death_respawn_requested() -> void:
	var world_path := "res://src/worlds/forest/" + Globals.world + ".tscn"
	if ResourceLoader.exists(world_path):
		get_tree().change_scene_to_file(world_path)
	else:
		get_tree().reload_current_scene()

func _on_death_main_menu_requested() -> void:
	var menu_path: String = "res://src/ui/menus/main_menu.tscn"
	if death_instance != null and "main_menu_scene_path" in death_instance:
		menu_path = str(death_instance.get("main_menu_scene_path"))
	if ResourceLoader.exists(menu_path):
		get_tree().change_scene_to_file(menu_path)


func set_pause_menu(paused: bool) -> void:
	if pause_instance == null:
		pause_instance = pause_menu_scene.instantiate()
		add_child(pause_instance)
	Globals.game_paused = paused
	get_tree().paused = paused
	pause_instance.visible = paused
	if not paused and pause_instance.has_node("settings_container") and pause_instance.has_node("main_buttons"):
		pause_instance.get_node("settings_container").visible = false
		pause_instance.get_node("main_buttons").visible = true


func toggle_pause_menu() -> void:
	var next_paused := not (Globals.game_paused and pause_instance != null and pause_instance.visible)
	set_pause_menu(next_paused)


func toggle_notebook() -> void:
	if not notebook.visible:
		inventory.visible = false
		_close_stations()
		notebook.visible = true
	else:
		notebook.visible = false


func toggle_inventory() -> void:
	if not inventory.visible:
		notebook.visible = false
		inventory.visible = true
	else:
		inventory.visible = false
		_close_stations()


func toggle_skill_tree() -> void:
	if not skill_tree.visible:
		skill_tree.visible = true
	else:
		skill_tree.visible = false
	_close_stations()


func _close_stations() -> void:
	if craft_instance:
		craft_instance.hide()
		Globals.crafting_open = false
	if brew_instance:
		brew_instance.hide()
		Globals.brewing_open = false


func _toggle_station_instance(instance: Control, scene: PackedScene) -> Control:
	if instance == null:
		instance = scene.instantiate()
		add_child(instance)
		instance.visible = true
	else:
		instance.visible = !instance.visible
	return instance


func toggle_craft_station() -> void:
	craft_instance = _toggle_station_instance(craft_instance, craft_station_scene)
	Globals.crafting_open = craft_instance.visible
	inventory.visible = craft_instance.visible

	if Globals.crafting_open and brew_instance:
		brew_instance.hide()
		Globals.brewing_open = false


func toggle_brew_station() -> void:
	brew_instance = _toggle_station_instance(brew_instance, brewing_station_scene)
	Globals.brewing_open = brew_instance.visible
	inventory.visible = false

	if Globals.brewing_open:
		if craft_instance:
			craft_instance.hide()
			Globals.crafting_open = false

		if brew_instance.has_method("update_brewing_inventory_ui"):
			brew_instance.update_brewing_inventory_ui()


func _on_back_button_pressed() -> void:
	toggle_inventory()


func _on_next_button_pressed() -> void:
	toggle_notebook()


func _on_foraging_skill_button_pressed() -> void:
	hide_all_info_panels()
	foraging_info.visible = true


func _on_brewing_skill_button_pressed() -> void:
	hide_all_info_panels()
	brewing_info.visible = true


func _on_farming_skill_button_pressed() -> void:
	hide_all_info_panels()
	farming_info.visible = true


func _on_shop_item_buy(item: ItemData) -> void:
	var label := item.item_name if item != null and item.item_name != "" else "item"
	show_notification("+1 " + label)


func _on_shop_item_purchase_failed(reason: String) -> void:
	show_notification(reason)


func _on_forestry_skill_button_pressed() -> void:
	hide_all_info_panels()
	forestry_info.visible = true

func _on_husbandry_skill_button_pressed() -> void:
	hide_all_info_panels()
	husbandry_info.visible = true

func _on_combat_skill_button_pressed() -> void:
	hide_all_info_panels()
	combat_info.visible = true
	
func hide_all_info_panels() -> void:
	farming_info.visible = false
	foraging_info.visible = false
	brewing_info.visible = false
	forestry_info.visible = false
	husbandry_info.visible = false
	combat_info.visible = false
