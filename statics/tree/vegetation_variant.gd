class_name VegetationVariant
extends Resource

@export var texture: AtlasTexture
@export_range(1, 1000, 1, "or_greater") var health: int = 10
@export_range(0.01, 10.0, 0.01, "or_greater") var sprite_scale: float = 1.0
## Offset of the centered sprite in source pixels, relative to the ground contact.
@export var sprite_offset: Vector2
@export var ground_collision: Shape2D
@export var collision_offset: Vector2
@export var choppable: bool = true
@export var drop_scenes: Array[PackedScene] = []
