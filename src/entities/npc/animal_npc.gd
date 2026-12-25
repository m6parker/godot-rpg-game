extends NPC
class_name AnimalNPC

enum AnimalType { SHEEP, COW, GOAT, CHICKEN, CUSTOM }

@export var animal_type: AnimalType = AnimalType.SHEEP
@export var reaction_text: String = ""
@export var reaction_anim: String = ""
@export var reaction_duration: float = 0.8
@export var produce_item_name: String = ""
@export var can_be_petted: bool = true

var _is_reacting: bool = false


func _ready() -> void:
	can_wander = true
	if movement_speed > 35.0:
		movement_speed = 28.0
	if wander_radius > 80.0:
		wander_radius = 60.0
	_apply_animal_defaults()
	super._ready()


func _apply_animal_defaults() -> void:
	match animal_type:
		AnimalType.SHEEP:
			if reaction_text == "":
				reaction_text = "Baa!"
			if reaction_anim == "":
				reaction_anim = "bleat"
			if produce_item_name == "":
				produce_item_name = "Wool"
		AnimalType.COW:
			if reaction_text == "":
				reaction_text = "Moo!"
			if reaction_anim == "":
				reaction_anim = "moo"
			if produce_item_name == "":
				produce_item_name = "Milk"
		AnimalType.GOAT:
			if reaction_text == "":
				reaction_text = "Meh!"
			if reaction_anim == "":
				reaction_anim = "bleat"
			if produce_item_name == "":
				produce_item_name = "Milk"
		AnimalType.CHICKEN:
			movement_speed = 36.0
			wander_radius = 45.0
			if reaction_text == "":
				reaction_text = "Cluck!"
			if reaction_anim == "":
				reaction_anim = "peck"
			if produce_item_name == "":
				produce_item_name = "Egg"
		AnimalType.CUSTOM:
			if reaction_text == "":
				reaction_text = "..."
			if reaction_anim == "":
				reaction_anim = "idle"


func export_save_data() -> Dictionary:
	return {
		"animal_type": int(animal_type),
		"produce_item_name": produce_item_name,
	}


func apply_save_data(data: Dictionary) -> void:
	if data.has("animal_type"):
		animal_type = int(data["animal_type"]) as AnimalType
	if data.has("produce_item_name") and str(data["produce_item_name"]) != "":
		produce_item_name = str(data["produce_item_name"])
	_apply_animal_defaults()


func _can_wander() -> bool:
	if not super._can_wander():
		return false
	return not _is_reacting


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
	_is_reacting = false


func _update_animations() -> void:
	if _is_reacting:
		return
	super._update_animations()
