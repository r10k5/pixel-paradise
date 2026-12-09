extends Control

signal closed

@onready var root_vbox: VBoxContainer = $MarginContainer/VBoxContainer
@onready var chest_panel: InventoryPanel = $MarginContainer/VBoxContainer/PanelsHBox/ChestPanel
@onready var player_panel: InventoryPanel = $MarginContainer/VBoxContainer/PanelsHBox/PlayerPanel
@onready var container_manager: Control = $MarginContainer/VBoxContainer/ContainerManager
@onready var warning_label: Label = $MarginContainer/VBoxContainer/WarningLabel

var _chest: Chest
var _player: Player

func _ready() -> void:
	visible = false
	chest_panel.set_exit_visible(false)
	player_panel.set_exit_visible(false)
	if container_manager.has_method("setup"):
		container_manager.setup(self, chest_panel, player_panel)
	warning_label.visible = false


func open(chest: Chest, player: Player) -> void:
	if not is_instance_valid(chest) or not is_instance_valid(player) or player.inventory == null:
		return
	_chest = chest
	_player = player
	_player.set_container_open(true)
	var player_inventory := player.inventory
	chest.can_interact = false
	chest_panel.bind(chest.storage, player)
	player_panel.bind(player_inventory)
	if container_manager.has_method("bind_inventories"):
		container_manager.bind_inventories(chest.storage, player_inventory)
	visible = true
	show_warning("")
	chest_panel.refresh_all()
	player_panel.refresh_all()


func close() -> void:
	if not visible:
		return
	visible = false
	container_manager.bind_inventories(null, null)
	chest_panel.unbind()
	player_panel.unbind()
	if is_instance_valid(_chest):
		_chest.can_interact = true
		ChestAuthority.request_close(_chest, _player)
	_chest = null
	_unlock_player()
	closed.emit()


func _exit_tree() -> void:
	_unlock_player()


func _unlock_player() -> void:
	if is_instance_valid(_player):
		_player.set_container_open(false)
	_player = null


func is_showing(chest: Chest) -> bool:
	return visible and _chest == chest


func is_open() -> bool:
	return visible


func _process(_delta: float) -> void:
	if not visible:
		return
	if (not is_instance_valid(_chest) or _chest.is_queued_for_deletion()
			or not is_instance_valid(_player) or _player.is_dead or _player.is_downed()
			or not ChestAuthority.is_in_range(_chest, _player)):
		close()


func show_warning(text: String) -> void:
	if warning_label == null:
		return
	warning_label.text = text
	warning_label.visible = not text.is_empty()
