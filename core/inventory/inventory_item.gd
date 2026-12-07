class_name InventoryItem
extends RefCounted

var id: int
var item: ItemFactory.Definition
var count: int = 0
var revision: int = 0


func is_empty() -> bool:
	return item == null
