extends Node
class_name WorldGenerator

signal world_generated(world_map: WorldMap)
signal chunk_generated(chunk: Vector2i)
signal generation_progress(map_image: Image, completed: int, total: int)

const WORLD_CHUNK_SCENE := preload("res://world/world_chunk.tscn")
const CHUNK_ENTITY_HOLDER_SCENE := preload("res://world/chunk_entity_holder.tscn")

const TILE_SIZE := 16
const MAP_SCALE := 1.5
const GRASS_SOURCE_ID := 0
const SAND_SOURCE_ID := 1
const PREVIEW_FRAME_BUDGET_USEC := 12_000
const STREAM_FRAME_BUDGET_USEC := 3_000
const PREVIEW_BIOME_COLORS := {
	Biome.BiomeType.GRASSLAND: Color("#9dab64"),
	Biome.BiomeType.FOREST: Color("#536b42"),
	Biome.BiomeType.DESERT: Color("#dab886"),
	Biome.BiomeType.SNOW: Color("#d7e4dc"),
	Biome.BiomeType.SWAMP: Color("#737f52"),
}
const PREVIEW_WATER_COLOR := Color("#477f9d")

class ChunkBuild:
	var coords: Vector2i
	var node: WorldChunk
	var terrain_row := 0
	var decoration_row := 0
	var used_tiles: Dictionary = {}
	var decorations: Array = []

@export var generation_settings: WorldGenerationSettings
@export var active_chunk_radius: int = 4
@export var chunk_size: int = 32
@export var map_seed: int = 0
@export var pre_generate_before_start: bool = true
@export var limit_world_size: bool = true
@export var world_chunk_radius: int = 10
@export var use_screen_culling: bool = true
@export var auto_generate_on_ready: bool = true

var world_map: WorldMap
var map_image: Image
var _active_grid_pos: Vector2i = Vector2i.ZERO
var _world_seed: int = 0
var _generated_chunks: Dictionary = {}
var _emitted_chunks: Dictionary = {}
var _decoration_generator: DecorationGenerator
var _placed_decorations: Dictionary = {}
var _world_min_chunk: Vector2i = Vector2i.ZERO
var _world_max_chunk: Vector2i = Vector2i.ZERO
var _chunk_nodes: Dictionary = {}
var _entity_holders: Dictionary = {}
var _streaming_chunk: ChunkBuild

@onready var grass_template_root: Node2D = $"../BiomeGrassTileMap"
@onready var grass_reference_layer: TileMapLayer = $"../BiomeGrassTileMap/GrasslandLayer"
@onready var water_tilemap: TileMap = $"../WaterGenerator/TileMap"
@onready var chunks_root: Node2D = $"../Chunks"
@onready var actors: Node2D = $"../Entities/Actors"
@onready var player: Node2D = $"../Entities/Actors/Player"

func _ready() -> void:
	process_physics_priority = 1
	if generation_settings == null:
		generation_settings = WorldGenerationSettings.new()
	grass_template_root.visible = false
	water_tilemap.visible = false
	if auto_generate_on_ready:
		call_deferred("generate_world")


func set_auto_generate_on_ready(enabled: bool) -> void:
	auto_generate_on_ready = enabled


func unload_world() -> void:
	world_map = null
	map_image = null
	_decoration_generator = null
	_generated_chunks.clear()
	_emitted_chunks.clear()
	_placed_decorations.clear()
	_clear_chunk_nodes()


func get_cell_stride_tiles() -> Vector2i:
	var side := (world_chunk_radius * 2 + 1) * chunk_size
	return Vector2i(side, side)


func global_offset_for_grid(grid_pos: Vector2i) -> Vector2i:
	var stride := get_cell_stride_tiles()
	return Vector2i(grid_pos.x * stride.x, grid_pos.y * stride.y)


func get_active_grid_pos() -> Vector2i:
	return _active_grid_pos


func generate_for_cell(grid_pos: Vector2i, universe_seed: int, pregenerate: bool) -> void:
	_active_grid_pos = grid_pos
	_world_seed = universe_seed
	generation_settings.seed = _world_seed
	generation_settings.chunk_size = chunk_size

	world_map = WorldMap.new()
	world_map.global_offset = global_offset_for_grid(grid_pos)
	world_map.generate(0, 0, _world_seed, generation_settings)

	_decoration_generator = DecorationGenerator.new(
		_world_seed,
		generation_settings.global_decoration_multiplier
	)
	_generated_chunks.clear()
	_emitted_chunks.clear()
	_placed_decorations.clear()
	_clear_chunk_nodes()
	_setup_world_bounds()
	if pregenerate:
		await _pregenerate_world()
	world_generated.emit(world_map)
	call_deferred("_apply_camera_limits")


func generate_world() -> void:
	_world_seed = map_seed if map_seed != 0 else generation_settings.seed
	if _world_seed == 0:
		_world_seed = randi()
	generation_settings.seed = _world_seed
	generation_settings.chunk_size = chunk_size

	world_map = WorldMap.new()
	world_map.generate(0, 0, _world_seed, generation_settings)

	_decoration_generator = DecorationGenerator.new(
		_world_seed,
		generation_settings.global_decoration_multiplier
	)
	_generated_chunks.clear()
	_emitted_chunks.clear()
	_placed_decorations.clear()
	_clear_chunk_nodes()
	_setup_world_bounds()
	if pre_generate_before_start:
		await _pregenerate_world()
	world_generated.emit(world_map)
	call_deferred("_apply_camera_limits")
	_ensure_chunks_around_player()

func get_map_seed() -> int:
	return _world_seed

func uses_biome_decorations() -> bool:
	return generation_settings.enable_biomes and generation_settings.enable_decorations

func get_placed_decorations(chunk: Vector2i) -> Array:
	var ck := ChunkEntities.world_chunk_key(chunk)
	if _placed_decorations.has(ck):
		return _placed_decorations[ck]
	return []

func force_refresh_chunks_around_player() -> void:
	_ensure_chunks_around_player()


func get_chunk_entities_parent(chunk: Vector2i) -> Node2D:
	return _get_or_create_entity_holder(chunk)

func _physics_process(_delta: float) -> void:
	if limit_world_size:
		_apply_camera_limits()
		clamp_player_to_world_bounds()


func _process(_delta: float) -> void:
	_ensure_chunks_around_player(Time.get_ticks_usec() + STREAM_FRAME_BUDGET_USEC)

func get_player_spawn() -> Vector2:
	return _tile_to_world(world_map.spawn_tile)


func world_to_tile(world_pos: Vector2) -> Vector2i:
	return _world_to_tile(world_pos)


func tile_to_world(tile: Vector2i) -> Vector2:
	return _tile_to_world(tile)


func get_world_tile_bounds() -> Rect2i:
	if world_map == null:
		return Rect2i()
	var min_tile := Vector2i(
		_world_min_chunk.x * chunk_size,
		_world_min_chunk.y * chunk_size
	)
	var max_tile := Vector2i(
		(_world_max_chunk.x + 1) * chunk_size - 1,
		(_world_max_chunk.y + 1) * chunk_size - 1
	)
	return Rect2i(min_tile, max_tile - min_tile + Vector2i.ONE)


func is_reserved_for_player(tile: Vector2i) -> bool:
	var spawn_offset := (tile - world_map.spawn_tile).abs()
	if spawn_offset.x <= 1 and spawn_offset.y <= 1:
		return true
	return limit_world_size and not get_world_tile_bounds().grow(-2).has_point(tile)


func regenerate() -> void:
	if world_map != null and _world_seed != 0:
		generate_for_cell(_active_grid_pos, _world_seed, pre_generate_before_start)
	else:
		generate_world()

func _world_to_tile(world_pos: Vector2) -> Vector2i:
	return grass_reference_layer.local_to_map(grass_reference_layer.to_local(world_pos))

func _tile_to_world(tile: Vector2i) -> Vector2:
	return grass_reference_layer.to_global(grass_reference_layer.map_to_local(tile))

func _tile_to_chunk(tile: Vector2i) -> Vector2i:
	return Vector2i(
		floori(float(tile.x) / float(chunk_size)),
		floori(float(tile.y) / float(chunk_size))
	)

func _chunk_dist_sq(a: Vector2i, b: Vector2i) -> int:
	var dx := a.x - b.x
	var dy := a.y - b.y
	return dx * dx + dy * dy

func get_world_bounds_rect() -> Rect2:
	if world_map == null:
		return Rect2()
	var min_tile := Vector2i(
		_world_min_chunk.x * chunk_size,
		_world_min_chunk.y * chunk_size
	)
	var max_tile_exclusive := Vector2i(
		(_world_max_chunk.x + 1) * chunk_size,
		(_world_max_chunk.y + 1) * chunk_size
	)
	var half_tile := BiomeLayerConfig.tile_pixel_size(grass_template_root) * 0.5
	var origin := _tile_to_world(min_tile) - half_tile
	var corner := _tile_to_world(max_tile_exclusive) - half_tile
	return Rect2(origin, corner - origin)


func _get_player_camera() -> Camera2D:
	if player == null:
		return null
	return player.get_node_or_null("Camera2D") as Camera2D


func _get_camera_half_extents(cam: Camera2D) -> Vector2:
	var half := Vector2(400, 225)
	if cam != null:
		var vp := get_viewport().get_visible_rect().size
		half = vp * 0.5 / cam.zoom
	return half


func _apply_camera_limits() -> void:
	var cam := _get_player_camera()
	if cam == null:
		return
	if not limit_world_size:
		_clear_camera_limits(cam)
		return
	var limits := get_world_bounds_rect()
	cam.limit_smoothed = false
	cam.limit_left = int(floor(limits.position.x))
	cam.limit_top = int(floor(limits.position.y))
	cam.limit_right = int(ceil(limits.end.x))
	cam.limit_bottom = int(ceil(limits.end.y))


func _clear_camera_limits(cam: Camera2D) -> void:
	cam.limit_left = -1_000_000_000
	cam.limit_top = -1_000_000_000
	cam.limit_right = 1_000_000_000
	cam.limit_bottom = 1_000_000_000


func clamp_player_to_world_bounds() -> void:
	if player == null or world_map == null or not limit_world_size:
		return
	var bounds := get_world_tile_bounds()
	var first := _tile_to_world(bounds.position)
	var last := _tile_to_world(bounds.end - Vector2i.ONE)
	player.global_position = player.global_position.clamp(first, last)


func _chunk_half_extents() -> Vector2i:
	var cam := _get_player_camera()
	var half := _get_camera_half_extents(cam)
	var cell := BiomeLayerConfig.tile_pixel_size(grass_template_root)
	var tiles_half := Vector2(ceil(half.x / cell.x), ceil(half.y / cell.y))
	return Vector2i(
		int(ceil(tiles_half.x / float(chunk_size))) + active_chunk_radius,
		int(ceil(tiles_half.y / float(chunk_size))) + active_chunk_radius
	)

func get_debug_chunk_info() -> String:
	if player == null or world_map == null:
		return ""
	var center := _tile_to_chunk(_world_to_tile(player.global_position))
	var ext := _chunk_half_extents()
	var chunk_line := "Ch %d,%d ±%d,%d" % [center.x, center.y, ext.x, ext.y]
	if not generation_settings.enable_biomes:
		return chunk_line
	return "%s | %s" % [chunk_line, get_debug_biome_info(_world_to_tile(player.global_position))]

func get_debug_biome_info(tile: Vector2i) -> String:
	if world_map == null or not generation_settings.enable_biomes:
		return ""
	var biome := world_map.get_biome(tile)
	if biome == null:
		return ""
	var height := world_map.height_at(tile)
	var moisture := world_map.moisture_at(tile)
	var temp := world_map.temperature_at(tile)
	if generation_settings.use_advanced_generator:
		var cont := world_map.continentalness_at(tile)
		var er := world_map.erosion_at(tile)
		return "%s H:%.2f C:%.2f E:%.2f M:%.2f T:%.2f" % [biome.display_name, height, cont, er, moisture, temp]
	return "%s H:%.2f M:%.2f T:%.2f" % [biome.display_name, height, moisture, temp]

func _ensure_chunks_around_player(deadline_usec: int = 0) -> void:
	if player == null or world_map == null:
		return
	if _streaming_chunk != null:
		if not _advance_chunk_build(_streaming_chunk, deadline_usec):
			return
		var completed := _streaming_chunk.coords
		_streaming_chunk = null
		_emit_chunk_generated_once(completed)
		if deadline_usec != 0:
			return

	var center_chunk := _tile_to_chunk(_world_to_tile(player.global_position))
	var ext := _chunk_half_extents()
	var pending: Array[Vector2i] = []
	for cy in range(center_chunk.y - ext.y, center_chunk.y + ext.y + 1):
		for cx in range(center_chunk.x - ext.x, center_chunk.x + ext.x + 1):
			var chunk := Vector2i(cx, cy)
			if not _is_chunk_allowed(chunk):
				continue
			var chunk_ck := ChunkEntities.world_chunk_key(chunk)
			if _generated_chunks.has(chunk_ck):
				if not _emitted_chunks.has(chunk_ck):
					_emit_chunk_generated_once(chunk)
					if deadline_usec != 0:
						return
				continue
			pending.append(chunk)
	pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _chunk_dist_sq(a, center_chunk) < _chunk_dist_sq(b, center_chunk)
	)
	for chunk in pending:
		_streaming_chunk = _begin_chunk_build(chunk)
		if not _advance_chunk_build(_streaming_chunk, deadline_usec):
			return
		_streaming_chunk = null
		_emit_chunk_generated_once(chunk)
		if deadline_usec != 0:
			return

func _setup_world_bounds() -> void:
	_world_max_chunk = Vector2i(world_chunk_radius, world_chunk_radius)
	_world_min_chunk = -_world_max_chunk
	map_image = null
	if limit_world_size:
		var size := get_world_tile_bounds().size
		map_image = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
		map_image.fill(Color("#222933"))

func _is_chunk_allowed(chunk: Vector2i) -> bool:
	if not limit_world_size:
		return true
	return (
		chunk.x >= _world_min_chunk.x and chunk.x <= _world_max_chunk.x
		and chunk.y >= _world_min_chunk.y and chunk.y <= _world_max_chunk.y
	)

func _pregenerate_world() -> void:
	var pending: Array[Vector2i] = []
	for cy in range(_world_min_chunk.y, _world_max_chunk.y + 1):
		for cx in range(_world_min_chunk.x, _world_max_chunk.x + 1):
			pending.append(Vector2i(cx, cy))
	var center := _tile_to_chunk(world_map.spawn_tile)
	pending.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _chunk_dist_sq(a, center) < _chunk_dist_sq(b, center)
	)
	var show_progress := map_image != null and generation_progress.has_connections()
	if show_progress:
		generation_progress.emit(map_image, 0, pending.size())
		await get_tree().process_frame
	var batch_start := Time.get_ticks_usec()
	var completed := 0
	for chunk in pending:
		var chunk_ck := ChunkEntities.world_chunk_key(chunk)
		if not _generated_chunks.has(chunk_ck):
			_advance_chunk_build(_begin_chunk_build(chunk), 0)
		completed += 1
		if show_progress and (
			completed == pending.size()
			or Time.get_ticks_usec() - batch_start >= PREVIEW_FRAME_BUDGET_USEC
		):
			generation_progress.emit(map_image, completed, pending.size())
			await get_tree().process_frame
			batch_start = Time.get_ticks_usec()
	# В прегене не спавним сущности для всего мира сразу — это и даёт просадки FPS.

func _emit_chunk_generated_once(chunk: Vector2i) -> void:
	var chunk_ck := ChunkEntities.world_chunk_key(chunk)
	if _emitted_chunks.has(chunk_ck):
		return
	_emitted_chunks[chunk_ck] = true
	chunk_generated.emit(chunk)

func _clear_chunk_nodes() -> void:
	_streaming_chunk = null
	for child in chunks_root.get_children():
		child.queue_free()
	_chunk_nodes.clear()
	for key in _entity_holders.keys():
		var holder: Node = _entity_holders[key]
		if is_instance_valid(holder):
			holder.queue_free()
	_entity_holders.clear()


func _get_or_create_world_chunk(chunk: Vector2i) -> WorldChunk:
	var ck := ChunkEntities.world_chunk_key(chunk)
	if _chunk_nodes.has(ck):
		return _chunk_nodes[ck] as WorldChunk
	var node := WORLD_CHUNK_SCENE.instantiate() as WorldChunk
	node.cull_when_off_screen = use_screen_culling
	chunks_root.add_child(node)
	node.configure(chunk, chunk_size, grass_template_root, water_tilemap)
	_chunk_nodes[ck] = node
	return node


func _get_or_create_entity_holder(chunk: Vector2i) -> ChunkEntityHolder:
	var ck := ChunkEntities.world_chunk_key(chunk)
	if _entity_holders.has(ck):
		return _entity_holders[ck] as ChunkEntityHolder
	var holder := CHUNK_ENTITY_HOLDER_SCENE.instantiate() as ChunkEntityHolder
	holder.cull_when_off_screen = use_screen_culling
	actors.add_child(holder)
	holder.configure(chunk, chunk_size, grass_template_root)
	_entity_holders[ck] = holder
	return holder


func _begin_chunk_build(chunk: Vector2i) -> ChunkBuild:
	var build := ChunkBuild.new()
	build.coords = chunk
	build.node = _get_or_create_world_chunk(chunk)
	build.node.hide()
	return build

func _advance_chunk_build(build: ChunkBuild, deadline_usec: int) -> bool:
	while build.terrain_row < chunk_size:
		if deadline_usec != 0 and Time.get_ticks_usec() >= deadline_usec:
			return false
		_paint_chunk_row(build, build.terrain_row)
		build.terrain_row += 1
	if uses_biome_decorations():
		var spacing := generation_settings.decoration_spacing_tiles
		var margin := DecorationGenerator.chunk_neighbor_margin(spacing)
		while build.decoration_row < chunk_size + margin * 2:
			if deadline_usec != 0 and Time.get_ticks_usec() >= deadline_usec:
				return false
			_generate_decoration_row(build, build.decoration_row - margin, margin, spacing)
			build.decoration_row += 1
	var chunk_ck := ChunkEntities.world_chunk_key(build.coords)
	if not build.decorations.is_empty():
		_placed_decorations[chunk_ck] = build.decorations
	_get_or_create_entity_holder(build.coords)
	_generated_chunks[chunk_ck] = true
	build.node.show()
	return true

func _paint_chunk_row(build: ChunkBuild, row: int) -> void:
	var origin := build.coords * chunk_size
	var preview_origin := (build.coords - _world_min_chunk) * chunk_size
	var water_start := -1
	for x in range(chunk_size):
		var local := Vector2i(x, row)
		var world_tile := origin + local
		var biome := BiomeLayerConfig.biome_type_for_tile(world_map, world_tile)
		var is_water := world_map.is_water(world_tile)
		_paint_ground_tile(build.node.biome_terrain, world_tile, local, biome, is_water)
		if map_image != null:
			var color: Color = (
				PREVIEW_WATER_COLOR if is_water
				else PREVIEW_BIOME_COLORS.get(biome, PREVIEW_BIOME_COLORS[Biome.BiomeType.GRASSLAND])
			)
			if x == 0 or row == 0:
				color = color.darkened(0.16)
			map_image.set_pixelv(preview_origin + local, color)
		if is_water:
			_paint_water_tile(build.node.water_tilemap, world_tile, local, GRASS_SOURCE_ID)
			if water_start == -1:
				water_start = x
		elif water_start != -1:
			build.node.add_water_collision(Vector2i(water_start, row), x - water_start)
			water_start = -1
	if water_start != -1:
		build.node.add_water_collision(Vector2i(water_start, row), chunk_size - water_start)

func _generate_decoration_row(build: ChunkBuild, row: int, margin: int, spacing: int) -> void:
	var origin := build.coords * chunk_size
	for x in range(-margin, chunk_size + margin):
		var tile := origin + Vector2i(x, row)
		var biome := world_map.get_biome(tile)
		if biome == null:
			continue
		var decor := _decoration_generator.should_place_decoration(
			tile, biome, world_map, build.used_tiles
		)
		if decor.is_empty():
			continue
		var block_spacing := DecorationGenerator.spacing_for_biome(biome, spacing)
		DecorationGenerator.mark_blocked(build.used_tiles, tile, block_spacing)
		if x >= 0 and x < chunk_size and row >= 0 and row < chunk_size:
			build.decorations.append({"tile": tile, "data": decor})

func _paint_ground_tile(
	terrain_root: Node2D, world_tile: Vector2i, local_tile: Vector2i,
	biome_type: Biome.BiomeType, is_water: bool
) -> void:
	var layer := BiomeLayerConfig.get_layer(terrain_root, biome_type)
	if layer == null:
		return
	if biome_type == Biome.BiomeType.DESERT and not is_water:
		layer.set_cell(local_tile, SAND_SOURCE_ID, GrassTiles.BIOME_SAND, 0)
	else:
		layer.set_cell(local_tile, GRASS_SOURCE_ID, world_map.get_grass_atlas(world_tile), 0)

func _paint_water_tile(tilemap: TileMap, world_tile: Vector2i, local_tile: Vector2i, source_id: int) -> void:
	var tile_type = WaterTiles.get_tile_from_world_map(world_map, world_tile)
	if tile_type == null:
		return
	var atlas: Vector2i = WaterTiles.tile_type_to_atlas(tile_type)
	tilemap.set_cell(0, local_tile, source_id, atlas)
