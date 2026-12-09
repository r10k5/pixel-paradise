extends Control

class_name InventoryCell

signal cell_pressed(cell: InventoryCell)

var inventory_item: InventoryItem
var bound_inventory: InventoryComponent
var slot_id: int = -1

@onready var item_count_lable = $ItemCount
@onready var item_texture_node = $TextureRect

var _tooltip: Label
var _consumer: Player
var _pressed_revision: int = -1

var _panel_slot := false
var _quick_slot := false
var _selected := false
var _hovered := false
var _occupied := false

const ACCENT := Color("#dcb375")
const GOLD := Color("#ffd48d")
const EFFECT_LABELS := {
	PickupItem.Effect.HUNGER: "Сытость",
	PickupItem.Effect.STAMINA: "Выносливость",
	PickupItem.Effect.HP: "Здоровье",
}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	gui_input.connect(_on_gui_input)
	item_texture_node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	item_texture_node.offset_left = 6.0
	item_texture_node.offset_top = 5.0
	item_texture_node.offset_right = -6.0
	item_texture_node.offset_bottom = -5.0
	item_count_lable.add_theme_font_size_override("font_size", 12 if _panel_slot else 15)
	item_count_lable.add_theme_color_override("font_outline_color", Color("#241610"))
	item_count_lable.add_theme_constant_override("outline_size", 7)
	item_count_lable.offset_right = -4.0
	item_count_lable.offset_bottom = -2.0
	if not _panel_slot:
		_setup_tooltip()
		PlayerProfile.item_knowledge_changed.connect(_on_item_knowledge_changed)
	refresh()


func _on_gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null:
		return
	if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
		cell_pressed.emit(self)
		return
	if button.button_index != MOUSE_BUTTON_LEFT:
		return

	var slot := _get_slot_item()
	if _panel_slot:
		if button.pressed:
			cell_pressed.emit(self)
		return
	if button.pressed:
		_pressed_revision = slot.revision if slot != null and not slot.is_empty() else -1
		cell_pressed.emit(self)
		return

	var revision := _pressed_revision
	_pressed_revision = -1
	if (revision < 0 or button.canceled or not Rect2(Vector2.ZERO, size).has_point(button.position)
			or DragDropManager.is_drag_active() or not is_visible_in_tree()
			or slot == null or slot.is_empty() or slot.revision != revision):
		return
	ConsumableEffects.try_use_slot(_consumer, bound_inventory, slot_id)


func _setup_tooltip() -> void:
	_tooltip = Label.new()
	_tooltip.visible = false
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tooltip)


func bind(inventory: InventoryComponent, p_slot_id: int, consumer: Player = null) -> void:
	bound_inventory = inventory
	_consumer = consumer if is_instance_valid(consumer) else inventory.get_parent() as Player
	_pressed_revision = -1
	slot_id = p_slot_id
	inventory_item = inventory.get_item(p_slot_id)
	if is_node_ready():
		refresh()


func replace(item: InventoryItem) -> void:
	if item != null:
		slot_id = item.id
		inventory_item = item
	refresh()


func refresh() -> void:
	if is_node_ready():
		_update_display()


func _get_slot_item() -> InventoryItem:
	if is_instance_valid(bound_inventory) and slot_id >= 0:
		return bound_inventory.get_item(slot_id)
	return inventory_item if bound_inventory == null else null


func _get_item_texture(item: ItemFactory.Definition) -> Texture2D:
	if item == null:
		return null
	if item.texture != null:
		return item.texture
	if item.id != null:
		return PickupIcons.get_texture(str(item.id))
	return null


func _update_display() -> void:
	if item_texture_node == null or item_count_lable == null:
		return
	var slot_item := _get_slot_item()
	if slot_item != null and slot_item.item:
		item_texture_node.texture = _get_item_texture(slot_item.item)
		item_count_lable.text = str(slot_item.count) if slot_item.count > 1 else ""
	else:
		item_texture_node.texture = null
		item_count_lable.text = ""
	_occupied = slot_item != null and not slot_item.is_empty()
	queue_redraw()
	_update_tooltip_text()
	_sync_tooltip_visibility()


func configure_panel_slot(quick: bool) -> void:
	_panel_slot = true
	_quick_slot = quick
	custom_minimum_size = Vector2(56, 44) if quick else Vector2(36, 34)


func set_selected(selected: bool) -> void:
	_selected = selected
	queue_redraw()


func _draw() -> void:
	var face := StyleBoxFlat.new()
	face.bg_color = Color("#503024") if _occupied else Color("#2a1b16")
	face.border_color = Color("#8e603b") if _occupied else Color("#5a392a")
	face.set_corner_radius_all(4)
	face.set_border_width_all(1)
	if _hovered:
		face.bg_color = Color("#67412a")
		face.border_color = ACCENT
	if _selected:
		face.bg_color = Color("#795331")
		face.border_color = GOLD
		face.set_border_width_all(2)
	draw_style_box(face, Rect2(Vector2.ZERO, size))
	draw_line(Vector2(4, size.y - 3), Vector2(size.x - 4, size.y - 3), Color("#21150f"), 1.0)
	if not _occupied:
		draw_circle(size * 0.5, 1.4, Color("#79583c"), true, -1.0, true)
	if _quick_slot or not _panel_slot:
		var font := get_theme_default_font()
		draw_string(font, Vector2(5, 13), str(slot_id + 1), HORIZONTAL_ALIGNMENT_LEFT,
			-1, 11, GOLD if _selected else ACCENT)


func _get_drag_data(_at_position: Vector2) -> Variant:
	_pressed_revision = -1
	var slot_item := _get_slot_item()
	if slot_item == null or slot_item.is_empty() or not is_instance_valid(bound_inventory):
		return null
	var drag_tex := _get_item_texture(slot_item.item)
	if drag_tex == null:
		return null

	var preview := TextureRect.new()
	preview.texture = drag_tex
	preview.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	preview.custom_minimum_size = Vector2(48, 48)
	set_drag_preview(preview)

	var payload := {
		"inventory": bound_inventory,
		"source_cell": self,
		"slot_id": slot_id,
		"revision": slot_item.revision,
		"from_player": bound_inventory != null and bound_inventory.get_parent() is Player,
	}
	DragDropManager.notify_drag_started(payload)
	if _tooltip:
		_tooltip.visible = false
	return payload


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if not is_visible_in_tree() or not is_instance_valid(bound_inventory) or not data is Dictionary:
		return false
	if not bound_inventory.is_valid_slot(slot_id) or not is_drag_source_visible(data):
		return false
	var source: Variant = data.get("inventory")
	var from_id: Variant = data.get("slot_id")
	if not source is InventoryComponent or not is_instance_valid(source) or not from_id is int:
		return false
	if source == bound_inventory and from_id == slot_id:
		return false
	var slot: InventoryItem = source.get_item(from_id)
	return slot != null and not slot.is_empty() and slot.revision == data.get("revision")


func _drop_data(at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(at_position, data):
		return
	var from_inventory: InventoryComponent = data["inventory"]
	var from_id: int = data["slot_id"]
	InventoryComponent.transfer_between(from_inventory, from_id, bound_inventory, slot_id)


static func is_drag_source_visible(data: Dictionary) -> bool:
	var cell: Variant = data.get("source_cell")
	return cell is InventoryCell and is_instance_valid(cell) and cell.is_visible_in_tree()


func _should_show_tooltip() -> bool:
	if DragDropManager.is_drag_active():
		return false
	var slot_item := _get_slot_item()
	return slot_item != null and not slot_item.is_empty()


func _sync_tooltip_visibility() -> void:
	if _tooltip == null:
		return
	if not _should_show_tooltip():
		_tooltip.visible = false
		return
	if get_viewport() != null and get_global_rect().has_point(get_global_mouse_position()):
		_tooltip.visible = true
		_position_tooltip()


func _on_mouse_entered() -> void:
	_hovered = true
	queue_redraw()
	if not _should_show_tooltip():
		return
	if _tooltip:
		_tooltip.visible = true
		_position_tooltip()


func _on_mouse_exited() -> void:
	_hovered = false
	queue_redraw()
	_pressed_revision = -1
	if _tooltip:
		_tooltip.visible = false


func _position_tooltip() -> void:
	if _tooltip == null:
		return
	_tooltip.position = Vector2(size.x + 4, 0)
	var slot := _get_slot_item()
	if slot == null or slot.is_empty() or not slot.item.is_consumable:
		return
	var to_local_space := get_global_transform_with_canvas().affine_inverse()
	var viewport_rect := get_viewport_rect()
	var top_left := to_local_space * viewport_rect.position
	var bottom_right := to_local_space * viewport_rect.end
	if _tooltip.position.x + _tooltip.size.x > bottom_right.x:
		_tooltip.position.x = maxf(top_left.x, -_tooltip.size.x - 4)
	_tooltip.position.y = clampf(0.0, top_left.y, maxf(top_left.y, bottom_right.y - _tooltip.size.y))


func _update_tooltip_text() -> void:
	if _tooltip == null:
		return
	var slot_item := _get_slot_item()
	if slot_item == null or slot_item.is_empty():
		_tooltip.text = ""
		return
	var item := slot_item.item
	var weight_line := "%.1f kg" % (item.item_weight * float(slot_item.count))
	var text := "%s\n%d / %d\n%s" % [
		PlayerProfile.item_display_name(item.id),
		slot_item.count,
		item.stack_size,
		weight_line,
	]
	if item.is_consumable and not PlayerProfile.has_tasted_item(item.id):
		text += "\nЭффекты неизвестны"
	elif item.is_consumable:
		for effect in item.effects:
			var label: String = EFFECT_LABELS.get(effect, "")
			if label.is_empty():
				continue
			var amount: float = item.effects[effect]
			var sign_prefix := "+" if amount > 0.0 else ""
			text += "\n%s %s%s" % [label, sign_prefix, String.num(amount).trim_suffix(".0")]
	_tooltip.text = text
	_tooltip.z_index = 10 if item.is_consumable else 0
	_tooltip.reset_size()

func _on_item_knowledge_changed(item_id: String) -> void:
	var slot := _get_slot_item()
	if slot != null and not slot.is_empty() and slot.item.id == item_id:
		refresh()
