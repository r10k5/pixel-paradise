extends Node

var _active_drag: Dictionary = {}
var _tooltip: Label
var _highlighted: Chest
var _release_target: Chest


func _ready() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 19
	add_child(canvas)
	_tooltip = Label.new()
	_tooltip.hide()
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(_tooltip)


func is_drag_active() -> bool:
	return not _active_drag.is_empty()


func notify_drag_started(data: Dictionary) -> void:
	_active_drag = data.duplicate()
	_release_target = null


func _input(event: InputEvent) -> void:
	if _active_drag.is_empty() or not _active_drag.get("from_player", false):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release_target = _chest_at_cursor(event.position)
		return
	if event is InputEventMouseMotion:
		_update_highlight(_chest_at_cursor(event.position))


func _notification(what: int) -> void:
	if what != NOTIFICATION_DRAG_END or _active_drag.is_empty():
		return
	var viewport := get_viewport()
	var chest := _release_target if not viewport.gui_is_drag_successful() else null
	var payload := _active_drag
	_active_drag = {}
	_release_target = null
	_update_highlight(null)
	if is_instance_valid(chest):
		_deposit.call_deferred(chest, payload)


func _deposit(chest: Chest, payload: Dictionary) -> void:
	if (not is_instance_valid(chest) or chest.is_queued_for_deletion()
			or chest.state != Chest.ChestState.CLOSED or not InventoryCell.is_drag_source_visible(payload)):
		return
	var inventory: InventoryComponent = payload.get("inventory")
	if not is_instance_valid(inventory):
		return
	var player := inventory.get_parent() as Player
	var id: int = payload.get("slot_id", -1)
	var slot := inventory.get_item(id)
	if slot == null or slot.is_empty() or slot.revision != payload.get("revision"):
		return
	ChestAuthority.request_direct_deposit(chest, inventory, id, player)


func _chest_at_cursor(viewport_position: Vector2) -> Chest:
	var viewport := get_viewport()
	if viewport.gui_get_hovered_control() != null:
		return null
	if viewport.get_camera_2d() == null:
		return null
	var inventory: InventoryComponent = _active_drag.get("inventory")
	if not is_instance_valid(inventory):
		return null
	var player := inventory.get_parent() as Player
	if player == null or player.is_dead or player.is_downed():
		return null
	var mouse_position := viewport.get_canvas_transform().affine_inverse() * viewport_position
	var nearest: Chest
	var best := ChestAuthority.MAX_INTERACT_DISTANCE ** 2
	for node in get_tree().get_nodes_in_group("chests"):
		var chest := node as Chest
		if chest == null or chest.is_queued_for_deletion() or chest.state != Chest.ChestState.CLOSED:
			continue
		if not ChestAuthority.is_in_range(chest, player):
			continue
		var distance := chest.global_position.distance_squared_to(mouse_position)
		if distance < best:
			nearest = chest
			best = distance
	return nearest


func _update_highlight(chest: Chest) -> void:
	if not is_instance_valid(_highlighted) or _highlighted != chest:
		if is_instance_valid(_highlighted):
			_highlighted.set_highlight(false)
		_highlighted = chest
		if chest != null:
			chest.set_highlight(true)
	_tooltip.visible = chest != null
	if _tooltip.visible:
		_tooltip.text = "Отпустить, чтобы положить"
		_tooltip.global_position = get_viewport().get_mouse_position() + Vector2(12, 12)
