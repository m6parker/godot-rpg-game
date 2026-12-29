extends Control

signal respawn_requested
signal main_menu_requested

@export var main_menu_scene_path: String = "res://src/ui/menus/main_menu.tscn"

@onready var respawn_button: TextureButton = $main_buttons/VBoxContainer/respawn_button
@onready var main_menu_button: TextureButton = $main_buttons/VBoxContainer/main_menu_button
@onready var quit_button: TextureButton = $main_buttons/VBoxContainer/quit_button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	if respawn_button != null:
		respawn_button.pressed.connect(_on_respawn_pressed)
	if main_menu_button != null:
		main_menu_button.pressed.connect(_on_main_menu_pressed)
	if quit_button != null:
		quit_button.pressed.connect(_on_quit_pressed)


func show_screen() -> void:
	visible = true
	if respawn_button != null:
		respawn_button.grab_focus()


func _unpause_and_hide() -> void:
	visible = false
	Globals.game_paused = false
	get_tree().paused = false


func _on_respawn_pressed() -> void:
	_unpause_and_hide()
	Globals.set_health(int(Globals.playerStats.get("max_health", 100)))

	if respawn_requested.get_connections().size() > 0:
		respawn_requested.emit()
		return

	var world_path := "res://src/worlds/forest/" + Globals.world + ".tscn"
	if ResourceLoader.exists(world_path):
		get_tree().change_scene_to_file(world_path)
	else:
		get_tree().reload_current_scene()


func _on_main_menu_pressed() -> void:
	_unpause_and_hide()
	Globals.set_health(int(Globals.playerStats.get("max_health", 100)))

	if main_menu_requested.get_connections().size() > 0:
		main_menu_requested.emit()
		return

	if ResourceLoader.exists(main_menu_scene_path):
		get_tree().change_scene_to_file(main_menu_scene_path)


func _on_quit_pressed() -> void:
	get_tree().paused = false
	get_tree().quit()
