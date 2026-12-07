extends BaseEntity
class_name PickupItem

enum Effect { HUNGER, STAMINA, HP }

@export var is_consumable: bool = false

@export var hunger_restore: float = 0.0
@export var stamina_restore: float = 0.0
@export var hp_restore: float = 0.0


func get_effects() -> Dictionary[Effect, float]:
	var values: Dictionary[Effect, float] = {
		Effect.HUNGER: hunger_restore,
		Effect.STAMINA: stamina_restore,
		Effect.HP: hp_restore,
	}
	var effects: Dictionary[Effect, float] = {}
	for effect in values:
		var amount: float = values[effect]
		if is_finite(amount) and amount != 0.0:
			effects[effect] = amount
	return effects


func _configure(p_id: String, p_title: String, p_stack: int, p_weight: float) -> void:
	id = p_id
	title = p_title
	stack_size = p_stack
	item_weight = p_weight
	max_health = 1
	health = 1
	can_be_destroyed = false
	pick_up_trigger = PickUpTrigger.None
	effects = []
	effects_can_be_applied = {}
	texture = PickupIcons.get_texture(p_id)
