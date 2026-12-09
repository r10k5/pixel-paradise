extends Node

signal item_knowledge_changed(item_id: String)

const PROFILE_PATH := "user://profile.cfg"
const SECTION := "player"
const KEY_ID := "player_id"

const FOUND_ITEMS := "found_items"
const ITEM_NAMES := "item_names"
const TASTED_ITEMS := "tasted_items"

var player_id: String = ""
var _profile := ConfigFile.new()


func _ready() -> void:
	_load_or_create()


func _load_or_create() -> void:
	var err := _profile.load(PROFILE_PATH)
	if err == OK:
		player_id = str(_profile.get_value(SECTION, KEY_ID, ""))
	if player_id.is_empty():
		player_id = _generate_id()
		_profile.set_value(SECTION, KEY_ID, player_id)
		_profile.save(PROFILE_PATH)


func _generate_id() -> String:
	return "%d-%08d" % [Time.get_unix_time_from_system(), randi() % 100000000]


func item_alias(item_id: String) -> String:
	return str(_profile.get_value(ITEM_NAMES, item_id, ""))


func item_display_name(item_id: String) -> String:
	var alias := item_alias(item_id)
	return "Неизвестный предмет" if alias.is_empty() else alias


func set_item_alias(item_id: String, alias: String) -> bool:
	var cleaned := alias.strip_edges().replace("\n", " ").replace("\r", " ").left(28)
	if item_id.is_empty() or cleaned.is_empty():
		return false
	var previous := item_alias(item_id)
	if previous == cleaned:
		return true
	_profile.set_value(ITEM_NAMES, item_id, cleaned)
	if _save_knowledge() != OK:
		_profile.set_value(ITEM_NAMES, item_id, previous)
		return false
	item_knowledge_changed.emit(item_id)
	return true


func has_tasted_item(item_id: String) -> bool:
	return bool(_profile.get_value(TASTED_ITEMS, item_id, false))


func learn_item_effects(item_id: String) -> void:
	if has_tasted_item(item_id):
		return
	_profile.set_value(TASTED_ITEMS, item_id, true)
	_profile.set_value(FOUND_ITEMS, item_id, true)
	if _save_knowledge() != OK:
		push_warning("Не удалось сохранить сведения об эффекте предмета.")
	item_knowledge_changed.emit(item_id)


func _save_knowledge() -> Error:
	var temporary := PROFILE_PATH + ".tmp"
	var error := _profile.save(temporary)
	if error != OK:
		return error
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(PROFILE_PATH)
	)


func discovered_item_ids() -> PackedStringArray:
	if _profile.has_section(FOUND_ITEMS):
		return _profile.get_section_keys(FOUND_ITEMS)
	return PackedStringArray()


func discover_items(items: Array[InventoryItem]) -> void:
	var discovered := PackedStringArray()
	for slot in items:
		if not slot.is_empty() and not _profile.has_section_key(FOUND_ITEMS, slot.item.id):
			_profile.set_value(FOUND_ITEMS, slot.item.id, true)
			discovered.append(slot.item.id)
	if discovered.is_empty():
		return
	if _save_knowledge() != OK:
		push_warning("Не удалось сохранить новые записи справочника.")
	for item_id in discovered:
		item_knowledge_changed.emit(item_id)
