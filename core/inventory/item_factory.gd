class_name ItemFactory
extends RefCounted

## Загружаем базовый скрипт предметов до сцен, чтобы `extends PickupItem` всегда резолвился.
const _PICKUP_ITEM_SCRIPT := preload("res://statics/pick-up-items/items/pickup_item.gd")

const SCENE_PATHS: Dictionary = {
	"item:forest_berry": "res://statics/pick-up-items/items/forest_berry_item.tscn",
	"item:shadow_grass": "res://statics/pick-up-items/items/shadow_grass_item.tscn",
	"item:oak_root": "res://statics/pick-up-items/items/oak_root_item.tscn",
	"item:elf_tear": "res://statics/pick-up-items/items/elf_tear_item.tscn",
	"item:mushroom": "res://statics/pick-up-items/items/mushroom_item.tscn",
	"item:log": "res://statics/drop/log.tscn",
	"item:bomb": "res://statics/bomb/bomb_item.tscn",
	"item:axe": "res://statics/tools/axe_base.tscn",
	"item:pickaxe": "res://statics/tools/pickaxe_base.tscn",
}

static var _scene_cache: Dictionary = {}


static func create(item_id: String) -> BaseEntity:
	var path: String = SCENE_PATHS.get(item_id, "")
	if path.is_empty():
		push_warning("ItemFactory: unknown item_id %s" % item_id)
		return null
	if not _scene_cache.has(item_id):
		var packed: PackedScene = load(path) as PackedScene
		if packed == null:
			push_error("ItemFactory: failed to load scene %s" % path)
			return null
		_scene_cache[item_id] = packed
	var scene: PackedScene = _scene_cache[item_id]
	var entity := scene.instantiate() as BaseEntity
	PickupIcons.apply_to_item(entity, item_id)
	return entity


static func has_item(item_id: String) -> bool:
	return SCENE_PATHS.has(item_id)


static func registered_ids() -> Array:
	return SCENE_PATHS.keys()


class Definition extends RefCounted:
	var id: String
	var title: String
	var texture: Texture2D
	var stack_size: int
	var item_weight: float
	var hunger_restore: float
	var stamina_restore: float
	var hp_restore: float

	func _init(entity: BaseEntity) -> void:
		id = str(entity.id)
		title = str(entity.title)
		texture = entity.texture as Texture2D
		stack_size = maxi(1, entity.stack_size)
		item_weight = maxf(0.0, entity.item_weight)
		if entity is PickupItem:
			hunger_restore = entity.hunger_restore
			stamina_restore = entity.stamina_restore
			hp_restore = entity.hp_restore


static var _definitions: Dictionary = {}


static func get_definition(item_id: String) -> Definition:
	if not _definitions.has(item_id):
		var entity := create(item_id)
		if entity == null:
			return null
		_definitions[item_id] = Definition.new(entity)
		entity.free()
	return _definitions[item_id]
