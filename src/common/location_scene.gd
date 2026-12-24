extends Node2D
class_name LocationScene

@export var location_key: String = "World"
@export var sheep_scene: PackedScene

var _has_saved_on_exit: bool = false
var _is_saving_state: bool = false

func _ready() -> void:
	Globals.world = location_key
	Globals.restore_scene_dropped_items.call_deferred(self, location_key)
	_apply_transition_spawn()
	load_location_state()

func _exit_tree() -> void:
	if Globals.is_loading_save or _has_saved_on_exit:
		return
	_has_saved_on_exit = true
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

func _collect_extra_state() -> Dictionary:
	return {}

func _apply_extra_state(_state: Dictionary) -> void:
	pass

func _collect_saved_animals() -> Array:
	var saved_animals := []
	for node in get_tree().get_nodes_in_group("spawned_animal"):
		if is_instance_valid(node) and node is Node2D and is_ancestor_of(node):
			saved_animals.append({
				"type": str(node.get_meta("animal_type", "sheep")),
				"x": (node as Node2D).global_position.x,
				"y": (node as Node2D).global_position.y
			})
	return saved_animals

func _restore_saved_animals(state: Dictionary) -> void:
	for existing in get_tree().get_nodes_in_group("spawned_animal"):
		if is_instance_valid(existing) and is_ancestor_of(existing):
			existing.queue_free()

	var saved_animals: Array = state.get("animals", [])
	var npc_parent := get_node_or_null("NPCs")
	if npc_parent == null:
		npc_parent = self

	var player_node := find_child("player", true, false) as Node2D
	var restore_z := player_node.z_index if player_node != null else 0

	for entry in saved_animals:
		if not (entry is Dictionary):
			continue
		var animal_type := str(entry.get("type", "sheep"))
		var scene := _get_animal_scene(animal_type)
		if scene == null:
			push_warning("LocationScene: no scene mapped for animal_type '" + animal_type + "' in " + location_key)
			continue
		var animal := scene.instantiate() as Node2D
		if animal == null:
			continue
		var pos := Vector2(float(entry.get("x", 0.0)), float(entry.get("y", 0.0)))
		animal.add_to_group("spawned_animal")
		animal.set_meta("animal_type", animal_type)
		npc_parent.add_child(animal)
		animal.global_position = pos
		animal.z_index = restore_z
		if "starting_position" in animal:
			animal.set("starting_position", pos)
		if "target_position" in animal:
			animal.set("target_position", pos)

func _get_animal_scene(animal_type: String) -> PackedScene:
	match animal_type:
		"sheep":
			return sheep_scene
		_:
			return null

func save_location_state(force_animals: bool = false) -> void:
	if _is_saving_state:
		return
	if _has_saved_on_exit and not force_animals:
		return
	_is_saving_state = true

	Globals.capture_scene_dropped_items(self, location_key)

	var existing: Dictionary = {}
	if Globals.world_states.has(location_key) and Globals.world_states[location_key] is Dictionary:
		existing = Globals.world_states[location_key]

	var merged: Dictionary = existing.duplicate(true)
	var extra := _collect_extra_state()
	for k in extra.keys():
		merged[k] = extra[k]

	var collected_animals := _collect_saved_animals()
	if force_animals or is_inside_tree():
		merged["animals"] = collected_animals
	elif not merged.has("animals"):
		merged["animals"] = []

	if not merged.has("dropped_items") or not (merged["dropped_items"] is Array):
		merged["dropped_items"] = []
	if not merged.has("collected_ids") or not (merged["collected_ids"] is Array):
		merged["collected_ids"] = []

	Globals.world_states[location_key] = merged
	_is_saving_state = false

func load_location_state() -> void:
	if not Globals.world_states.has(location_key) or not (Globals.world_states[location_key] is Dictionary):
		return
	var state: Dictionary = Globals.world_states[location_key]
	_apply_extra_state(state)
	_restore_saved_animals(state)

# Backwards-compatible hook for door.gd and Globals.save_game()
func save_world_state() -> void:
	var is_explicit_save := is_inside_tree() and not _has_saved_on_exit
	save_location_state(is_explicit_save)
