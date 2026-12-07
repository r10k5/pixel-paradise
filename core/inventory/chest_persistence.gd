class_name ChestPersistence
extends RefCounted


static func save(chest: Chest) -> bool:
	return InventoryPersistence.save_chest(chest)


static func load(chest: Chest) -> bool:
	if chest == null or chest.chest_uid.is_empty():
		return false
	var data: Variant = InventoryPersistence.load_chest(chest.chest_uid)
	if data == null:
		var path := "user://saves/chests/%s.json" % chest.chest_uid
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not data.get("slots") is Array:
		return false
	chest.set_loot_generated(bool(data.get("loot_generated", false)))
	chest.storage.load_from_save_data(data["slots"])
	return true
