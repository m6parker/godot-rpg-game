extends NPC
class_name SheepNPC

@export var bleat_cooldown_range: Vector2 = Vector2(5.0, 12.0)
@export var wool_drop_item_name: String = "Wool"
@export var can_be_petted: bool = true

var _is_bleating: bool = false


func _ready() -> void:
	can_wander = true
	if movement_speed > 35.0:
		movement_speed = 28.0
	if wander_radius > 80.0:
		wander_radius = 60.0
	super._ready()


func _can_wander() -> bool:
	if not super._can_wander():
		return false
	return not _is_bleating


func _interact() -> void:
	if not can_be_petted or _is_bleating:
		return

	_is_bleating = true
	velocity = Vector2.ZERO
	is_wandering = false

	# Play a "bleat" animation if the sprite has one; otherwise stay on idle.
	if animated_sprite != null and animated_sprite.sprite_frames != null:
		if animated_sprite.sprite_frames.has_animation("bleat"):
			animated_sprite.play("bleat")
		else:
			animated_sprite.play("idle")

	print("Baa!")
	await get_tree().create_timer(0.8).timeout
	_is_bleating = false


func _update_animations() -> void:
	if _is_bleating:
		return
	super._update_animations()
