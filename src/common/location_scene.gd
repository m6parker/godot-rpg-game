extends Node2D
class_name LocationScene

@export var location_key: String = "World"

func _ready() -> void:
	Globals.world = location_key
	Globals.restore_scene_dropped_items.call_deferred(self, location_key)
	_apply_transition_spawn()
	load_location_state()

func _exit_tree() -> void:
	save_location_state()

func _apply_transition_spawn() -> void:
	if Globals.target_transition_marker == "":
		return
	var player_node := find_child("player", true, false) as Node2D
	if player_node == null:
		player_node = get_tree().get_first_node_in_group("player") as Node2D
	var marker := find_child(Globals.target_transition_marker, true, false) as Node2D
	if player_node != null and marker != null:
		player_node.global_position = marker.global_position
	else:
		push_warning("LocationScene: missing player or spawn marker '" + Globals.target_transition_marker + "' in " + location_key)
	Globals.target_transition_marker = ""

# Override in subclasses (e.g. world.gd) to return {"cells": ..., "tilled_soil": ...}
func _collect_extra_state() -> Dictionary:
	return {}

# Override in subclasses to apply extra state on load
func _apply_extra_state(_state: Dictionary) -> void:
	pass

func save_location_state() -> void:
	Globals.capture_scene_dropped_items(self, location_key)

	var existing: Dictionary = {}
	if Globals.world_states.has(location_key) and Globals.world_states[location_key] is Dictionary:
		existing = Globals.world_states[location_key]

	var merged: Dictionary = existing.duplicate(true)
	var extra := _collect_extra_state()
	for k in extra.keys():
		merged[k] = extra[k]

	if not merged.has("dropped_items") or not (merged["dropped_items"] is Array):
		merged["dropped_items"] = []
	if not merged.has("collected_ids") or not (merged["collected_ids"] is Array):
		merged["collected_ids"] = []

	Globals.world_states[location_key] = merged

func load_location_state() -> void:
	if not Globals.world_states.has(location_key) or not (Globals.world_states[location_key] is Dictionary):
		return
	_apply_extra_state(Globals.world_states[location_key])

# Backwards-compatible hook for door.gd and Globals.save_game()
func save_world_state() -> void:
	save_location_state()
