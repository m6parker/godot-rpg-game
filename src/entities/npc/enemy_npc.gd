extends NPC
class_name EnemyNPC

@export var damage: int = 25
@export var aggro_range: float = 180.0
@export var attack_range: float = 28.0
@export var attack_cooldown: float = 1.0

var target_player: Node2D = null
var _can_attack: bool = true


func _can_wander() -> bool:
	return super._can_wander() and target_player == null


func _physics_process(delta: float) -> void:
	_acquire_target()
	if target_player != null:
		var to_player := target_player.global_position - global_position
		var dist := to_player.length()
		if dist > attack_range:
			velocity = to_player.normalized() * movement_speed
			move_and_slide()
		else:
			velocity = Vector2.ZERO
			_try_attack_player()
		_update_animations()
		return

	super._physics_process(delta)


func _acquire_target() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		target_player = null
		return

	var closest: Node2D = null
	var best_dist := aggro_range
	for node in players:
		var body := node as Node2D
		if body == null:
			continue
		var d := global_position.distance_to(body.global_position)
		if d <= best_dist:
			best_dist = d
			closest = body
	target_player = closest


func _try_attack_player() -> void:
	if not _can_attack:
		return
	_can_attack = false
	Globals.take_damage(damage)
	await get_tree().create_timer(attack_cooldown).timeout
	if is_inside_tree():
		_can_attack = true


func _interact() -> void:
	pass
