class_name WorldGenerationSettings
extends Resource

@export_group("Основное")
@export var seed: int = 0
@export var map_scale: float = 1.5
@export var chunk_size: int = 32
@export var use_advanced_generator: bool = false

@export_group("Параметры высот")
@export var height_frequency: float = 0.035
@export var height_octaves: int = 4

@export_group("Вода: реки и болотные лужи")
@export_range(32, 1024) var river_spacing_tiles: int = 192
@export_range(0.001, 0.02, 0.001) var river_frequency: float = 0.004
@export_range(1, 12) var river_half_width: int = 3
@export_range(0.01, 0.3, 0.01) var puddle_frequency: float = 0.10
@export_range(0.1, 0.9, 0.01) var puddle_threshold: float = 0.48

@export_group("Биомы")
@export var enable_biomes: bool = true
@export var biome_precompute_radius: int = 20
@export_range(0.01, 1.0) var biome_height_scale: float = 0.075
## Чем меньше — тем крупнее пятна биомов (шум влажности/температуры).
@export var moisture_frequency: float = 0.0016
@export var temperature_frequency: float = 0.0014

@export_group("Декорации")
@export var enable_decorations: bool = true
@export var global_decoration_multiplier: float = 1.0
@export var decoration_spacing_tiles: int = 2
