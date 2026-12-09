extends PointLight2D


func _input(event: InputEvent) -> void:
	var player := get_parent() as Player
	if not player.text_input_active and event.is_action_pressed("use"):
		enabled = not enabled
