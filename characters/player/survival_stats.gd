class_name SurvivalStats
extends Node

signal hunger_changed(value: float)
signal stamina_changed(value: float)
signal hp_changed(value: float)
signal state_changed(state: SurvivalState)
signal dying_countdown_changed(remaining_sec: float)
signal dying_finished()
signal rescued()

enum SurvivalState { HEALTHY, HUNGRY, EXHAUSTED, DYING }

@export_range(1.0, 1000.0, 1.0, "or_greater") var max_hp: float = 100.0
@export_range(1.0, 1000.0, 1.0, "or_greater") var max_stamina: float = 100.0
@export_range(1.0, 1000.0, 1.0, "or_greater") var max_hunger: float = 100.0

@export var hunger_decay_per_sec: float = 0.15
@export var hunger_sprint_extra_per_sec: float = 1.0
@export var stamina_regen_per_sec: float = 2.5
@export var heavy_weight_threshold: float = 70.0
@export var heavy_stamina_drain_per_sec: float = 2.0
@export var exhausted_speed_multiplier: float = 0.35
@export var sprint_stamina_drain_per_sec: float = 4.0

var hp: float = 100.0
var stamina: float = 100.0
var hunger: float = 100.0
var current_state: SurvivalState = SurvivalState.HEALTHY

var is_sprinting: bool = false
var is_in_hand_tool: bool = false
var is_working: bool = false

var _dying_timer: float = 0.0
var _dying_resolved: bool = false
var _last_dying_seconds_emit: int = -1
var _last_hunger_emit: int = 100
var _last_stamina_emit: int = 100
var _is_near_safe_zone: bool = false
var _safe_zone_check_accum: float = 0.0
const DYING_DURATION := 60.0
const LOW_HUNGER_THRESHOLD := 30.0
const HUNGRY_STAMINA_REGEN_MULTIPLIER := 0.5
const HUNGER_SLOW_THRESHOLD := 10.0
const CRITICAL_RATIO := 0.2
const SAFE_ZONE_CHECK_INTERVAL := 0.5
const SAFE_ZONE_RADIUS := 64.0
const JUMP_COST := 10.0
const ATTACK_COST := 15.0
const SPRINT_COST := 5.0

@onready var _player: Player = get_parent() as Player


func _ready() -> void:
	max_hp = _valid_maximum(max_hp)
	max_stamina = _valid_maximum(max_stamina)
	max_hunger = _valid_maximum(max_hunger)
	hp = max_hp
	stamina = max_stamina
	hunger = max_hunger
	_last_hunger_emit = int(hunger)
	_last_stamina_emit = int(stamina)
	if not SurvivalPersistence.load(self, PlayerProfile.player_id):
		sync_display()
	_last_hunger_emit = int(hunger)
	_last_stamina_emit = int(stamina)


func _exit_tree() -> void:
	if is_instance_valid(_player):
		save()


func _physics_process(delta: float) -> void:
	if _player != null and _player.is_dead:
		return
	_safe_zone_check_accum += delta
	if _safe_zone_check_accum >= SAFE_ZONE_CHECK_INTERVAL:
		_safe_zone_check_accum = 0.0
		_refresh_near_safe_zone()
	_tick_hunger(delta)
	_tick_stamina(delta)
	_tick_starvation_damage(delta)
	_tick_dying(delta)
	_update_state()


func is_spending_stamina() -> bool:
	return is_sprinting or is_in_hand_tool or is_working or is_moving_with_heavy_load()


func is_moving_with_heavy_load() -> bool:
	return (
		_player != null and _player.inventory != null
		and not _player.get_real_velocity().is_zero_approx()
		and _player.inventory.get_total_weight() > heavy_weight_threshold
	)


func can_sprint() -> bool:
	return stamina >= SPRINT_COST


func can_jump() -> bool:
	return stamina >= JUMP_COST


func can_attack() -> bool:
	return stamina >= ATTACK_COST


func is_exhausted() -> bool:
	return stamina <= 0.0


func get_move_speed_multiplier() -> float:
	var mult := 1.0
	if hunger < HUNGER_SLOW_THRESHOLD:
		mult *= 0.8
	if stamina <= 0.0:
		mult *= exhausted_speed_multiplier
	return mult


func apply_damage(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0 or hp <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	if hp <= 0.0:
		_enter_dying()
	hp_changed.emit(hp)


func heal(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	hp = minf(max_hp, hp + amount)
	if current_state == SurvivalState.DYING and hp > max_hp * CRITICAL_RATIO:
		_exit_dying()
		rescued.emit()
		save()
	hp_changed.emit(hp)


func restore_hunger(amount: float) -> void:
	hunger = clampf(hunger + amount, 0.0, max_hunger)
	_emit_hunger_if_changed()


func restore_stamina(amount: float) -> void:
	stamina = clampf(stamina + amount, 0.0, max_stamina)
	_emit_stamina_if_changed()


func spend_stamina(amount: float) -> bool:
	if amount <= 0.0:
		return true
	if stamina < amount:
		return false
	stamina -= amount
	_emit_stamina_if_changed()
	return true


func spend_stamina_flat(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)
	_emit_stamina_if_changed()


func is_near_campfire_or_safe() -> bool:
	return _is_near_safe_zone


func _refresh_near_safe_zone() -> void:
	_is_near_safe_zone = false
	if _player == null:
		return
	for node in get_tree().get_nodes_in_group("safe_zone"):
		if node is Node2D and _player.global_position.distance_to((node as Node2D).global_position) <= SAFE_ZONE_RADIUS:
			_is_near_safe_zone = true
			return


func _tick_hunger(delta: float) -> void:
	var decay := hunger_decay_per_sec
	if is_sprinting or is_working or is_in_hand_tool:
		decay += hunger_sprint_extra_per_sec
	hunger = maxf(0.0, hunger - decay * delta)
	_emit_hunger_if_changed()


func _tick_stamina(delta: float) -> void:
	if is_spending_stamina() or hunger <= 0.0:
		return
	var multiplier := HUNGRY_STAMINA_REGEN_MULTIPLIER if hunger < LOW_HUNGER_THRESHOLD else 1.0
	stamina = minf(max_stamina, stamina + stamina_regen_per_sec * multiplier * delta)
	_emit_stamina_if_changed()


func _emit_hunger_if_changed() -> void:
	var displayed := int(hunger)
	if displayed != _last_hunger_emit:
		_last_hunger_emit = displayed
		hunger_changed.emit(hunger)


func _emit_stamina_if_changed() -> void:
	var displayed := int(stamina)
	if displayed != _last_stamina_emit:
		_last_stamina_emit = displayed
		stamina_changed.emit(stamina)


func _tick_starvation_damage(delta: float) -> void:
	if hunger > 0.0:
		return
	apply_damage(2.0 * delta)


func get_dying_time_remaining() -> float:
	return maxf(0.0, _dying_timer)


func revive_to_full() -> void:
	hp = max_hp
	stamina = max_stamina
	hunger = max_hunger
	_dying_resolved = true
	_exit_dying()
	sync_display()
	save()


func _tick_dying(delta: float) -> void:
	if current_state != SurvivalState.DYING:
		return
	_dying_timer = maxf(0.0, _dying_timer - delta)
	_emit_dying_countdown_if_changed()
	if _dying_timer <= 0.0 and not _dying_resolved:
		_dying_resolved = true
		dying_finished.emit()


func _emit_dying_countdown_if_changed() -> void:
	var seconds_left := int(ceil(_dying_timer))
	if seconds_left == _last_dying_seconds_emit:
		return
	_last_dying_seconds_emit = seconds_left
	dying_countdown_changed.emit(_dying_timer)


func _enter_dying() -> void:
	if current_state == SurvivalState.DYING:
		return
	current_state = SurvivalState.DYING
	_dying_timer = DYING_DURATION
	_dying_resolved = false
	_last_dying_seconds_emit = -1
	state_changed.emit(current_state)
	_emit_dying_countdown_if_changed()
	if _player != null and not _player.is_dead:
		_player.velocity = Vector2.ZERO
		_player.death.emit()
	save()


func _exit_dying() -> void:
	if current_state != SurvivalState.DYING:
		return
	_dying_timer = 0.0
	_last_dying_seconds_emit = -1
	current_state = SurvivalState.HEALTHY
	state_changed.emit(current_state)


func _update_state() -> void:
	var new_state := SurvivalState.HEALTHY

	if current_state == SurvivalState.DYING and hp <= max_hp * CRITICAL_RATIO:
		new_state = SurvivalState.DYING
	elif stamina <= 0.0:
		new_state = SurvivalState.EXHAUSTED
	elif hunger < LOW_HUNGER_THRESHOLD:
		new_state = SurvivalState.HUNGRY
	else:
		new_state = SurvivalState.HEALTHY

	if new_state != current_state:
		current_state = new_state
		state_changed.emit(current_state)


func sync_display() -> void:
	hp_changed.emit(hp)
	hunger_changed.emit(hunger)
	stamina_changed.emit(stamina)
	state_changed.emit(current_state)


static func _valid_maximum(value: float) -> float:
	return maxf(1.0, value) if is_finite(value) else 100.0


func restore_snapshot(data: Dictionary) -> void:
	hp = _saved_value(data.get("hp"), max_hp)
	hunger = _saved_value(data.get("hunger"), max_hunger)
	stamina = _saved_value(data.get("stamina"), max_stamina)
	if hp <= 0.0 or (data.get("dying", false) == true and hp <= max_hp * CRITICAL_RATIO):
		current_state = SurvivalState.DYING
		_dying_timer = _saved_value(data.get("dying_remaining"), DYING_DURATION)
		_dying_resolved = false
		_last_dying_seconds_emit = -1
	else:
		_update_state()
	sync_display()


static func _saved_value(value: Variant, maximum: float) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), 0.0, maximum)
	return maximum


func save() -> void:
	SurvivalPersistence.save(self, PlayerProfile.player_id)
