class_name InventoryComponent
extends Node

@export var max_slots: int = 50
@export var max_weight: float = 100.0

signal item_drop(item: ItemFactory.Definition, count: int)
signal item_add(item: InventoryItem)
signal contents_changed
signal weight_changed(current_weight: float, max_weight_limit: float)

const WEIGHT_EPSILON := 0.0001

var _items: Array[InventoryItem] = []
var _revision: int = 0


func _ready() -> void:
	_init_slots()


func _init_slots() -> void:
	_items.clear()
	for id in range(max_slots):
		var slot := InventoryItem.new()
		slot.id = id
		_items.append(slot)


func is_valid_slot(id: int) -> bool:
	return id >= 0 and id < _items.size()


func get_item(id: int) -> InventoryItem:
	return _items[id] if is_valid_slot(id) else null


func get_items() -> Array[InventoryItem]:
	return _items.duplicate()


func get_total_weight() -> float:
	var total := 0.0
	for slot in _items:
		if not slot.is_empty():
			total += slot.item.item_weight * slot.count
	return total


func _set_slot(slot: InventoryItem, item: ItemFactory.Definition, count: int) -> void:
	_revision += 1
	slot.revision = _revision
	slot.item = item if count > 0 else null
	slot.count = count


func _notify(ids: Array[int]) -> void:
	for id in ids:
		item_add.emit(_items[id])
	weight_changed.emit(get_total_weight(), max_weight)
	contents_changed.emit()


func _allows_weight_change(delta: float) -> bool:
	return delta <= 0.0 or get_total_weight() + delta <= max_weight + WEIGHT_EPSILON


func _units_by_weight(item: ItemFactory.Definition, requested: int) -> int:
	if item.item_weight <= 0.0:
		return requested
	var available := maxf(0.0, max_weight + WEIGHT_EPSILON - get_total_weight())
	return mini(requested, floori(available / item.item_weight))


func add_item_by_id(item_id: String, count: int = 1) -> bool:
	return _add_definition(ItemFactory.get_definition(item_id), count)


func add_item_stack(item: BaseEntity, count: int) -> bool:
	if not is_instance_valid(item):
		return false
	return _add_definition(ItemFactory.Definition.new(item), count)


func add_item(item: BaseEntity) -> bool:
	return add_item_stack(item, 1)


func _add_definition(item: ItemFactory.Definition, count: int) -> bool:
	if item == null or count <= 0 or _units_by_weight(item, count) < count:
		return false
	var targets: Array[InventoryItem] = []
	var capacity := 0
	for slot in _items:
		if not slot.is_empty() and slot.item.id == item.id and slot.count < item.stack_size:
			targets.append(slot)
			capacity += item.stack_size - slot.count
	for slot in _items:
		if capacity >= count:
			break
		if slot.is_empty():
			targets.append(slot)
			capacity += item.stack_size
	if capacity < count:
		return false
	var changed: Array[int] = []
	var snapshots := {}
	var remaining := count
	for slot in targets:
		var added := mini(remaining, item.stack_size - slot.count)
		_remember(snapshots, slot)
		_set_slot(slot, item, slot.count + added)
		changed.append(slot.id)
		remaining -= added
		if remaining == 0:
			break
	if not _persist_player_change(snapshots):
		return false
	_notify(changed)
	return true


func consume_one_by_item_id(item_id: String) -> bool:
	for slot in _items:
		if not slot.is_empty() and slot.item.id == item_id:
			return consume_one_at(slot.id)
	return false


func consume_one_at(slot_id: int) -> bool:
	var slot := get_item(slot_id)
	if slot == null or slot.is_empty():
		return false
	var snapshots := {}
	_remember(snapshots, slot)
	_set_slot(slot, slot.item, slot.count - 1)
	if not InventoryPersistence.commit_transfer(self, self):
		_restore(snapshots)
		return false
	_notify([slot_id])
	return true


func remove_item(id: int) -> bool:
	var slot := get_item(id)
	if slot == null or slot.is_empty():
		return false
	var snapshots := {}
	_remember(snapshots, slot)
	_set_slot(slot, null, 0)
	if not _persist_player_change(snapshots):
		return false
	_notify([id])
	return true


func swap_items(source_id: int, target_id: int) -> bool:
	return transfer_between(self, source_id, self, target_id)


func try_move_stack_to(other: InventoryComponent, item_id: String, count: int) -> int:
	if item_id.is_empty() or count <= 0:
		return count
	return count - int(_move_matching(other, item_id, count)["moved_count"])


func move_all_matching(other: InventoryComponent, item_id: String = "") -> Dictionary:
	return _move_matching(other, item_id, -1)


func move_slot_to(other: InventoryComponent, slot_id: int) -> bool:
	if not is_valid_slot(slot_id):
		return false
	return _move_matching(other, "", -1, slot_id)["moved_count"] > 0


func _move_matching(other: InventoryComponent, item_id: String, limit: int, source_id: int = -1) -> Dictionary:
	var result := {"partial": false, "moved_stacks": 0, "moved_count": 0, "save_failed": false}
	if not is_instance_valid(other) or other == self:
		return result
	var source_changes: Array[int] = []
	var target_changes: Array[int] = []
	var snapshots := {}
	var remaining := limit
	for source in _items:
		if source_id >= 0 and source.id != source_id:
			continue
		if remaining == 0:
			break
		if source.is_empty() or (not item_id.is_empty() and source.item.id != item_id):
			continue
		var requested := source.count if remaining < 0 else mini(source.count, remaining)
		var capacity := other._units_by_weight(source.item, requested)
		var left := capacity
		for merge in [true, false]:
			for target in other._items:
				if left == 0:
					break
				if merge:
					if target.is_empty() or target.item.id != source.item.id:
						continue
				elif not target.is_empty():
					continue
				var units := mini(left, source.item.stack_size - target.count)
				if units <= 0:
					continue
				_remember(snapshots, source)
				_remember(snapshots, target)
				other._set_slot(target, source.item, target.count + units)
				_set_slot(source, source.item, source.count - units)
				left -= units
				if not target_changes.has(target.id):
					target_changes.append(target.id)
		var moved := capacity - left
		if moved > 0:
			source_changes.append(source.id)
			result["moved_stacks"] += 1
			result["moved_count"] += moved
			if remaining > 0:
				remaining -= moved
		if moved < requested:
			result["partial"] = true
	if source_changes.is_empty():
		return result
	if not InventoryPersistence.commit_transfer(self, other):
		_restore(snapshots)
		return {"partial": true, "moved_stacks": 0, "moved_count": 0, "save_failed": true}
	_notify(source_changes)
	other._notify(target_changes)
	return result


func _persist_player_change(snapshots: Dictionary) -> bool:
	if not get_parent() is Player or InventoryPersistence.save(self, PlayerProfile.player_id):
		return true
	_restore(snapshots)
	push_warning("Player inventory save failed")
	return false


static func _remember(snapshots: Dictionary, slot: InventoryItem) -> void:
	if not snapshots.has(slot):
		snapshots[slot] = [slot.item, slot.count, slot.revision]


static func _restore(snapshots: Dictionary) -> void:
	for slot: InventoryItem in snapshots:
		var before: Array = snapshots[slot]
		slot.item = before[0]
		slot.count = before[1]
		slot.revision = before[2]


static func transfer_between(
	from_inventory: InventoryComponent,
	from_id: int,
	to_inventory: InventoryComponent,
	to_id: int
) -> bool:
	if not is_instance_valid(from_inventory) or not is_instance_valid(to_inventory):
		return false
	var source := from_inventory.get_item(from_id)
	var target := to_inventory.get_item(to_id)
	if source == null or target == null or source == target or source.is_empty():
		return false

	var snapshots := {}
	_remember(snapshots, source)
	_remember(snapshots, target)
	var same_inventory := from_inventory == to_inventory
	var source_definition := source.item
	var source_count := source.count
	var space := source_definition.stack_size - target.count
	if target.is_empty() or (target.item.id == source_definition.id and space > 0):
		var units := mini(source_count, space)
		if not same_inventory:
			units = to_inventory._units_by_weight(source_definition, units)
		if units <= 0 or (target.is_empty() and units < source_count):
			return false
		to_inventory._set_slot(target, source_definition, target.count + units)
		from_inventory._set_slot(source, source_definition, source_count - units)
	else:
		var delta := source_definition.item_weight * source_count - target.item.item_weight * target.count
		if not same_inventory and not (
			from_inventory._allows_weight_change(-delta) and to_inventory._allows_weight_change(delta)
		):
			return false
		from_inventory._set_slot(source, target.item, target.count)
		to_inventory._set_slot(target, source_definition, source_count)

	if not InventoryPersistence.commit_transfer(from_inventory, to_inventory):
		_restore(snapshots)
		return false
	if same_inventory:
		from_inventory._notify([from_id, to_id])
	else:
		from_inventory._notify([from_id])
		to_inventory._notify([to_id])
	return true


func drop_item(id: int, count: int) -> bool:
	var slot := get_item(id)
	if slot == null or slot.is_empty() or count <= 0:
		return false
	var item := slot.item
	var dropped := mini(count, slot.count)
	var snapshots := {}
	_remember(snapshots, slot)
	_set_slot(slot, item, slot.count - dropped)
	if not _persist_player_change(snapshots):
		return false
	item_drop.emit(item, dropped)
	_notify([id])
	return true


func to_save_data() -> Array:
	var slots: Array = []
	for slot in _items:
		if not slot.is_empty():
			slots.append({"id": slot.id, "item_id": slot.item.id, "count": slot.count})
	return slots


func load_from_save_data(slots: Array) -> void:
	_init_slots()
	var ids: Array[int] = []
	for slot in _items:
		ids.append(slot.id)
		_set_slot(slot, null, 0)
	for entry in slots:
		if not entry is Dictionary:
			continue
		var slot := get_item(int(entry.get("id", -1)))
		var count := int(entry.get("count", 1))
		if slot == null or count <= 0:
			continue
		var item := ItemFactory.get_definition(str(entry.get("item_id", "")))
		if item != null:
			# Preserve stacks from older saves even if the configured limit changed.
			_set_slot(slot, item, count)
	_notify(ids)
