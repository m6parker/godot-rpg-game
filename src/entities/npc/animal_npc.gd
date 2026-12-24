extends NPC
class_name AnimalNPC

enum AnimalType { SHEEP, COW, GOAT, CHICKEN, CUSTOM }

@export var animal_type: AnimalType = AnimalType.SHEEP
@export var reaction_text: String = "Baa!"
@export var reaction_anim: String = "bleat"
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
			if produce_item_name == "":
				produce_item_name = "Wool"
		AnimalType.COW:
			reaction_text = "Moo!"
			reaction_anim = "moo"
			if produce_item_name == "":
				produce_item_name = "Milk"
		AnimalType.CHICKEN:
			movement_speed = 36.0
			wander_radius = 45.0
			reaction_text = "Cluck!"
			reaction_anim = "peck"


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
