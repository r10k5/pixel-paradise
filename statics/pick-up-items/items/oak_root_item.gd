extends PickupItem


func _init() -> void:
	_configure("item:oak_root", "Корень дуба", 10, 0.5)
	hunger_restore = 10.0
