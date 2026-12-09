extends Control

@onready var panel: InventoryPanel = $InventoryPanel

var _bound_inventory: InventoryComponent
var _restore_visibility_after_chest: bool = false


func _ready() -> void:
	hide()
	panel.exit_pressed.connect(hide)


func connect_inventory(inventory: InventoryComponent) -> void:
	if is_instance_valid(_bound_inventory):
		_bound_inventory.contents_changed.disconnect(_record_discoveries)
	_bound_inventory = inventory
	inventory.contents_changed.connect(_record_discoveries)
	_record_discoveries()
	panel.bind(inventory)


func suspend_for_chest_transfer() -> void:
	_restore_visibility_after_chest = visible
	panel.unbind()
	hide()


func resume_after_chest_transfer() -> void:
	if _bound_inventory != null:
		panel.bind(_bound_inventory)
	if _restore_visibility_after_chest:
		show_panel()
	_restore_visibility_after_chest = false


func toggle() -> void:
	if visible:
		hide()
	else:
		show_panel()


func show_panel() -> void:
	show()
	panel.refresh_all()


func hide_panel() -> void:
	hide()

func _record_discoveries() -> void:
	PlayerProfile.discover_items(_bound_inventory.get_items())
