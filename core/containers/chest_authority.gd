class_name ChestAuthority
extends RefCounted

enum BulkMode { ALL, SIMILAR }

const MAX_INTERACT_DISTANCE := 80.0


static func request_open(chest: Chest, player: Player) -> bool:
	if not is_instance_valid(chest) or not is_instance_valid(player):
		return false
	if player.is_dead or player.is_downed() or not is_in_range(chest, player):
		return false
	if chest.state == Chest.ChestState.OPEN:
		return true
	_fill_loot_if_needed(chest, player)
	chest.open_storage()
	return true


static func request_close(chest: Chest, _player: Player) -> void:
	if not is_instance_valid(chest):
		return
	chest.close_storage()


static func request_bulk_move(
	from_inv: InventoryComponent,
	to_inv: InventoryComponent,
	mode: BulkMode,
	item_id_filter: String = ""
) -> ChestTransferResult:
	var result := ChestTransferResult.new()
	if not is_instance_valid(from_inv) or not is_instance_valid(to_inv):
		result.message = "Invalid inventory"
		return result
	var filter_id := ""
	if mode == BulkMode.SIMILAR:
		if item_id_filter.is_empty():
			result.message = "Выберите предмет в сетке"
			return result
		filter_id = item_id_filter
	var dict := from_inv.move_all_matching(to_inv, filter_id)
	result.partial = dict.get("partial", false)
	result.moved_stacks = dict.get("moved_stacks", 0)
	if dict.get("save_failed", false):
		result.message = "Не удалось сохранить перенос"
	elif result.partial:
		result.message = "Не всё поместилось"
	return result


static func request_direct_deposit(
	chest: Chest,
	player_inv: InventoryComponent,
	slot_id: int,
	player: Player
) -> bool:
	if not is_instance_valid(chest) or not is_instance_valid(player_inv) or not is_instance_valid(player):
		return false
	if not is_in_range(chest, player):
		return false
	if player.is_dead or player.is_downed() or player.inventory != player_inv or not is_instance_valid(chest.storage):
		return false
	return player_inv.move_slot_to(chest.storage, slot_id)


static func is_in_range(chest: Chest, player: Player) -> bool:
	if not is_instance_valid(chest) or not is_instance_valid(player):
		return false
	if player in chest.entities_near:
		return true
	return chest.global_position.distance_to(player.global_position) <= MAX_INTERACT_DISTANCE


static func _fill_loot_if_needed(chest: Chest, _player: Player) -> void:
	if chest.loot_table_id.is_empty() or chest.loot_generated:
		return
	if not _storage_is_empty(chest.storage):
		chest.set_loot_generated(true)
		return
	var biome_type := chest.default_biome
	var main := chest.get_tree().current_scene
	if main != null and main.has_method("get_biome_type_at_position"):
		biome_type = main.get_biome_type_at_position(chest.global_position)
	LootGenerator.fill_chest(chest.storage, chest.loot_table_id, chest.loot_seed, biome_type, chest.loot_difficulty)
	chest.set_loot_generated(true)
	ChestPersistence.save(chest)


static func _storage_is_empty(storage: InventoryComponent) -> bool:
	for slot_item in storage.get_items():
		if not slot_item.is_empty():
			return false
	return true
