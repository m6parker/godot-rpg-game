extends LocationScene

func _ready() -> void:
	if location_key == "":
		location_key = "Town"
	super._ready()
