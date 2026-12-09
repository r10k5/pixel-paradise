extends Control

class_name InventoryPanel

signal exit_pressed
signal selection_changed

const CELL_SCENE := preload("res://ui/inventory_cell.tscn")
const BRASS := Color("#dcb375")
const QUICK_SLOTS := 7

@export var storage_panel := false
@export var show_journal_tab := false

@onready var inventory_grid: GridContainer = $InventoryContainer/InventoryGrid
@onready var quick_grid: GridContainer = $QuickGrid
@onready var exit_button: Button = $ExitButtonContainer/ExitButton
@onready var weight_bar: ProgressBar = $WeightBar
@onready var item_preview: TextureRect = $ItemPreview
@onready var item_name: Label = $ItemName
@onready var item_details: Label = $ItemDetails

var _inventory: InventoryComponent
var _consumer: Player
var _journal_open := false
var _journal_item_id := ""
var _rename_item_id := ""

@onready var journal: ItemList = $Journal
@onready var rename_dialog: AcceptDialog = $RenameDialog
@onready var alias_input: LineEdit = $RenameDialog/Alias
@onready var rename_button: Button = $RenameItem
@onready var eat_button: Button = $EatItem
var _selected_slot_id := -1
var _hovered_slot_id := -1
var _cells: Array[InventoryCell] = []
var _open_tween: Tween


func _ready() -> void:
	exit_button.pressed.connect(func() -> void: exit_pressed.emit())
	weight_bar.add_theme_stylebox_override("background", _surface("#39261d", "#39261d", 4))
	weight_bar.add_theme_stylebox_override("fill", _surface("#dcb375", "#dcb375", 4))
	if storage_panel:
		$Title.text = "Сундук"
		$GridHeading.text = "ХРАНЕНИЕ"
		$StorageHeading.hide()
		$InventoryContainer.offset_top = 118.0
	for button: Button in [$TabButton, rename_button, eat_button, exit_button]:
		button.add_theme_stylebox_override("normal", _surface("#543626", "#a87846", 5))
		button.add_theme_stylebox_override("hover", _surface("#754b31", "#dcb375", 5))
		button.add_theme_stylebox_override("pressed", _surface("#452b21", "#efbe72", 5))
	journal.add_theme_stylebox_override("panel", _surface("#2a1b16", "#8e623a", 6))
	journal.add_theme_stylebox_override("selected", _surface("#754b31", "#dcb375", 5))
	journal.add_theme_stylebox_override("selected_focus", _surface("#754b31", "#dcb375", 5))
	$TabButton.visible = show_journal_tab
	$TabButton.pressed.connect(_toggle_journal)
	journal.item_selected.connect(_on_journal_item_selected)
	rename_button.pressed.connect(_open_rename_dialog)
	eat_button.pressed.connect(_eat_selected_item)
	rename_dialog.visibility_changed.connect(_on_rename_visibility_changed)
	rename_dialog.confirmed.connect(_save_alias)
	alias_input.text_submitted.connect(func(_text: String) -> void: _save_alias())
	PlayerProfile.item_knowledge_changed.connect(_on_knowledge_changed)
	visibility_changed.connect(_on_visibility_changed)


func _draw() -> void:
	var shell := _surface("#33221b", "#8e623a", 12)
	shell.shadow_color = Color(0, 0, 0, 0.55)
	shell.shadow_size = 14
	shell.shadow_offset = Vector2(0, 6)
	draw_style_box(shell, Rect2(Vector2.ZERO, size))
	draw_style_box(_surface("#503327", "#6e4b32", 8), Rect2(12, 12, 596, 66))
	draw_style_box(_surface("#dbbb85", "#916032", 6), Rect2(449, 87, 154, 303))
	draw_style_box(_surface("#e9cd98", "#bd935e", 4), Rect2(455, 93, 142, 291))

	var seam := Color("#8e623a")
	for x in range(24, 597, 8):
		draw_line(Vector2(x, 7), Vector2(x + 4, 7), seam)
		draw_line(Vector2(x, 477), Vector2(x + 4, 477), seam)
	for y in range(20, 467, 8):
		draw_line(Vector2(7, y), Vector2(7, y + 4), seam)
		draw_line(Vector2(612, y), Vector2(612, y + 4), seam)
	for corner in [Vector2(12, 12), Vector2(608, 12), Vector2(12, 472), Vector2(608, 472)]:
		draw_circle(corner, 4.0, Color("#694321"))
		draw_circle(corner + Vector2(-1, -1), 1.5, BRASS)

	draw_line(Vector2(24, 399), Vector2(596, 399), seam)
	for x in [24.0, 310.0, 596.0]:
		var diamond := PackedVector2Array([Vector2(x, 395), Vector2(x + 4, 399),
			Vector2(x, 403), Vector2(x - 4, 399)])
		draw_colored_polygon(diamond, BRASS)

	var shield := PackedVector2Array([Vector2(528, 130), Vector2(566, 143),
		Vector2(563, 179), Vector2(549, 201), Vector2(528, 217),
		Vector2(507, 201), Vector2(493, 179), Vector2(490, 143), Vector2(528, 130)])
	draw_colored_polygon(shield, Color("#e1bf87"))
	draw_polyline(shield, Color("#b98a53"), 1.0, true)
	draw_line(Vector2(528, 148), Vector2(528, 201), Color("#cfa36c"), 1.0, true)
	draw_line(Vector2(504, 170), Vector2(552, 170), Color("#cfa36c"), 1.0, true)


static func _surface(fill: String, border: String, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(fill)
	style.border_color = Color(border)
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		rename_dialog.hide()
	_hovered_slot_id = -1
	_update_inspector()
	if _open_tween and _open_tween.is_running():
		_open_tween.kill()
	modulate.a = 1.0
	if is_visible_in_tree():
		modulate.a = 0.0
		_open_tween = create_tween()
		_open_tween.tween_property(self, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_QUAD)


func set_exit_visible(show_exit: bool) -> void:
	$ExitButtonContainer.visible = show_exit


func bind(inventory: InventoryComponent, consumer: Player = null) -> void:
	unbind()
	_inventory = inventory
	_consumer = consumer if is_instance_valid(consumer) else inventory.get_parent() as Player
	for slot in inventory.get_items():
		var quick := not storage_panel and slot.id < QUICK_SLOTS
		var cell := CELL_SCENE.instantiate() as InventoryCell
		cell.configure_panel_slot(quick)
		cell.bind(inventory, slot.id, consumer)
		cell.cell_pressed.connect(_on_cell_pressed)
		cell.mouse_entered.connect(_set_hovered_slot.bind(slot.id))
		cell.mouse_exited.connect(_clear_hovered_slot.bind(slot.id))
		var grid := quick_grid if quick else inventory_grid
		grid.add_child(cell)
		_cells.append(cell)
	inventory.contents_changed.connect(refresh_all)
	refresh_all()


func unbind() -> void:
	rename_dialog.hide()
	if is_instance_valid(_inventory):
		_inventory.contents_changed.disconnect(refresh_all)
	_inventory = null
	_consumer = null
	for cell in _cells:
		cell.get_parent().remove_child(cell)
		cell.queue_free()
	_cells.clear()
	_hovered_slot_id = -1
	_selected_slot_id = -1
	$InventoryContainer.scroll_vertical = 0
	_update_inspector()


func refresh_all() -> void:
	if _inventory == null:
		return
	var occupied := 0
	for cell in _cells:
		cell.refresh()
		var slot := _inventory.get_item(cell.slot_id)
		if slot != null and not slot.is_empty():
			occupied += 1
	var weight := _inventory.get_total_weight()
	var maximum := _inventory.max_weight
	var ratio := clampf(weight / maximum, 0.0, 1.0) if maximum > 0.0 else float(weight > 0.0)
	$Weight.text = "Вес  %.1f / %.1f кг" % [weight, maximum]
	$Capacity.text = "Занято  %d / %d" % [occupied, _cells.size()]
	weight_bar.value = ratio * 100.0
	weight_bar.self_modulate = Color("#ef876a") if ratio >= 0.9 else Color.WHITE
	_update_inspector()


func clear_selection() -> void:
	_selected_slot_id = -1
	for cell in _cells:
		cell.set_selected(false)
	_update_inspector()


func get_selected_item_id() -> String:
	var slot := _inventory.get_item(_selected_slot_id) if _inventory != null else null
	return str(slot.item.id) if slot != null and not slot.is_empty() else ""


func _on_cell_pressed(cell: InventoryCell) -> void:
	_selected_slot_id = cell.slot_id
	for candidate in _cells:
		candidate.set_selected(candidate == cell)
	_update_inspector()
	selection_changed.emit()


func _set_hovered_slot(slot_id: int) -> void:
	_hovered_slot_id = slot_id
	_update_inspector()


func _clear_hovered_slot(slot_id: int) -> void:
	if _hovered_slot_id == slot_id:
		_hovered_slot_id = -1
		_update_inspector()


func _update_inspector() -> void:
	rename_button.hide()
	eat_button.hide()
	item_preview.texture = null
	item_details.text = ""
	if _journal_open:
		var entry := ItemFactory.get_definition(_journal_item_id) if not _journal_item_id.is_empty() else null
		item_name.text = "Выберите запись"
		if entry != null:
			_show_definition(entry)
			rename_button.text = "Назвать" if PlayerProfile.item_alias(entry.id).is_empty() else "Переименовать"
			rename_button.show()
		return

	var slot_id := _hovered_slot_id if _hovered_slot_id >= 0 else _selected_slot_id
	var slot := _inventory.get_item(slot_id) if _inventory != null else null
	if slot == null or slot.is_empty():
		item_name.text = "Пустая ячейка" if slot != null else "Выберите ячейку"
		return
	_show_definition(slot.item, "%d / %d шт.\n%.1f кг" % [
		slot.count, slot.item.stack_size, slot.item.item_weight * slot.count])
	eat_button.visible = slot_id == _selected_slot_id and slot.item.is_consumable


func _show_definition(item: ItemFactory.Definition, quantity := "") -> void:
	item_preview.texture = item.texture if item.texture != null else PickupIcons.get_texture(item.id)
	item_name.text = PlayerProfile.item_display_name(item.id)
	var lines := PackedStringArray()
	if not quantity.is_empty():
		lines.append(quantity)
	if item.is_consumable:
		if PlayerProfile.has_tasted_item(item.id):
			for effect in item.effects:
				var label: String = InventoryCell.EFFECT_LABELS.get(effect, "")
				if not label.is_empty():
					lines.append("%s %+.1f" % [label, item.effects[effect]])
		else:
			lines.append("Эффекты неизвестны")
	item_details.text = "\n".join(lines)


func _toggle_journal() -> void:
	_journal_open = not _journal_open
	_hovered_slot_id = -1
	$Title.text = "Справочник" if _journal_open else "Рюкзак"
	$TabButton.text = "Рюкзак" if _journal_open else "Справочник"
	$InventoryContainer.visible = not _journal_open
	quick_grid.visible = not _journal_open
	$GridHeading.visible = not _journal_open
	$StorageHeading.visible = not _journal_open
	$Help.visible = not _journal_open
	journal.visible = _journal_open
	$JournalEmpty.hide()
	if _journal_open:
		_refresh_journal()
	_update_inspector()


func _refresh_journal() -> void:
	journal.clear()
	for item_id in PlayerProfile.discovered_item_ids():
		var item := ItemFactory.get_definition(item_id)
		if item == null:
			continue
		var index := journal.add_item(PlayerProfile.item_display_name(item_id),
			item.texture if item.texture != null else PickupIcons.get_texture(item_id))
		journal.set_item_metadata(index, item_id)
		if item_id == _journal_item_id:
			journal.select(index)
	$JournalEmpty.visible = journal.item_count == 0


func _on_journal_item_selected(index: int) -> void:
	_journal_item_id = str(journal.get_item_metadata(index))
	_update_inspector()


func _open_rename_dialog() -> void:
	_rename_item_id = _journal_item_id
	alias_input.text = PlayerProfile.item_alias(_rename_item_id)
	rename_dialog.dialog_text = "Как назовём этот предмет?"
	rename_dialog.popup_centered()
	alias_input.grab_focus()
	alias_input.select_all()


func _save_alias() -> void:
	if alias_input.text.strip_edges().is_empty():
		rename_dialog.dialog_text = "Введите название."
		alias_input.grab_focus()
		return
	if PlayerProfile.set_item_alias(_rename_item_id, alias_input.text):
		rename_dialog.hide()
		return
	rename_dialog.dialog_text = "Не удалось сохранить название. Попробуйте ещё раз."
	alias_input.grab_focus()


func _eat_selected_item() -> void:
	ConsumableEffects.try_use_slot(_consumer, _inventory, _selected_slot_id)


func _on_knowledge_changed(_item_id: String) -> void:
	if _journal_open:
		_refresh_journal()
	_update_inspector()

func _on_rename_visibility_changed() -> void:
	if is_instance_valid(_consumer):
		_consumer.text_input_active = rename_dialog.visible
