extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var scene = load("res://scenes/app/game_app.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	scene.set_process(false)
	TranslationServer.set_locale("zh")
	scene._slow_poll()
	scene._update_hud()
	scene._development_view._process(0.5)
	var home: Vector2i = scene.world_grid.metadata.start_cell
	var zones = scene.colony_simulation.get_zone_system()
	var selection: Array[Vector2i] = []
	for row: int in range(home.y - 5, home.y + 6):
		for column: int in range(home.x - 8, home.x + 9):
			var cell := Vector2i(column, row)
			if scene.world_grid.is_traversable(cell):
				selection.append(cell)
	var plan: Dictionary = zones.preview_units(Zone.Type.SLEEPING, selection)
	if plan.anchors.is_empty():
		push_error("Starter chamber has no room for a nest")
		quit(1)
		return
	var anchor: Vector2i = plan.anchors[0]
	scene._set_tool(scene.Tool.SLEEPING)
	scene._begin_paint(scene.PaintAction.DESIGNATE, anchor + Vector2i.UP)
	scene._paint_to(anchor)
	scene._open_zone_plan(scene._zone_selection.duplicate())
	scene._end_paint()
	await process_frame
	if OS.get_cmdline_user_args().has("--capture"):
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("/private/tmp/popodig-plan.png")
	var dialog: ConfirmationDialog = scene._zone_dialog
	if not dialog.visible or dialog.get_ok_button().disabled or zones.get_zone_at(anchor) != null:
		push_error("Preview failed or placed a unit before confirmation")
		quit(1)
		return
	dialog.get_ok_button().pressed.emit()
	await process_frame
	var unit: Zone = zones.get_zone_at(anchor)
	if unit == null or not unit.is_unit or unit.setup_material_required != 1 or scene._zone_dialog != null:
		push_error("Confirming the plan failed to register exactly one nest")
		quit(1)
		return
	for tick in range(500):
		scene.colony_simulation.fixed_tick(0.05)
		if unit.setup_state == Zone.SetupState.SET_UP:
			break
	if unit.setup_state != Zone.SetupState.SET_UP:
		push_error("Confirmed nest never received its material and work")
		quit(1)
		return
	var support := anchor + Vector2i.DOWN
	scene._set_tool(scene.Tool.DIG)
	scene._begin_paint(scene.PaintAction.DESIGNATE, support)
	if scene._risk_cells != [support] or scene.dig_system.get_designated_count() != 0:
		push_error("Dangerous dig bypassed confirmation")
		quit(1)
		return
	scene._confirm_removal(scene._risk_cells.duplicate(), false)
	scene._end_paint()
	await process_frame
	var warning: ConfirmationDialog = scene.get_node("SupportWarning")
	warning.get_cancel_button().pressed.emit()
	await process_frame
	if scene.dig_system.get_designated_count() != 0 or zones.get_zone_at(anchor) == null:
		push_error("Cancelling a support warning mutated the room")
		quit(1)
		return
	var supports: Array[Vector2i] = [support]
	scene._confirm_removal(supports, false)
	await process_frame
	warning = scene.get_node("SupportWarning")
	warning.get_ok_button().pressed.emit()
	await process_frame
	for tick in range(500):
		scene.colony_simulation.fixed_tick(0.05)
		if zones.get_zone_at(anchor) == null:
			break
	if not scene.world_grid.is_traversable(support) or zones.get_zone_at(anchor) != null:
		push_error("Confirmed excavation did not remove the unsupported nest")
		quit(1)
		return
	print("ZONE_PLAN_SMOKE passed confirmed_build=true support_warning=true cancellation=true loss=true")
	scene.queue_free()
	await process_frame
	quit(0)
