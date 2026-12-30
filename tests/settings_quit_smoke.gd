extends SceneTree

const Saves = preload("res://src/infrastructure/persistence/save_service.gd")

# Exercise the real settings signal and shutdown path without causing a logged
# filesystem error, or touching any player save.
func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	Saves.verification_directory = "/private/tmp/popodig-settings-%d" % OS.get_process_id()
	var scene = load("res://scenes/app/game_app.tscn").instantiate()
	scene.set_script(load("res://tests/fixtures/fail_first_save.gd"))
	root.add_child(scene)
	await process_frame
	scene.set_process(false)
	TranslationServer.set_locale("zh")
	scene._toggle_settings()
	var view = scene._settings_view
	if view._quit_button.text != "保存並退出遊戲" or not view._quit_button.is_visible_in_tree():
		_fail("Missing localized exit action")
		return
	view._quit_button.pressed.emit()
	await process_frame
	await process_frame
	if scene._quitting or not scene._paused or not view.is_open() or not view._quit_error.is_visible_in_tree():
		_fail("Failed autosave did not stop exit and explain recovery")
		return
	view._language_button.pressed.emit()
	await process_frame
	await process_frame
	if view._quit_button.text != "Retry save and quit" or not view._quit_error.text.begins_with("Could not save"):
		_fail("Failure and retry must update with the language")
		return
	if not Rect2(Vector2.ZERO, Vector2(root.size)).encloses(view._panel.get_global_rect()):
		_fail("Settings actions overflow viewport")
		return
	view._quit_button.pressed.emit()
	var saved := Saves.load_game(Saves.get_save_directory().path_join("autosave.json"))
	if not scene._quitting or not saved.ok or int(saved.data.header.seed) != scene._current_seed or scene.attempts != 2:
		_fail("Retry did not save the same home before shutdown")
		return
	print("SETTINGS_QUIT_SMOKE_PASS bilingual=true failed_save_paused=true retry_autosaved=true")


func _fail(message: String) -> void:
	push_error("SETTINGS_QUIT_SMOKE_FAIL " + message)
	quit(1)
