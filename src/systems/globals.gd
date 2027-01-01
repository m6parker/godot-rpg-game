extends Node

# link signals
signal inventory_updated
@warning_ignore("unused_signal")
signal hotbar_updated
@warning_ignore("unused_signal")
signal crafting_updated
@warning_ignore("unused_signal")
signal brewing_updated
signal skill_updated()
signal skill_increased(skill_type: String, amount: int)
signal gold_changed(new_amount: int)
signal night_state_changed(is_night: bool)

const MIN_QUALITY_STARS := 1
const MAX_QUALITY_STARS := 3
const SAVE_PATH := "user://savegame.json"
const ITEMS_JSON_PATH := "res://data/items.json"
const TOOLS_JSON_PATH := "res://data/tools.json"
const WORLD_ITEM_SCENE: PackedScene = preload("res://src/entities/items/item.tscn")

@export var day_duration: float = 240.0 # seconds per day
var time: float = 0.5
var is_night: bool = false
var game_paused: bool = true
var world_states: Dictionary = {}
var is_loading_save: bool = false

# setup player
var player_name: String = "player_name"
var world: String = "World"
var target_transition_marker: String = ""
var PLAYER_INVENTORY_SIZE := 9 # ui slots in basket
var player_position: Vector2 = Vector2.ZERO
var current_scene_path: String = "" # track where player is
signal health_changed(new_health: int, max_health: int)
signal player_died

# ui state
var can_craft: bool = false
var can_brew: bool = false
var crafting_open: bool = false
var brewing_open: bool = false
var active_interact_owner: Variant = null
var burner_slot: InventoryStack = null

# player data
var playerStats := {
	"health": 100,
	"max_health": 100,
	"level": 1,
	"gold": 10
}

var playerSkills := {
	"FORAGING": 0,
	"COMBAT": 0,
	"BREWING": 0,
	"FARMING": 0
}

# inv, craft, brew arrays
var player_inventory: Array = []
var crafting_slots: Array = []
var brewing_slots: Array = []
var hotbar_slots: Array = []

var crafting_result: Resource = null
var brewing_result: Resource = null

var equipped_item: Resource = null
var equipped_slot_index: int = -1

var item_database: Dictionary = {}
var tool_database: Dictionary = {}

var _inventory_mgr: InventoryManager = null
var _save_mgr: SaveManager = null

var brewing_water_level: float = 1.0 # 1.0 = full, 0.75, 0.5, 0.25, 0.0 = empty
var brewing_flame_on: bool = false

func _ready() -> void:
	_inventory_mgr = InventoryManager.new(self)
	_save_mgr = SaveManager.new(self)

	_load_item_database(ITEMS_JSON_PATH, item_database)
	_load_item_database(TOOLS_JSON_PATH, tool_database)

	_setup_inventory(PLAYER_INVENTORY_SIZE)
	crafting_slots.resize(2)
	crafting_slots.fill(null)
	brewing_slots.resize(3)
	brewing_slots.fill(null)
	hotbar_slots.resize(4)
	hotbar_slots.fill(null)


func _setup_inventory(size: int) -> void:
	player_inventory.resize(size)
	player_inventory.fill(null)


func _process(delta: float) -> void:
	if game_paused:
		return
	time += delta / day_duration
	if time >= 1.0:
		time = 0.0
	var new_night_state := (time < 0.2 or time > 0.8)
	if new_night_state != is_night:
		is_night = new_night_state
		night_state_changed.emit(is_night)

# ------------------ health & economy ------------------

func set_health(new_health: int) -> void:
	var max_hp: int = max(1, int(playerStats.get("max_health", 100)))
	var clamped_hp := clampi(new_health, 0, max_hp)
	playerStats["health"] = clamped_hp
	health_changed.emit(clamped_hp, max_hp)
	if clamped_hp <= 0:
		player_died.emit()

func take_damage(amount: int) -> void:
	if amount <= 0:
		return
	var current_hp: int = int(playerStats.get("health", 0))
	set_health(current_hp - amount)

func heal(amount: int) -> void:
	if amount <= 0:
		return
	var current_hp: int = int(playerStats.get("health", 0))
	set_health(current_hp + amount)

func add_gold(amount: int) -> void:
	if amount <= 0:
		return
	playerStats["gold"] = int(playerStats.get("gold", 0)) + amount
	gold_changed.emit(playerStats["gold"])
	

# ------------------ quality & item predicates ------------------

func is_vessel_item(item: ItemData) -> bool:
	return _inventory_mgr.is_vessel_item(item)


func is_seed_item(item: ItemData) -> bool:
	return _inventory_mgr.is_seed_item(item)


func item_supports_quality(item: ItemData) -> bool:
	return _inventory_mgr.item_supports_quality(item)


func normalize_quality_stars(raw_quality: Variant, default_stars: int = MIN_QUALITY_STARS) -> int:
	return _inventory_mgr.normalize_quality_stars(raw_quality, default_stars)


func get_stack_quality_stars(stack: InventoryStack, default_stars: int = MIN_QUALITY_STARS) -> int:
	return _inventory_mgr.get_stack_quality_stars(stack, default_stars)


# ------------------ inventory & containers ------------------

func add_stack(stack: InventoryStack) -> bool:
	return _inventory_mgr.add_stack(stack)


func add_item(item_resource: ItemData, amount: int = 1, quality_stars: int = MIN_QUALITY_STARS) -> bool:
	return _inventory_mgr.add_item(item_resource, amount, quality_stars)


func can_fit_item(item_resource: ItemData, amount: int = 1, quality_stars: int = MIN_QUALITY_STARS) -> bool:
	return _inventory_mgr.can_fit_item(item_resource, amount, quality_stars)


func has_empty_inventory_slot() -> bool:
	return player_inventory.find(null) != -1


func equip_item(stack: Resource, currently_equipped_index: int) -> void:
	_inventory_mgr.equip_item(stack, currently_equipped_index)


func get_equipped_item() -> ItemData:
	return equipped_item as ItemData


func remove_equipped_item(amount: int = 1) -> void:
	_inventory_mgr.remove_equipped_item(amount)


func move_to_hotbar(item: Resource, inv_index: int, source_type: String = "inventory") -> bool:
	return _inventory_mgr.move_to_hotbar(item, inv_index, source_type)


func move_to_crafting(item: Resource, inv_index: int, source_type: String = "inventory") -> bool:
	return _inventory_mgr.move_to_crafting(item, inv_index, source_type)


func move_to_brewing(item: Resource, inventory_index: int, source_type: String = "inventory") -> bool:
	return _inventory_mgr.move_to_brewing(item, inventory_index, source_type)


func move_to_inventory(item: Resource, source_type: String, source_index: int) -> bool:
	return _inventory_mgr.move_to_inventory(item, source_type, source_index)


func drop_item_from_slot(source_type: String, source_index: int) -> void:
	_save_mgr.drop_item_from_slot(source_type, source_index)


# ------------------ skills & economy ------------------

func increase_skill(skill_type: String, amount: int = 1) -> void:
	if amount <= 0:
		return
	var key := skill_type.to_upper()
	if playerSkills.has(key):
		playerSkills[key] += amount
		skill_updated.emit()
		skill_increased.emit(key, amount)


func can_afford(amount: int) -> bool:
	return playerStats.get("gold", 0) >= amount


func deduct_gold(amount: int) -> void:
	playerStats["gold"] = playerStats.get("gold", 0) - amount
	gold_changed.emit(playerStats["gold"])


# ------------------ item database ------------------

func _load_item_database(path: String, database: Dictionary) -> void:
	if not FileAccess.file_exists(path):
		print_debug("json file not found at: ", path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Array:
		for item_data in parsed:
			if item_data is Dictionary:
				var item_name: String = str(item_data.get("name", ""))
				if item_name != "":
					database[item_name] = item_data
	else:
		print("parse error in database: ", path)



func _build_item_resource(data: Dictionary, path_pattern: String) -> ItemData:
	var item := ItemData.new()
	item.item_name = str(data.get("name", ""))
	item.price = int(data.get("price", 0))
	item.description = str(data.get("description", ""))
	item.item_type = str(data.get("type", ""))

	var lower_type := item.item_type.to_lower()
	var lower_name := item.item_name.to_lower()
	var texture_path := path_pattern % [lower_type, lower_name] if path_pattern.count("%s") == 2 else path_pattern % lower_name
	if ResourceLoader.exists(texture_path):
		item.item_texture = load(texture_path)
	return item

func create_item_by_name(name_id: String) -> ItemData:
	var res := DataDB.get_any_item(name_id)
	if res == null and name_id != "":
		push_warning("Globals: no item/tool '" + name_id + "' found in DataDB!")
	return res


func create_any_item_by_name(name_id: String) -> Resource:
	return DataDB.get_any_item(name_id)

# ------------------ save / load & world drops ------------------

func resume_game() -> void:
	pass


func save_game() -> void:
	_save_mgr.save_game()


func load_game() -> void:
	_save_mgr.load_game()


func register_dropped_world_item(node: Node2D, stack: InventoryStack, drop_id: String, scene_key: String = "") -> void:
	_save_mgr.register_dropped_world_item(node, stack, drop_id, scene_key)


func mark_world_item_collected(drop_id: String, scene_key: String = "") -> void:
	_save_mgr.mark_world_item_collected(drop_id, scene_key)


func capture_scene_dropped_items(scene: Node = null, scene_key_override: String = "") -> void:
	_save_mgr.capture_scene_dropped_items(scene, scene_key_override)


func restore_scene_dropped_items(scene: Node = null, scene_key_override: String = "") -> void:
	_save_mgr.restore_scene_dropped_items(scene, scene_key_override)
