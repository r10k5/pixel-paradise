extends CanvasLayer

const WORLD_SCENE := preload("res://world/main.tscn")

@onready var seed_input: LineEdit = %SeedInput
@onready var start_button: Button = %StartButton
@onready var map_preview: TextureRect = %MapPreview
@onready var progress_bar: ProgressBar = %GenerationProgress
@onready var hint_label: Label = %HintLabel

var _creating_world := false

func _ready() -> void:
	start_button.pressed.connect(_on_start_pressed)
	seed_input.text_submitted.connect(func(_v: String): _on_start_pressed())

func _on_start_pressed() -> void:
	if _creating_world:
		return
	_creating_world = true
	start_button.hide()
	seed_input.hide()
	map_preview.show()
	progress_bar.show()
	hint_label.text = "Подготовка карты…"

	var world := WORLD_SCENE.instantiate()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	var parsed_seed := _parse_seed(seed_input.text)
	var world_generator := world.get_node("WorldGenerator") as WorldGenerator
	world_generator.map_seed = parsed_seed
	world_generator.auto_generate_on_ready = false
	world_generator.pre_generate_before_start = true
	world_generator.limit_world_size = true
	world_generator.generation_progress.connect(_on_generation_progress)

	var multiverse := world.get_node("MultiverseManager")
	multiverse.base_seed = parsed_seed
	var tree := get_tree()
	tree.root.add_child(world)
	await multiverse.cell_loaded
	world_generator.generation_progress.disconnect(_on_generation_progress)
	tree.current_scene = world
	world.process_mode = Node.PROCESS_MODE_INHERIT
	queue_free()

func _on_generation_progress(map_image: Image, completed: int, total: int) -> void:
	var texture := map_preview.texture as ImageTexture
	if texture == null:
		map_preview.texture = ImageTexture.create_from_image(map_image)
	else:
		texture.update(map_image)
	progress_bar.max_value = total
	progress_bar.value = completed
	hint_label.text = "Стартовая карта · %d / %d чанков" % [completed, total]

func _parse_seed(text: String) -> int:
	var t := text.strip_edges()
	if t.is_empty():
		return 0
	if not t.is_valid_int():
		return 0
	return int(t)
