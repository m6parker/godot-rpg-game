extends Area2D

@export_file("*.tscn") var target_scene: String
@export var target_spawn_marker: String
@export var target_world_key: String = ""

var can_interact: bool = false

# only open door for player
func _on_body_entered(body: Node2D) -> void:
	if body.name == "player" or body.is_in_group("player"):
		can_interact = true


func _on_body_exited(body: Node2D) -> void:
	if body.name == "player" or body.is_in_group("player"):
		can_interact = false


func _unhandled_input(event: InputEvent) -> void:
	if can_interact and event.is_action_pressed("interact"):
		for body in get_overlapping_bodies():
			if body.name == "player" or body.is_in_group("player"):
				can_interact = false

				var current_scene := get_tree().current_scene
				if current_scene != null and current_scene.has_method("save_world_state"):
					current_scene.save_world_state()

				if target_world_key != "":
					Globals.world = target_world_key

				Globals.target_transition_marker = target_spawn_marker
				get_tree().call_deferred("change_scene_to_file", target_scene)
				break
