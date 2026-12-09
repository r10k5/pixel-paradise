extends CanvasLayer

@onready var hp_bar: ProgressBar = $HUD/Meters/HP/Meter/Bar
@onready var hunger_bar: ProgressBar = $HUD/Meters/Hunger/Meter/Bar
@onready var stamina_bar: ProgressBar = $HUD/Meters/Stamina/Meter/Bar
@onready var hp_value: Label = $HUD/Meters/HP/Meter/Heading/Value
@onready var hunger_value: Label = $HUD/Meters/Hunger/Meter/Heading/Value
@onready var stamina_value: Label = $HUD/Meters/Stamina/Meter/Heading/Value
@onready var condition: Label = $HUD/Condition
@onready var vignette: ColorRect = $Vignette

var _stats: SurvivalStats


const HEART := ["0110110", "1111111", "1111111", "0111110", "0011100", "0001000"]
const BREAD := ["0011100", "0112110", "1112211", "1111121", "1111111", "0111110"]
const BOLT := ["0001100", "0011000", "0110000", "0111110", "0001100", "0011000", "0010000"]

func _ready() -> void:
	_setup_meter(hp_bar, $HUD/Meters/HP/Icon, HEART, Color("#f27380"))
	_setup_meter(hunger_bar, $HUD/Meters/Hunger/Icon, BREAD, Color("#ffc16f"))
	_setup_meter(stamina_bar, $HUD/Meters/Stamina/Icon, BOLT, Color("#8fddc4"))


func _setup_meter(bar: ProgressBar, icon: Control, pixels: Array, tint: Color) -> void:
	bar.draw.connect(_draw_bar.bind(bar, tint))
	bar.value_changed.connect(func(_value: float) -> void: bar.queue_redraw())
	icon.draw.connect(_draw_icon.bind(icon, pixels, tint))


func _draw_bar(bar: ProgressBar, tint: Color) -> void:
	var frame := Rect2(Vector2.ZERO, bar.size)
	bar.draw_rect(frame, Color("#16141b"))
	bar.draw_rect(frame.grow(-1), Color("#49434e"))
	var fill := frame.grow(-2)
	fill.size.x *= bar.ratio
	if fill.size.x > 0.0:
		bar.draw_rect(fill, tint)
		bar.draw_rect(Rect2(fill.position, Vector2(fill.size.x, 1)), tint.lightened(0.4))


func _draw_icon(icon: Control, pixels: Array, tint: Color) -> void:
	for y in range(pixels.size()):
		var row: String = pixels[y]
		for x in range(row.length()):
			if row[x] != "0":
				var pixel := Rect2(Vector2(3 + x * 2, 4 + y * 2), Vector2(2, 2))
				icon.draw_rect(pixel.grow(1.0), Color("#16141b"))
	for y in range(pixels.size()):
		var row: String = pixels[y]
		for x in range(row.length()):
			if row[x] != "0":
				var color := tint.darkened(0.35) if row[x] == "2" else tint
				icon.draw_rect(Rect2(Vector2(3 + x * 2, 4 + y * 2), Vector2(2, 2)), color)


func bind(stats: SurvivalStats) -> void:
	if _stats != null:
		_disconnect(_stats)
	_stats = stats
	if _stats == null:
		return
	_stats.hp_changed.connect(_on_hp_changed)
	_stats.hunger_changed.connect(_on_hunger_changed)
	_stats.stamina_changed.connect(_on_stamina_changed)
	_stats.state_changed.connect(_on_state_changed)
	_on_hp_changed(_stats.hp)
	_on_hunger_changed(_stats.hunger)
	_on_stamina_changed(_stats.stamina)
	_on_state_changed(_stats.current_state)


func _disconnect(stats: SurvivalStats) -> void:
	if stats.hp_changed.is_connected(_on_hp_changed):
		stats.hp_changed.disconnect(_on_hp_changed)
	if stats.hunger_changed.is_connected(_on_hunger_changed):
		stats.hunger_changed.disconnect(_on_hunger_changed)
	if stats.stamina_changed.is_connected(_on_stamina_changed):
		stats.stamina_changed.disconnect(_on_stamina_changed)
	if stats.state_changed.is_connected(_on_state_changed):
		stats.state_changed.disconnect(_on_state_changed)


func _on_hp_changed(value: float) -> void:
	_update_bar(hp_bar, hp_value, value, _stats.max_hp)


func _on_hunger_changed(value: float) -> void:
	_update_bar(hunger_bar, hunger_value, value, _stats.max_hunger)


func _on_stamina_changed(value: float) -> void:
	_update_bar(stamina_bar, stamina_value, value, _stats.max_stamina)


func _on_state_changed(state: SurvivalStats.SurvivalState) -> void:
	match state:
		SurvivalStats.SurvivalState.HUNGRY:
			condition.text = "Голод"
		SurvivalStats.SurvivalState.EXHAUSTED:
			condition.text = "Изнеможение"
		_:
			condition.text = ""
	condition.visible = not condition.text.is_empty()
	_update_vignette()


func _update_bar(bar: ProgressBar, caption: Label, value: float, maximum: float) -> void:
	bar.max_value = maximum
	bar.value = value
	bar.queue_redraw()
	caption.text = str(ceili(value))
	caption.self_modulate = Color("#ff9d83") if value < maximum * 0.2 else Color.WHITE
	_update_vignette()


func _update_vignette() -> void:
	if vignette == null or _stats == null:
		return
	var critical := (
		_stats.hp / _stats.max_hp < 0.2
		or _stats.hunger / _stats.max_hunger < 0.2
		or _stats.stamina / _stats.max_stamina < 0.2
	)
	vignette.visible = critical
	if critical:
		vignette.color = Color(0.45, 0.05, 0.05, 0.22)
	else:
		vignette.color = Color(0, 0, 0, 0)