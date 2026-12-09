class_name Vegetation
extends BaseEntity

const SHAKE_STRENGTH := 3.0
const SHAKE_STEP := 0.04

@export var entity_id: String = ChunkEntities.TREE_ID
@export var variant: VegetationVariant

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var _health_bar: Control = $HealthBar
@onready var _hp_bar: ProgressBar = $HealthBar/ProgressBar

var _sprite_base_offset: Vector2
var _shake_tween: Tween

func _ready() -> void:
	if variant.choppable:
		add_to_group("choppable")
	_apply_variant()
	fade_when_player_behind = true
	super._ready()
	id = entity_id
	max_health = variant.health
	health = max_health
	animations = {}
	_sprite_base_offset = _sprite.position
	_setup_hp_bar()
	health_changed.connect(_on_health_changed)
	_on_health_changed(health)

func _apply_variant() -> void:
	var frames := SpriteFrames.new()
	frames.add_frame(&"default", variant.texture)
	_sprite.sprite_frames = frames
	_sprite.position = Vector2.ZERO
	_sprite.offset = variant.sprite_offset
	_sprite.scale = Vector2.ONE * variant.sprite_scale
	depth_sort_feet_bias = 0.0
	collision_layer = PhysicsLayers.SOLID if variant.choppable else PhysicsLayers.JUMPABLE
	var ground := $CollisionShape2D as CollisionShape2D
	ground.shape = variant.ground_collision
	ground.position = variant.collision_offset

	var sprite_size := variant.texture.get_size() * variant.sprite_scale
	var sprite_center := variant.sprite_offset * variant.sprite_scale
	var proximity := RectangleShape2D.new()
	proximity.size = sprite_size + Vector2(16, 16)
	var area := $Area2D as Area2D
	area.position = sprite_center
	var area_shape := $Area2D/CollisionShape2D as CollisionShape2D
	area_shape.position = Vector2.ZERO
	area_shape.shape = proximity
	_health_bar.offset_top = sprite_center.y - sprite_size.y * 0.5 - 12.0
	_health_bar.offset_bottom = _health_bar.offset_top + 8.0

func _setup_hp_bar() -> void:
	_hp_bar.max_value = max_health
	_hp_bar.value = health
	_hp_bar.step = 1.0

func _on_health_changed(value: int) -> void:
	_hp_bar.value = value
	_health_bar.visible = value > 0 and value < max_health

func take_damage(amount: int) -> void:
	if amount <= 0 or health <= 0 or not can_be_destroyed:
		return
	super.take_damage(amount)
	if health > 0:
		_play_shake()

func _play_shake() -> void:
	if _shake_tween and _shake_tween.is_valid():
		_shake_tween.kill()
	_sprite.position = _sprite_base_offset
	_shake_tween = create_tween()
	for _i in 4:
		var offset := Vector2(
			randf_range(-SHAKE_STRENGTH, SHAKE_STRENGTH),
			randf_range(-SHAKE_STRENGTH, SHAKE_STRENGTH)
		)
		_shake_tween.tween_property(_sprite, "position", _sprite_base_offset + offset, SHAKE_STEP)
	_shake_tween.tween_property(_sprite, "position", _sprite_base_offset, SHAKE_STEP)

func die() -> void:
	if _shake_tween and _shake_tween.is_valid():
		_shake_tween.kill()
	drops = []
	for drop_scene in variant.drop_scenes:
		drops.append(drop_scene.instantiate())
	super.die()
	queue_free()

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("chop") and is_near_player and is_in_group("choppable"):
		take_damage(5)
		return
	super._input(event)

func interact() -> void:
	pass
