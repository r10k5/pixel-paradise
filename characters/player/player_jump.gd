extends BaseJump

func _get_jump_direction() -> Vector2:
	match name:
		"jump_up":
			return Vector2.UP
		"jump_down":
			return Vector2.DOWN
		_:
			return Vector2.LEFT if base_body.facing_left else Vector2.RIGHT

func _return_to_movement() -> void:
	if (base_body as Player).text_input_active:
		transition.emit(self, return_idle_state)
		return
	if Input.is_action_pressed("move_up"):
		transition.emit(self, "walk_up")
	elif Input.is_action_pressed("move_down"):
		transition.emit(self, "walk_down")
	elif Input.is_action_pressed("move_left"):
		base_body.set_facing_left(true)
		transition.emit(self, "walk_side")
	elif Input.is_action_pressed("move_right"):
		base_body.set_facing_left(false)
		transition.emit(self, "walk_side")
	else:
		transition.emit(self, return_idle_state)
