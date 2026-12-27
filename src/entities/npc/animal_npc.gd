extends NPC
class_name AnimalNPC

@export var animal_id: String = "sheep"
@export var reaction_text: String = ""
@export var reaction_anim: String = ""
@export var reaction_duration: float = 0.8
@export var produce_item_name: String = ""
@export var can_be_petted: bool = true

var _is_reacting: bool = false


func _ready() -> void:
	can_wander = true
	apply_animal_data(animal_id)
	super._ready()


func apply_animal_data(id: String) -> void:
	var key := DataDB.norm(id)
	if key == "":
		return
	animal_id = key
	if not DataDB.animals.has(key):
		push_warning("AnimalNPC: unknown animal_id '" + key + "' in DataDB.animals")
		return

	var data: Dictionary = DataDB.animals[key]
	movement_speed = float(data.get("movement_speed", movement_speed))
	wander_radius = float(data.get("wander_radius", wander_radius))
	reaction_text = str(data.get("reaction_text", "..."))
	reaction_anim = str(data.get("reaction_anim", "idle"))
	reaction_duration = float(data.get("reaction_duration", reaction_duration))
	produce_item_name = str(data.get("produce_item_id", data.get("produce_item_name", "")))
	can_be_petted = bool(data.get("can_be_petted", true))

	var sprite := get_node_or_null("AnimatedSprite2D") as AnimatedSprite2D
	if sprite != null:
		var frames := DataDB.build_sprite_frames(data)
		if frames != null:
			sprite.sprite_frames = frames
			sprite.play("idle")


func export_save_data() -> Dictionary:
	return {
		"animal_id": animal_id,
		"produce_item_name": produce_item_name,
	}


func apply_save_data(data: Dictionary) -> void:
	if data.has("animal_id"):
		animal_id = str(data["animal_id"])
	if data.has("produce_item_name") and str(data["produce_item_name"]) != "":
		produce_item_name = str(data["produce_item_name"])
	apply_animal_data(animal_id)


func _can_wander() -> bool:
	return super._can_wander() and not _is_reacting


func _interact() -> void:
	if not can_be_petted or _is_reacting:
		return

	_is_reacting = true
	velocity = Vector2.ZERO
	is_wandering = false

	if animated_sprite != null and animated_sprite.sprite_frames != null:
		if reaction_anim != "" and animated_sprite.sprite_frames.has_animation(reaction_anim):
			animated_sprite.play(reaction_anim)
		else:
			animated_sprite.play("idle")

	if reaction_text != "":
		print(reaction_text)

	await get_tree().create_timer(reaction_duration).timeout
	if not is_inside_tree():
		return
	_is_reacting = false


func _update_animations() -> void:
	if _is_reacting:
		return
	super._update_animations()
