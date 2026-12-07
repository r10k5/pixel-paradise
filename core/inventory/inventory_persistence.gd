class_name InventoryPersistence
extends RefCounted

const SAVE_VERSION := 1


static func _path(player_id: String) -> String:
	return "user://saves/%s/containers.json" % player_id


static func _read(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	return JSON.parse_string(file.get_as_text())


static func load(inventory: InventoryComponent, player_id: String) -> bool:
	var path := _path(player_id)
	if not FileAccess.file_exists(path):
		path = "user://saves/%s/inventory.json" % player_id
	var data: Variant = _read(path)
	if data is Dictionary and data.get("slots") is Array:
		inventory.load_from_save_data(data["slots"])
		return true
	return false


static func load_chest(chest_uid: String) -> Variant:
	var data: Variant = _read(_path(PlayerProfile.player_id))
	if data is Dictionary and data.get("chests") is Dictionary:
		return data["chests"].get(chest_uid)
	return null


static func save(inventory: InventoryComponent, player_id: String) -> bool:
	if not is_instance_valid(inventory):
		return false
	return _commit(player_id, inventory.to_save_data(), {})


static func save_chest(chest: Chest) -> bool:
	if not is_instance_valid(chest) or chest.chest_uid.is_empty():
		return false
	return _commit(PlayerProfile.player_id, null, {chest.chest_uid: _chest_snapshot(chest)})


static func commit_transfer(source: InventoryComponent, target: InventoryComponent) -> bool:
	var changes := {}
	var player_slots: Variant = null
	var inventories := [source] if source == target else [source, target]
	for inventory in inventories:
		var owner_node: Node = inventory.get_parent()
		if owner_node is Player:
			player_slots = inventory.to_save_data()
		elif owner_node is Chest and not owner_node.chest_uid.is_empty():
			changes[owner_node.chest_uid] = _chest_snapshot(owner_node)
	return _commit(PlayerProfile.player_id, player_slots, changes)


static func _chest_snapshot(chest: Chest) -> Dictionary:
	return {"loot_generated": chest.loot_generated, "slots": chest.storage.to_save_data()}


static func _commit(player_id: String, player_slots: Variant, changes: Dictionary) -> bool:
	if player_slots == null and changes.is_empty():
		return true
	if player_id.is_empty():
		return false

	var path := _path(player_id)
	var data: Dictionary = {"version": SAVE_VERSION, "chests": {}}
	if FileAccess.file_exists(path):
		var previous: Variant = _read(path)
		if (not previous is Dictionary or previous.get("version") != SAVE_VERSION
				or not previous.get("chests") is Dictionary):
			push_error("Cannot read container snapshot: %s" % path)
			return false
		data = previous
	elif player_slots == null:
		var legacy: Variant = _read("user://saves/%s/inventory.json" % player_id)
		if legacy is Dictionary and legacy.get("slots") is Array:
			data["slots"] = legacy["slots"]
	if player_slots != null:
		data["slots"] = player_slots
	data["chests"].merge(changes, true)
	return _write_snapshot(path, data)


static func _write_snapshot(path: String, data: Dictionary) -> bool:
	var directory := ProjectSettings.globalize_path(path.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(JSON.stringify(data))
	file.flush()
	var error := file.get_error()
	file.close()
	if not written or error != OK:
		return false
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path)
	) == OK
