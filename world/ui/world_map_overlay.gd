extends Control

@export var world_generator: WorldGenerator
@export var player: Player

var _map_texture: ImageTexture
var _map_dirty := true


func _ready() -> void:
	world_generator.world_generated.connect(func(_map: WorldMap): _map_dirty = true)
	world_generator.chunk_generated.connect(func(_chunk: Vector2i): _map_dirty = true)
	hide()
	set_process(false)


func _input(event: InputEvent) -> void:
	if player.text_input_active or not event.is_action_pressed(&"world_map"):
		return
	if not visible and world_generator.map_image == null:
		return
	visible = not visible
	set_process(visible)
	if visible:
		_update_map_texture()
		queue_redraw()
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	_update_map_texture()
	queue_redraw()


func _update_map_texture() -> void:
	var image := world_generator.map_image
	if image == null or not _map_dirty:
		return
	if _map_texture == null or _map_texture.get_size() != Vector2(image.get_size()):
		_map_texture = ImageTexture.create_from_image(image)
	else:
		_map_texture.update(image)
	_map_dirty = false


func _draw() -> void:
	if _map_texture == null or world_generator.map_image == null:
		return
	var image_size := _map_texture.get_size()
	var zoom := minf(size.x / image_size.x, size.y / image_size.y) * 0.82
	var map_size := image_size * zoom
	var map_rect := Rect2((size - map_size) * 0.5, map_size)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.06, 0.08, 0.68))
	draw_rect(map_rect.grow(2.0), Color("#ced5c7"))
	draw_texture_rect(_map_texture, map_rect, false)

	var bounds := world_generator.get_world_bounds_rect()
	var relative := (player.global_position - bounds.position) / bounds.size
	var marker := map_rect.position + relative.clamp(Vector2.ZERO, Vector2.ONE) * map_rect.size
	draw_circle(marker, 7.0, Color("#301719"), true, -1.0, true)
	draw_circle(marker, 5.0, Color("#ff424a"), true, -1.0, true)
