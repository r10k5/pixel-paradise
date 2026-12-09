extends Node2D

const TREE = preload("res://statics/tree/tree.tscn")
const VEGETATION_VARIANTS := {
	ChunkEntities.TREE_ID: [
		preload("res://statics/tree/variants/oak.tres"),
		preload("res://statics/tree/variants/tall_tree.tres"),
		preload("res://statics/tree/variants/weeping_willow.tres"),
		preload("res://statics/tree/variants/fir.tres"),
		preload("res://statics/tree/variants/sparse_tree.tres"),
	],
	ChunkEntities.KUST_ID: [
		preload("res://statics/tree/variants/round_bush.tres"),
		preload("res://statics/tree/variants/low_bush.tres"),
		preload("res://statics/tree/variants/grass_bush.tres"),
		preload("res://statics/tree/variants/berry_bush.tres"),
		preload("res://statics/tree/variants/leafy_bush.tres"),
	],
}
const STONE = preload("res://statics/stone/stone.tscn")
const MUSHROOM = preload("res://statics/pick-up-items/mushroom.tscn")
const FOREST_BERRY = preload("res://statics/pick-up-items/forest_berry.tscn")
const SHADOW_GRASS = preload("res://statics/pick-up-items/shadow_grass.tscn")
const OAK_ROOT = preload("res://statics/pick-up-items/oak_root.tscn")
const ELF_TEAR = preload("res://statics/pick-up-items/elf_tear.tscn")
const BOMB_SCENE = preload("res://statics/bomb/bomb.tscn")
const CHEST_SCENE = preload("res://statics/chest/chest.tscn")
const BOMB_ITEM_ID := "item:bomb"

const TILE_SIZE := 16
const MAP_SCALE := 1.5

@onready var player: Player = $Entities/Actors/Player
@onready var actors: Node2D = $Entities/Actors
@onready var survival_hud: CanvasLayer = $UI/SurvivalHUD
@onready var droped_items = $Entities/DropItems
@onready var inventory = $UI/Inventory
@onready var full_inventory: Control = $UI/FullInventory
@onready var chest_transfer_ui: Control = $UI/ChestTransferUI
@onready var chests_container: Node2D = $Entities/Chests
@onready var grass_reference_layer: TileMapLayer = $BiomeGrassTileMap/GrasslandLayer
@onready var world_generator: WorldGenerator = $WorldGenerator
@onready var seed_label: Label = $UI/WorldSeedLabel
@onready var fps_label: Label = $UI/FpsLabel
@onready var day_night: Node2D = $DayNight
@onready var multiverse_manager: Node = $MultiverseManager
@onready var resource_respawn: ResourceRespawnManager = $ResourceRespawnManager

var world_map: WorldMap
var _flora_spawned: Dictionary = {}
var _destroyed_tiles: Dictionary = {}

const MIN_DISTANCE_FROM_WATER_TILES := 1

@export var debug_start_bombs: int = 3

var _respawn_in_progress: bool = false
var _was_in_dying: bool = false

@onready var bombs: Node2D = $Entities/Bombs
@onready var screen_fade: ColorRect = $UI/ScreenFade
@onready var toast_manager: ToastManager = $UI/ToastManager
@onready var dying_overlay: DyingOverlay = $UI/DyingOverlay

var _toast_bridge: GameToastBridge

func _input(event: InputEvent) -> void:
	if _respawn_in_progress or player.is_dead or _is_player_downed():
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			player.scroll_hotbar(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			player.scroll_hotbar(1)
	if event.is_action_pressed("inventory"):
		if chest_transfer_ui.is_open():
			return
		full_inventory.toggle()
	if event.is_action_pressed("interact"):
		if chest_transfer_ui.is_open():
			chest_transfer_ui.close()
		elif not _try_pick_up_nearby():
			_try_interact_chest()
	if event.is_action_pressed("bomb"):
		_try_place_bomb()

func _ready() -> void:
	_reset_destroyed_tiles()
	resource_respawn.setup(
		self,
		_is_destroyed,
		_unmark_destroyed,
		_respawn_resource_at_tile
	)
	inventory.setup(player.inventory, player)
	full_inventory.connect_inventory(player.inventory)
	chest_transfer_ui.closed.connect(_on_chest_transfer_closed)
	var inventory_loaded := InventoryPersistence.load(player.inventory, PlayerProfile.player_id)
	if survival_hud != null and survival_hud.has_method("bind"):
		survival_hud.bind(player.survival)
	if toast_manager != null and player.survival != null:
		_toast_bridge = GameToastBridge.new()
		add_child(_toast_bridge)
		_toast_bridge.bind(toast_manager, player.survival)
	_setup_dying_flow()
	if not inventory_loaded:
		_initialize_starting_inventory()
	world_generator.world_generated.connect(_on_world_generated)
	world_generator.chunk_generated.connect(_on_chunk_generated)

func _process(_delta: float) -> void:
	_update_forest_ambience()
	if fps_label and world_generator.has_method("get_debug_chunk_info"):
		fps_label.text = "FPS: %d  %s" % [
			int(Engine.get_frames_per_second()),
			world_generator.get_debug_chunk_info()
		]

func _update_forest_ambience() -> void:
	if day_night == null or not day_night.has_method("set_forest_darkness"):
		return
	if world_map == null or not world_map.settings.enable_biomes:
		day_night.set_forest_darkness(0.0)
		return
	var tile := grass_reference_layer.local_to_map(grass_reference_layer.to_local(player.global_position))
	var biome := world_map.get_biome(tile)
	var in_forest := biome != null and biome.biome_type == Biome.BiomeType.FOREST
	day_night.set_forest_darkness(1.0 if in_forest else 0.0)

func _on_world_generated(map: WorldMap) -> void:
	world_map = map
	if multiverse_manager != null:
		update_multiverse_label()
		call_deferred("_spawn_nearby_chests")
		return
	player.global_position = world_generator.get_player_spawn()
	if world_generator.has_method("clamp_player_to_world_bounds"):
		world_generator.clamp_player_to_world_bounds()
	_clear_entities()
	_reset_destroyed_tiles()
	_update_seed_label()
	world_generator.force_refresh_chunks_around_player()
	call_deferred("_spawn_nearby_chests")


func prepare_cell_load(_from_cache: bool) -> void:
	_clear_entities()
	_flora_spawned.clear()


func export_cell_state() -> Dictionary:
	return {
		"destroyed_tiles": WorldCellState.copy_destroyed_tiles(_destroyed_tiles),
		"flora_spawned": _flora_spawned.duplicate(true),
		"respawn_timers": resource_respawn.export_timers(),
	}


func import_cell_state(state: WorldCellState) -> void:
	_destroyed_tiles = WorldCellState.copy_destroyed_tiles(state.destroyed_tiles)
	resource_respawn.import_timers(state.respawn_timers)


func update_multiverse_label() -> void:
	if seed_label == null:
		return
	var grid := Vector2i.ZERO
	var world_seed: int = 0
	if world_generator.has_method("get_map_seed"):
		world_seed = world_generator.get_map_seed()
	if multiverse_manager != null and multiverse_manager.has_method("get_current_grid_pos"):
		grid = multiverse_manager.get_current_grid_pos()
	seed_label.text = "Cell (%d,%d) · Universe seed %d" % [grid.x, grid.y, world_seed]


func _update_seed_label() -> void:
	update_multiverse_label()

func _clear_entities() -> void:
	for node in actors.get_children():
		if node == player:
			continue
		node.queue_free()
	for node in droped_items.get_children():
		node.queue_free()
	_flora_spawned.clear()

func _on_chunk_generated(chunk: Vector2i) -> void:
	call_deferred("_spawn_flora_deferred", chunk)

func _spawn_flora_deferred(chunk: Vector2i) -> void:
	if world_map == null or not is_instance_valid(world_generator):
		return
	var ck := ChunkEntities.world_chunk_key(chunk)
	if _flora_spawned.has(ck):
		return
	_flora_spawned[ck] = true

	if world_generator.uses_biome_decorations():
		_spawn_biome_decorations(chunk)
	else:
		var placements := ChunkEntities.get_placements(
			world_generator.get_map_seed(),
			chunk,
			world_generator.chunk_size,
			world_map
		)
		_spawn_placements(chunk, placements)

func _spawn_biome_decorations(chunk: Vector2i) -> void:
	for entry in world_generator.get_placed_decorations(chunk):
		var tile: Vector2i = entry.tile
		if world_generator.is_reserved_for_player(tile):
			continue
		var data: Dictionary = entry.data
		var entity_id: String = data.get("entity_id", "")
		if entity_id.is_empty():
			continue
		if _is_destroyed(entity_id, tile):
			continue
		var scene_path: String = data.get("scene", "")
		if scene_path.is_empty():
			continue
		var packed := load(scene_path) as PackedScene
		if packed == null:
			continue
		_spawn_entity(entity_id, packed, tile, chunk)

func _initialize_starting_inventory() -> void:
	var slots: Array = []
	var remaining_weight := player.inventory.max_weight
	for entry in [
		{"item_id": "item:axe", "count": 1},
		{"item_id": "item:pickaxe", "count": 1},
		{"item_id": BOMB_ITEM_ID, "count": debug_start_bombs},
	]:
		var definition := ItemFactory.get_definition(entry["item_id"])
		if definition == null:
			continue
		var count: int = entry["count"]
		if definition.item_weight > 0.0:
			count = mini(count, floori((remaining_weight + InventoryComponent.WEIGHT_EPSILON) / definition.item_weight))
		while count > 0 and slots.size() < player.inventory.max_slots:
			var stack_count := mini(count, definition.stack_size)
			slots.append({"id": slots.size(), "item_id": definition.id, "count": stack_count})
			remaining_weight -= definition.item_weight * stack_count
			count -= stack_count
	player.inventory.load_from_save_data(slots)
	if not InventoryPersistence.save(player.inventory, PlayerProfile.player_id):
		push_warning("Could not save starting inventory")

func _try_place_bomb() -> void:
	if _respawn_in_progress or player.container_open or player.is_dead or _is_player_downed():
		return
	if not player.inventory.consume_one_by_item_id(BOMB_ITEM_ID):
		return
	var bomb := BOMB_SCENE.instantiate()
	var offset := Vector2(-40.0, 0.0) if player.facing_left else Vector2(40.0, 0.0)
	bombs.add_child(bomb)
	bomb.global_position = player.global_position + offset

func _is_player_downed() -> bool:
	return player != null and player.is_downed()


func _setup_dying_flow() -> void:
	if player.survival == null:
		return
	var stats := player.survival
	stats.dying_countdown_changed.connect(_on_dying_countdown_changed)
	stats.dying_finished.connect(_on_dying_finished)
	stats.state_changed.connect(_on_survival_state_changed)
	if dying_overlay != null:
		dying_overlay.surrender_pressed.connect(_on_surrender_pressed)
	_on_survival_state_changed(stats.current_state)


func _on_dying_countdown_changed(remaining_sec: float) -> void:
	if dying_overlay != null:
		dying_overlay.set_seconds_left(int(ceil(remaining_sec)))


func _on_dying_finished() -> void:
	respawn_player()


func _on_surrender_pressed() -> void:
	respawn_player()


func _on_survival_state_changed(state: SurvivalStats.SurvivalState) -> void:
	if state == SurvivalStats.SurvivalState.DYING:
		_was_in_dying = true
		if dying_overlay != null:
			dying_overlay.show_overlay()
			dying_overlay.set_seconds_left(int(ceil(player.survival.get_dying_time_remaining())))
	elif _was_in_dying:
		_was_in_dying = false
		if dying_overlay != null:
			dying_overlay.hide_overlay()
		if not _respawn_in_progress:
			_restore_player_from_downed(false)


func respawn_player() -> void:
	if _respawn_in_progress:
		return
	if player.survival == null or player.survival.current_state != SurvivalStats.SurvivalState.DYING:
		return
	_respawn_in_progress = true
	if dying_overlay != null:
		dying_overlay.hide_overlay()
	player.survival.revive_to_full()
	_restore_player_from_downed(true)
	if toast_manager != null:
		ToastMessages.show(toast_manager, ToastMessages.player_respawned())
	_respawn_in_progress = false


func _restore_player_from_downed(teleport_to_spawn: bool) -> void:
	player.is_dead = false
	player.set_process(true)
	player.set_process_input(true)
	player.set_physics_process(true)
	var fsm := player.get_node_or_null("FSM") as StateMachine
	if fsm != null:
		fsm.set_process(true)
		fsm.force_change_state("idle_down")
	if teleport_to_spawn and world_generator != null and world_generator.world_map != null:
		player.global_position = world_generator.get_player_spawn()
		if world_generator.has_method("clamp_player_to_world_bounds"):
			world_generator.clamp_player_to_world_bounds()
		world_generator.force_refresh_chunks_around_player()

func _spawn_placements(chunk: Vector2i, placements: Dictionary) -> void:
	var entity_ids := [
		ChunkEntities.TREE_ID,
		ChunkEntities.KUST_ID,
		ChunkEntities.MUSHROOM_ID,
		ChunkEntities.FOREST_BERRY_ID,
		ChunkEntities.SHADOW_GRASS_ID,
		ChunkEntities.OAK_ROOT_ID,
		ChunkEntities.ELF_TEAR_ID,
	]
	for entity_id in entity_ids:
		var scene: PackedScene = _scene_for_entity(entity_id)
		if scene == null:
			continue
		for tile in placements[entity_id]:
			if world_generator.is_reserved_for_player(tile):
				continue
			if _is_near_water(tile):
				continue
			if _is_destroyed(entity_id, tile):
				continue
			_spawn_entity(entity_id, scene, tile, chunk)

func _is_near_water(tile: Vector2i) -> bool:
	var r := MIN_DISTANCE_FROM_WATER_TILES
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if world_map.is_water(tile + Vector2i(dx, dy)):
				return true
	return false

func _scene_for_entity(entity_id: String) -> PackedScene:
	match entity_id:
		ChunkEntities.TREE_ID, ChunkEntities.KUST_ID:
			return TREE
		ChunkEntities.MUSHROOM_ID:
			return MUSHROOM
		ChunkEntities.STONE_ID:
			return STONE
		ChunkEntities.FOREST_BERRY_ID:
			return FOREST_BERRY
		ChunkEntities.SHADOW_GRASS_ID:
			return SHADOW_GRASS
		ChunkEntities.OAK_ROOT_ID:
			return OAK_ROOT
		ChunkEntities.ELF_TEAR_ID:
			return ELF_TEAR
	return null

func _spawn_entity(entity_id: String, scene: PackedScene, tile: Vector2i, chunk: Vector2i) -> Node:
	var node := scene.instantiate()
	var world_pos := grass_reference_layer.to_global(grass_reference_layer.map_to_local(tile))

	if node is BaseEntity:
		node.death.connect(_on_entity_death.bind(entity_id, tile))

	if node is Vegetation:
		var vegetation := node as Vegetation
		if VEGETATION_VARIANTS.has(entity_id):
			var variants: Array = VEGETATION_VARIANTS[entity_id]
			var global_tile := world_map.to_global_tile(tile)
			var index := posmod(hash([world_generator.get_map_seed(), global_tile]), variants.size())
			vegetation.variant = variants[index]
		vegetation.entity_id = entity_id
		vegetation.drop_item.connect(func(item):
			item.global_position = vegetation.global_position
			if item is BaseEntity:
				droped_items.add_child(item)
		)
	var parent: Node = world_generator.get_chunk_entities_parent(chunk)
	parent.add_child(node)
	node.global_position = world_pos

	if node is ResourceNode:
		var resource := node as ResourceNode
		resource.set_spawn_tile(tile)
		resource.harvested.connect(_on_resource_harvested.bind(entity_id, tile))

	return node

func _on_entity_death(entity_id: String, tile: Vector2i) -> void:
	_mark_destroyed(entity_id, tile)

func _on_entity_picked_up(_entity: BaseEntity, entity_id: String, tile: Vector2i) -> void:
	_mark_destroyed(entity_id, tile)

func _reset_destroyed_tiles() -> void:
	_destroyed_tiles = WorldCellState._default_destroyed_tiles()

func _mark_destroyed(entity_id: String, tile: Vector2i) -> void:
	if not _destroyed_tiles.has(entity_id):
		_destroyed_tiles[entity_id] = {}
	_destroyed_tiles[entity_id][ChunkEntities.tile_key(tile)] = true

func _is_destroyed(entity_id: String, tile: Vector2i) -> bool:
	if not _destroyed_tiles.has(entity_id):
		return false
	return _destroyed_tiles[entity_id].has(ChunkEntities.tile_key(tile))


func _unmark_destroyed(entity_id: String, tile: Vector2i) -> void:
	if not _destroyed_tiles.has(entity_id):
		return
	_destroyed_tiles[entity_id].erase(ChunkEntities.tile_key(tile))


func _on_resource_harvested(
	resource_node: ResourceNode,
	entity_id: String,
	tile: Vector2i
) -> void:
	_mark_destroyed(entity_id, tile)
	resource_respawn.schedule(entity_id, tile, resource_node.respawn_seconds)


func _respawn_resource_at_tile(entity_id: String, tile: Vector2i) -> void:
	if world_map == null or _is_destroyed(entity_id, tile):
		return
	var scene := _scene_for_entity(entity_id)
	if scene == null:
		return
	var chunk_size := world_generator.chunk_size
	var chunk := Vector2i(
		int(floor(float(tile.x) / float(chunk_size))),
		int(floor(float(tile.y) / float(chunk_size)))
	)
	_spawn_entity(entity_id, scene, tile, chunk)


func _try_pick_up_nearby() -> bool:
	var nearest: Node2D
	var nearest_distance := INF
	for node in get_tree().get_nodes_in_group(&"world_pickups"):
		if node.is_queued_for_deletion():
			continue
		if node is ResourceNode:
			if not node.overlaps_body(player) or node.item_id.is_empty():
				continue
		elif node is BaseEntity:
			if not node.is_player_in_range():
				continue
		else:
			continue
		var pickup := node as Node2D
		var distance := pickup.global_position.distance_squared_to(player.global_position)
		if distance < nearest_distance:
			nearest = pickup
			nearest_distance = distance
	if nearest is ResourceNode:
		if _show_pickup_toast(nearest.item_id, 1):
			nearest.harvest()
	elif nearest is BaseEntity:
		_on_item_pick_up(nearest)
	return nearest != null


func _show_pickup_toast(item_id: String, count: int) -> bool:
	if player.inventory.add_item_by_id(item_id, count):
		if toast_manager != null:
			ToastMessages.show(toast_manager, ToastMessages.pickup(PlayerProfile.item_display_name(item_id), count))
		return true
	if toast_manager != null:
		ToastMessages.show(toast_manager, ToastMessages.inventory_full())
	return false


func _on_item_pick_up(item: BaseEntity) -> void:
	if not is_instance_valid(item) or item.is_queued_for_deletion():
		return
	var item_id := str(item.id)
	if item_id.is_empty():
		return
	if _show_pickup_toast(item_id, 1):
		item.queue_free()


func get_biome_type_at_position(world_pos: Vector2) -> Biome.BiomeType:
	if world_map == null or grass_reference_layer == null:
		return Biome.BiomeType.GRASSLAND
	var tile := grass_reference_layer.local_to_map(grass_reference_layer.to_local(world_pos))
	var biome := world_map.get_biome(tile)
	if biome == null:
		return Biome.BiomeType.GRASSLAND
	return biome.biome_type


func _spawn_nearby_chests() -> void:
	if not is_instance_valid(player):
		return
	for child in chests_container.get_children():
		if child is Timer:
			continue
		child.queue_free()

	var world_seed := world_generator.get_map_seed()
	var cell: Vector2i = multiverse_manager.get_current_grid_pos() if multiverse_manager != null else Vector2i.ZERO
	var offsets := [Vector2(80, 0), Vector2(-80, 32)]
	for i in range(offsets.size()):
		var chest_position: Vector2 = player.global_position + offsets[i]
		var chest_tile := world_generator.world_to_tile(chest_position)
		if world_generator.is_reserved_for_player(chest_tile) or _is_near_water(chest_tile):
			continue
		var chest := CHEST_SCENE.instantiate() as Chest
		chest.position = chests_container.to_local(chest_position)
		chest.chest_uid = "debug_chest_%d_%d_%d_%d" % [world_seed, cell.x, cell.y, i]
		chest.loot_table_id = "forest_normal"
		chest.loot_seed = world_seed + i
		chest.storage_opened.connect(_on_chest_storage_opened)
		chests_container.add_child(chest)

func _on_chest_storage_opened(chest: Chest) -> void:
	if chest_transfer_ui.is_open():
		if chest_transfer_ui.is_showing(chest):
			return
		chest_transfer_ui.close()
	full_inventory.suspend_for_chest_transfer()
	chest_transfer_ui.open(chest, player)

func _on_chest_transfer_closed() -> void:
	full_inventory.resume_after_chest_transfer()

func _try_interact_chest() -> void:
	var chest := _find_interactable_chest()
	if chest == null or player == null:
		return
	if ChestAuthority.request_open(chest, player):
		_on_chest_storage_opened(chest)

func _find_interactable_chest() -> Chest:
	var closest: Chest = null
	var closest_dist := INF
	for child in chests_container.get_children():
		if not child is Chest:
			continue
		var chest := child as Chest
		if not chest.can_interact or not chest.is_player_in_range():
			continue
		var dist := chest.global_position.distance_squared_to(player.global_position)
		if dist < closest_dist:
			closest_dist = dist
			closest = chest
	return closest
