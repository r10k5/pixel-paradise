extends WalkSide

func update(_delta: float) -> void:
	var player := base_body as Player
	if player.text_input_active:
		transition.emit(self, "idle_side")
		return
	if Input.is_action_pressed("move_up"):
		transition.emit(self, "walk_up")
		return
	if Input.is_action_pressed("move_down"):
		transition.emit(self, "walk_down")
		return
	if is_zero_approx(Input.get_axis(&"move_left", &"move_right")):
		transition.emit(self, "idle_side")
		return

	if player.consume_attack_request():
		if player.survival != null and not player.survival.can_attack():
			return
		var tool_state := player.get_tool_attack_state(name)
		if not tool_state.is_empty():
			transition.emit(self, tool_state)
			return
	if Input.is_action_just_pressed("jump"):
		if player.survival != null and not player.survival.can_jump():
			return
		transition.emit(self, Player.jump_state_for(name))
