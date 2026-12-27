extends CharacterBody2D
class_name NPC

@export var npc_id: String = ""
@export var movement_speed: float = 50.0
@export var wander_radius: float = 100.0
@export var can_wander: bool = true

@onready var interaction_area: Area2D = _resolve_interaction_area()
@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D

var starting_position: Vector2
var target_position: Vector2
var is_wandering: bool = false
var player_in_range: bool = false
var _wander_active: bool = true


func _resolve_interaction_area() -> Area2D:
	var area := get_node_or_null("InteractionArea") as Area2D
	if area == null:
		area = get_node_or_null("interaction_zone") as Area2D
	return area


func _ready() -> void:
	if npc_id != "":
		apply_npc_data(npc_id)
	starting_position = global_position
	target_position = global_position
	if animated_sprite != null:
		animated_sprite.play("idle")

	if interaction_area != null:
		interaction_area.body_entered.connect(_on_player_entered)
		interaction_area.body_exited.connect(_on_player_exited)

	if can_wander:
		_update_behavior_loop()


func apply_npc_data(id: String) -> void:
	var key := DataDB.norm(id)
	if not DataDB.npcs.has(key):
		return
	var data: Dictionary = DataDB.npcs[key]
	movement_speed = float(data.get("movement_speed", movement_speed))
	wander_radius = float(data.get("wander_radius", wander_radius))
	can_wander = bool(data.get("can_wander", can_wander))

	if animated_sprite != null:
		var frames := DataDB.build_sprite_frames(data)
		if frames != null:
			animated_sprite.sprite_frames = frames

func _exit_tree() -> void:
	_wander_active = false


func _physics_process(_delta: float) -> void:
	if _can_wander() and is_wandering and global_position.distance_to(target_position) > 10.0:
		var direction := (target_position - global_position).normalized()
		velocity = direction * movement_speed
		move_and_slide()
	else:
		velocity = Vector2.ZERO
		is_wandering = false

	_update_animations()


func _unhandled_input(event: InputEvent) -> void:
	if player_in_range and event.is_action_pressed("interact"):
		_interact()


func _update_behavior_loop() -> void:
	while _wander_active and is_inside_tree():
		await get_tree().create_timer(randf_range(2.0, 5.0)).timeout
		if not _wander_active or not is_inside_tree():
			return

		if not _can_wander() or player_in_range:
			is_wandering = false
			continue

		if randf() > 0.5:
			_get_random_target()
			is_wandering = true
		else:
			is_wandering = false


func _get_random_target() -> void:
	var random_offset := Vector2(
		randf_range(-wander_radius, wander_radius),
		randf_range(-wander_radius, wander_radius)
	)
	target_position = starting_position + random_offset


func _update_animations() -> void:
	if animated_sprite == null:
		return
	if velocity.length() > 0.0:
		animated_sprite.play("run")
		if velocity.x > 0.0:
			animated_sprite.flip_h = false
		elif velocity.x < 0.0:
			animated_sprite.flip_h = true
	else:
		animated_sprite.play("idle")


func _can_wander() -> bool:
	return can_wander


func _interact() -> void:
	print("npc interaction")


func _on_player_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_in_range = true
		print("can interact with npc")
		_on_player_entered_range(body)


func _on_player_exited(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_in_range = false
		_on_player_exited_range(body)


func _on_player_entered_range(_body: Node2D) -> void:
	pass


func _on_player_exited_range(_body: Node2D) -> void:
	pass
