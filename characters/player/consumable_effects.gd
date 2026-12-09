class_name ConsumableEffects
extends RefCounted


static func try_use_selected(player: Player) -> bool:
	if not is_instance_valid(player):
		return false
	return try_use_slot(player, player.inventory, player.selected_hotbar_slot)


static func try_use_slot(player: Player, inventory: InventoryComponent, slot_id: int) -> bool:
	if (not is_instance_valid(player) or player.survival == null
			or player.is_dead or player.is_downed() or not is_instance_valid(inventory)):
		return false
	if inventory != player.inventory:
		var chest := inventory.get_parent() as Chest
		if (chest == null or chest.is_queued_for_deletion() or chest.storage != inventory
				or not player.container_open or chest.state != Chest.ChestState.OPEN
				or not ChestAuthority.is_in_range(chest, player)):
			return false
	var slot_item := inventory.get_item(slot_id)
	if slot_item == null or slot_item.is_empty():
		return false
	var item := slot_item.item
	if not item.is_consumable or item.effects.is_empty():
		return false
	if not inventory.consume_one_at(slot_id):
		return false
	for effect in item.effects:
		_apply(player, effect, item.effects[effect])
	PlayerProfile.learn_item_effects(item.id)
	return true


static func _apply(player: Player, effect: PickupItem.Effect, amount: float) -> void:
	match effect:
		PickupItem.Effect.HUNGER:
			SurvivalAuthority.restore_hunger(player, amount)
		PickupItem.Effect.STAMINA:
			SurvivalAuthority.restore_stamina(player, amount)
		PickupItem.Effect.HP:
			if amount > 0.0:
				SurvivalAuthority.heal(player, amount)
			else:
				SurvivalAuthority.apply_damage(player, -amount, "consumable")
