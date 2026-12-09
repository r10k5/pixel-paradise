class_name WorldMap
extends RefCounted

enum Terrain {
	GRASS,
	WATER,
	SAND,
	SNOW,
	SWAMP_GRASS,
}

const CACHE_MAX_SIZE := 65535

var spawn_tile: Vector2i = Vector2i.ZERO
## Смещение локальных тайлов в глобальные координаты одной вселенной (для мультивселенной).
var global_offset: Vector2i = Vector2i.ZERO
var biomes: Array[Biome] = []
var settings: WorldGenerationSettings

var _biome_map: Dictionary = {}
var _height_cache: Dictionary = {}
var _moisture_cache: Dictionary = {}
var _temperature_cache: Dictionary = {}
var _water_cache: Dictionary = {}
var _advanced_params_cache: Dictionary = {}

var _rng := RandomNumberGenerator.new()
var _height_noise: FastNoiseLite
var _erosion_noise: FastNoiseLite
var _flower_noise: FastNoiseLite
var _moisture_noise: FastNoiseLite
var _temperature_noise: FastNoiseLite
var _river_noise: FastNoiseLite
var _puddle_noise: FastNoiseLite
var _river_runs_horizontal: bool
var _river_grid_offset: int
var _advanced_generator: AdvancedWorldGenerator

func to_global_tile(local: Vector2i) -> Vector2i:
	return local + global_offset


func _noise_2d(noise: FastNoiseLite, local: Vector2i) -> float:
	var global_tile := to_global_tile(local)
	return noise.get_noise_2d(global_tile.x, global_tile.y)


func generate(_map_width: int, _map_height: int, map_seed: int = 0, gen_settings: WorldGenerationSettings = null) -> void:
	settings = gen_settings if gen_settings != null else WorldGenerationSettings.new()
	_rng.seed = map_seed if map_seed != 0 else randi()
	if settings.use_advanced_generator:
		_advanced_generator = AdvancedWorldGenerator.new(int(_rng.seed), settings.height_frequency)
	else:
		_advanced_generator = null
	_setup_noises(_rng.seed)
	_clear_caches()

	if settings.enable_biomes:
		biomes = Biome.create_default_biomes()
	else:
		biomes = []
	spawn_tile = _find_spawn_tile_near(Vector2i.ZERO)

	if settings.enable_biomes and settings.biome_precompute_radius > 0:
		_precompute_biome_map(settings.biome_precompute_radius)

func get_biome(tile: Vector2i) -> Biome:
	if not settings.enable_biomes or biomes.is_empty():
		return biomes[0] if not biomes.is_empty() else null

	if _biome_map.has(tile):
		return _biome_map[tile]

	# Climate is resolved before water so channels respect the surrounding biome.
	var global_tile := Vector2(to_global_tile(tile)) * settings.biome_height_scale
	var height := _height_noise.get_noise_2dv(global_tile)
	var moisture := moisture_at(tile)
	var temperature := temperature_at(tile)
	if settings.use_advanced_generator:
		var advanced_biome := _select_biome_advanced(tile, height_at(tile), moisture, temperature)
		if advanced_biome != null:
			_cache_biome(tile, advanced_biome)
			return advanced_biome

	for biome in biomes:
		if biome.matches(height, moisture, temperature):
			_cache_biome(tile, biome)
			return biome

	var fallback := _find_land_biome(Biome.BiomeType.GRASSLAND)
	_cache_biome(tile, fallback)
	return fallback

func get_grass_atlas(tile: Vector2i) -> Vector2i:
	if is_water(tile):
		return _pick_grass_under_water(tile)
	if settings.enable_biomes and not biomes.is_empty():
		return _pick_grass_for_biome(tile, get_biome(tile))
	return _pick_grass(tile)

func height_at(tile: Vector2i) -> float:
	if _height_cache.has(tile):
		return _height_cache[tile]
	var result := _sample_height(tile)
	if _height_cache.size() >= CACHE_MAX_SIZE:
		_height_cache.clear()
	_height_cache[tile] = result
	return result

func moisture_at(tile: Vector2i) -> float:
	if _moisture_cache.has(tile):
		return _moisture_cache[tile]
	var result := _sample_moisture(tile)
	if _moisture_cache.size() >= CACHE_MAX_SIZE:
		_moisture_cache.clear()
	_moisture_cache[tile] = result
	return result

func temperature_at(tile: Vector2i) -> float:
	if _temperature_cache.has(tile):
		return _temperature_cache[tile]
	var result := _sample_temperature(tile)
	if _temperature_cache.size() >= CACHE_MAX_SIZE:
		_temperature_cache.clear()
	_temperature_cache[tile] = result
	return result

func continentalness_at(tile: Vector2i) -> float:
	if _advanced_generator != null:
		return clampf(_get_advanced_params(tile).get("continentalness", 0.0), -1.0, 1.0)
	# Fallback: высота даёт грубую "континентальность".
	return clampf(height_at(tile) * 0.9, -1.0, 1.0)

func erosion_at(tile: Vector2i) -> float:
	if _advanced_generator != null:
		return clampf(_get_advanced_params(tile).get("erosion", 0.0), -1.0, 1.0)
	return clampf(_noise_2d(_erosion_noise, tile), -1.0, 1.0)

func is_spawnable(tile: Vector2i) -> bool:
	return is_grass(tile)

func is_water(tile: Vector2i) -> bool:
	if _water_cache.has(tile):
		return _water_cache[tile]
	var biome := get_biome(tile)
	var biome_type := biome.biome_type if biome != null else Biome.BiomeType.GRASSLAND
	var water := false
	match biome_type:
		Biome.BiomeType.GRASSLAND, Biome.BiomeType.FOREST:
			water = _is_river_channel(tile)
		Biome.BiomeType.SWAMP:
			water = _noise_2d(_puddle_noise, tile) > settings.puddle_threshold
	if _water_cache.size() >= CACHE_MAX_SIZE:
		_water_cache.clear()
	_water_cache[tile] = water
	return water

func is_grass(tile: Vector2i) -> bool:
	return not is_water(tile)

func tile_to_world(tile: Vector2i, tile_size: int, map_scale: float) -> Vector2:
	return Vector2(tile) * float(tile_size) * map_scale + Vector2(tile_size, tile_size) * 0.5 * map_scale

func world_to_tile(world_pos: Vector2, tile_size: int, map_scale: float) -> Vector2i:
	var local := world_pos / (float(tile_size) * map_scale)
	return Vector2i(floori(local.x), floori(local.y))

func _precompute_biome_map(radius: int) -> void:
	for y in range(-radius, radius):
		for x in range(-radius, radius):
			get_biome(Vector2i(x, y))

func _cache_biome(tile: Vector2i, biome: Biome) -> void:
	if _biome_map.size() >= CACHE_MAX_SIZE:
		_biome_map.clear()
	_biome_map[tile] = biome

func _clear_caches() -> void:
	_biome_map.clear()
	_height_cache.clear()
	_moisture_cache.clear()
	_temperature_cache.clear()
	_water_cache.clear()
	_advanced_params_cache.clear()

func _setup_noises(seed_value: int) -> void:
	_height_noise = FastNoiseLite.new()
	_height_noise.seed = seed_value + 1
	_height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_height_noise.frequency = settings.height_frequency
	_height_noise.fractal_octaves = settings.height_octaves
	_height_noise.fractal_lacunarity = 2.0
	_height_noise.fractal_gain = 0.5

	_erosion_noise = FastNoiseLite.new()
	_erosion_noise.seed = seed_value + 29
	_erosion_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_erosion_noise.frequency = 0.018

	_flower_noise = FastNoiseLite.new()
	_flower_noise.seed = seed_value + 211
	_flower_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_flower_noise.frequency = 0.12

	_moisture_noise = FastNoiseLite.new()
	_moisture_noise.seed = seed_value + 337
	_moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_moisture_noise.frequency = settings.moisture_frequency
	_moisture_noise.fractal_octaves = 2
	_moisture_noise.fractal_gain = 0.55

	_temperature_noise = FastNoiseLite.new()
	_temperature_noise.seed = seed_value + 443
	_temperature_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_temperature_noise.frequency = settings.temperature_frequency
	_temperature_noise.fractal_octaves = 2
	_temperature_noise.fractal_gain = 0.5

	_river_noise = FastNoiseLite.new()
	_river_noise.seed = seed_value + 557
	_river_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_river_noise.frequency = settings.river_frequency
	_river_noise.fractal_octaves = 2
	_river_noise.fractal_gain = 0.35
	_river_runs_horizontal = (seed_value & 1) != 0
	_river_grid_offset = posmod(seed_value, settings.river_spacing_tiles)

	_puddle_noise = FastNoiseLite.new()
	_puddle_noise.seed = seed_value + 661
	_puddle_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_puddle_noise.frequency = settings.puddle_frequency
	_puddle_noise.fractal_type = FastNoiseLite.FRACTAL_NONE

func _find_spawn_tile_near(center: Vector2i) -> Vector2i:
	if is_spawnable(center) and has_dry_landing(center):
		return center
	for r in range(1, 128):
		for y in range(center.y - r, center.y + r + 1):
			for x in range(center.x - r, center.x + r + 1):
				var tile := Vector2i(x, y)
				if maxi(absi(x - center.x), absi(y - center.y)) != r:
					continue
				if is_spawnable(tile) and has_dry_landing(tile):
					return tile
	return center

func has_dry_landing(tile: Vector2i) -> bool:
	# The player's capsule extends into the tile above its position.
	return not is_water(tile) and not is_water(tile + Vector2i.UP)

func _pick_grass(tile: Vector2i) -> Vector2i:
	var global_tile := to_global_tile(tile)
	var n := _noise_2d(_flower_noise, tile)
	if n > 0.62:
		return GrassTiles.GRASS_FLOWERS[
			abs(int(global_tile.x * 17 + global_tile.y * 23)) % GrassTiles.GRASS_FLOWERS.size()
		]
	return GrassTiles.GRASS_PLAIN[
		abs(int(global_tile.x * 31 + global_tile.y * 19)) % GrassTiles.GRASS_PLAIN.size()
	]

func _pick_grass_for_biome(tile: Vector2i, biome: Biome) -> Vector2i:
	if biome == null:
		return _pick_grass(tile)
	match biome.biome_type:
		Biome.BiomeType.GRASSLAND:
			return _pick_grass(tile)
		Biome.BiomeType.FOREST:
			return GrassTiles.pick_forest_grass(to_global_tile(tile))
		Biome.BiomeType.DESERT:
			return _pick_grass(tile)
		Biome.BiomeType.SNOW:
			return _pick_grass(tile)
		Biome.BiomeType.SWAMP:
			return _pick_grass(tile)
		_:
			return _pick_grass(tile)

func _pick_grass_under_water(tile: Vector2i) -> Vector2i:
	var global_tile := to_global_tile(tile)
	return GrassTiles.GRASS_UNDER_WATER[
		abs(int(global_tile.x * 13 + global_tile.y * 11)) % GrassTiles.GRASS_UNDER_WATER.size()
	]

func _is_river_channel(tile: Vector2i) -> bool:
	var world_tile := to_global_tile(tile)
	var along := world_tile.x if _river_runs_horizontal else world_tile.y
	var across := world_tile.y if _river_runs_horizontal else world_tile.x
	var spacing := settings.river_spacing_tiles
	var lane := roundi(float(across - _river_grid_offset) / spacing)
	var lane_center := _river_grid_offset + lane * spacing
	# Keep each continuous centerline inside its band so neighboring rivers stay distinct.
	var max_bend := minf(spacing * 0.32, spacing * 0.5 - settings.river_half_width - 2.0)
	var bend := _river_noise.get_noise_2d(lane * 131.0, along) * max_bend
	var center := lane_center + roundi(bend)
	var width_noise := _river_noise.get_noise_2d(lane * 131.0 + 71.0, along * 0.6)
	var half_width := maxi(1, settings.river_half_width + roundi(width_noise))
	return absi(across - center) <= half_width

func _tile_key(tile: Vector2i) -> String:
	return "%d,%d" % [tile.x, tile.y]

func _get_advanced_params(tile: Vector2i) -> Dictionary:
	if _advanced_generator == null:
		return {}
	var key := _tile_key(tile)
	if _advanced_params_cache.has(key):
		return _advanced_params_cache[key]
	var sample := _advanced_generator.sample(to_global_tile(tile))
	if _advanced_params_cache.size() >= CACHE_MAX_SIZE:
		_advanced_params_cache.clear()
	_advanced_params_cache[key] = sample
	return sample

func _sample_height(tile: Vector2i) -> float:
	if _advanced_generator == null:
		return _noise_2d(_height_noise, tile)
	return _get_advanced_params(tile).get("height", 0.0)

func _sample_moisture(tile: Vector2i) -> float:
	if _advanced_generator == null:
		var n := _noise_2d(_moisture_noise, tile)
		return (n + 1.0) * 0.5
	return _get_advanced_params(tile).get("wetness", 0.5)

func _sample_temperature(tile: Vector2i) -> float:
	if _advanced_generator == null:
		var n := _noise_2d(_temperature_noise, tile)
		return (n + 1.0) * 0.5
	return _get_advanced_params(tile).get("temperature", 0.5)

func _select_biome_advanced(tile: Vector2i, _height: float, moisture: float, temperature: float) -> Biome:
	var cont := continentalness_at(tile)
	var er := erosion_at(tile)

	# Базовая многомерная классификация (этап 2): континентальность + эрозия + климат.
	if temperature < 0.35:
		return _find_land_biome(Biome.BiomeType.SNOW)
	if temperature > 0.62 and moisture < 0.45:
		return _find_land_biome(Biome.BiomeType.DESERT)
	if moisture > 0.72 and cont < 0.15 and er < -0.1:
		return _find_land_biome(Biome.BiomeType.SWAMP)
	if moisture > 0.58 and temperature < 0.82 and er <= 0.45:
		return _find_land_biome(Biome.BiomeType.FOREST)
	return _find_land_biome(Biome.BiomeType.GRASSLAND)

func _find_land_biome(target_type: Biome.BiomeType) -> Biome:
	for biome in biomes:
		if biome.biome_type == target_type:
			return biome
	return biomes[0] if not biomes.is_empty() else null
