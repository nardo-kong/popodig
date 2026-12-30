extends "res://src/presentation/app/game_app.gd"

var attempts := 0

func _save_to_slot(slot_name: String) -> bool:
	attempts += 1
	if attempts == 1:
		return false
	return super._save_to_slot(slot_name)
