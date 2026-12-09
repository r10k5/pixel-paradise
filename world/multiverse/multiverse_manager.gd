extends Node

signal cell_loaded(grid_pos: Vector2i, state: WorldCellState)

@export var multiverse_grid_radius: int = 1
@export var fade_duration: float = 0.45
@export var base_seed: int = 0

var _current_grid_pos: Vector2i = Vector2i.ZERO
var _cell_cache: Dictionary = {}
var _transitioning: bool = false
@onready var world_generator: WorldGenerator = $"../WorldGenerator"
@onready var main: Node2D = $".."
@onready var player: CharacterBody2D = $"../Entities/Actors/Player"
@onready var screen_fade: ColorRect = $"../UI/ScreenFade"


func _ready() -> void:
	process_physics_priority = 2
	if screen_fade != null:
		screen_fade.fade_duration = fade_duration
	call_deferred("_start_multiverse")


func _start_multiverse() -> void:
	if world_generator.has_method("set_auto_generate_on_ready"):
		world_generator.auto_generate_on_ready = false
	_ensure_universe_seed()
	load_cell(Vector2i.ZERO, Vector2i.ZERO, true)


func get_current_grid_pos() -> Vector2i:
	return _current_grid_pos


func can_transition_to(offset: Vector2i) -> bool:
	var target := _current_grid_pos + offset
	return (
		absi(offset.x) + absi(offset.y) == 1
		and absi(target.x) <= multiverse_grid_radius
		and absi(target.y) <= multiverse_grid_radius
	)


func _ensure_universe_seed() -> void:
	if base_seed == 0:
		base_seed = randi()


func _physics_process(_delta: float) -> void:
	if _transitioning or world_generator.world_map == null:
		return
	if _is_player_dying():
		return
	_check_edge_transition()


func _is_player_dying() -> bool:
	if player == null:
		return false
	var survival := player.get_node_or_null("SurvivalStats") as SurvivalStats
	if survival == null:
		return false
	return survival.current_state == SurvivalStats.SurvivalState.DYING


func _check_edge_transition() -> void:
	var bounds := world_generator.get_world_tile_bounds()
	var first := world_generator.tile_to_world(bounds.position)
	var last := world_generator.tile_to_world(bounds.end - Vector2i.ONE)
	var pos := player.global_position
	if pos.x <= first.x and player.velocity.x < 0.0:
		request_transition(Vector2i.LEFT)
	elif pos.x >= last.x and player.velocity.x > 0.0:
		request_transition(Vector2i.RIGHT)
	if _transitioning:
		return
	if pos.y <= first.y and player.velocity.y < 0.0:
		request_transition(Vector2i.UP)
	elif pos.y >= last.y and player.velocity.y > 0.0:
		request_transition(Vector2i.DOWN)


func request_transition(edge: Vector2i) -> void:
	if _transitioning or _is_player_dying() or not can_transition_to(edge):
		return
	var exit_tile := world_generator.world_to_tile(player.global_position)
	var stride := world_generator.get_cell_stride_tiles()
	var entry_tile := exit_tile - edge * (stride - Vector2i.ONE)
	# Both zones sample the same world coordinates, including just across the seam.
	var destination := entry_tile + edge * stride
	if not world_generator.world_map.has_dry_landing(destination):
		return
	_transitioning = true
	_run_transition(edge, entry_tile)


func _run_transition(edge: Vector2i, entry_tile: Vector2i) -> void:
	var previous_process_mode := player.process_mode
	player.process_mode = Node.PROCESS_MODE_DISABLED
	player.velocity = Vector2.ZERO
	await screen_fade.await_fade_out()
	save_current_cell()
	world_generator.unload_world()
	var target := _current_grid_pos + edge
	await load_cell(target, entry_tile, false)
	await screen_fade.await_fade_in()
	player.process_mode = previous_process_mode
	_transitioning = false


func save_current_cell() -> void:
	if world_generator.world_map == null:
		return
	var state := _build_state_from_session(_current_grid_pos)
	state.player_tile = world_generator.world_to_tile(player.global_position)
	_cell_cache[WorldCellState.grid_key(_current_grid_pos)] = state


func _build_state_from_session(grid_pos: Vector2i) -> WorldCellState:
	var state := WorldCellState.new()
	state.grid_pos = grid_pos
	state.world_seed = world_generator.get_map_seed()
	state.spawn_tile = world_generator.world_map.spawn_tile
	state.player_tile = world_generator.world_to_tile(player.global_position)
	if main.has_method("export_cell_state"):
		var exported: Dictionary = main.export_cell_state()
		state.destroyed_tiles = exported.get("destroyed_tiles", state.destroyed_tiles)
		state.flora_spawned = exported.get("flora_spawned", state.flora_spawned)
		var timers: Variant = exported.get("respawn_timers", {})
		if timers is Dictionary:
			state.respawn_timers = (timers as Dictionary).duplicate(true)
	return state


func load_cell(grid_pos: Vector2i, entry_tile: Vector2i, is_initial: bool) -> void:
	_current_grid_pos = grid_pos
	var cache_key := WorldCellState.grid_key(grid_pos)
	var cached: WorldCellState = null
	if _cell_cache.has(cache_key):
		cached = (_cell_cache[cache_key] as WorldCellState).duplicate_state()

	_ensure_universe_seed()

	if main.has_method("prepare_cell_load"):
		main.prepare_cell_load(cached != null)

	var pregenerate := is_initial and world_generator.pre_generate_before_start
	await world_generator.generate_for_cell(grid_pos, base_seed, pregenerate)

	var state := cached
	if state == null:
		state = WorldCellState.new(
			grid_pos,
			base_seed,
			world_generator.world_map.spawn_tile,
			world_generator.world_map.spawn_tile
		)

	if main.has_method("import_cell_state"):
		main.import_cell_state(state)

	state.world_seed = base_seed

	var spawn_tile := world_generator.world_map.spawn_tile if is_initial else entry_tile
	player.global_position = world_generator.tile_to_world(spawn_tile)
	var camera := player.get_node_or_null("Camera2D") as Camera2D
	if camera != null:
		camera.reset_smoothing()
	state.player_tile = spawn_tile

	_cell_cache[cache_key] = state.duplicate_state()
	world_generator.force_refresh_chunks_around_player()
	if main.has_method("update_multiverse_label"):
		main.update_multiverse_label()
	cell_loaded.emit(grid_pos, state)
