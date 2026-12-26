extends Control

@onready var controls_menu: Control = $ControlsMenu
@onready var settings_container: Control = $settings_container
@onready var main_buttons: Control = $main_buttons

func _ready() -> void:
	if controls_menu != null and controls_menu.has_signal("back_pressed"):
		if not controls_menu.back_pressed.is_connected(_on_controls_back_pressed):
			controls_menu.back_pressed.connect(_on_controls_back_pressed)

func _on_save_button_pressed() -> void:
	Globals.save_game()

func _on_settings_button_pressed() -> void:
	#settings_container.visible = true
	controls_menu.visible = true
	main_buttons.visible = false

func _on_quit_button_pressed() -> void:
	get_tree().paused = false
	get_tree().quit()

func _on_controls_back_pressed() -> void:
	_return_to_main_pause_buttons()

func _on_back_button_2_pressed() -> void:
	_return_to_main_pause_buttons()

func _on_resume_button_pressed() -> void:
	_return_to_main_pause_buttons()
	Globals.game_paused = false
	visible = false
	get_tree().paused = false

func _return_to_main_pause_buttons() -> void:
	if settings_container != null:
		settings_container.visible = false
	if controls_menu != null:
		controls_menu.visible = false
	if main_buttons != null:
		main_buttons.visible = true
