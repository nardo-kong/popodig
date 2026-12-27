extends RefCounted

const CellDataScript = preload("res://src/domain/world/cell_data.gd")
const GridScript = preload("res://src/domain/world/world_grid.gd")
const PathServiceScript = preload("res://src/application/services/grid_path_service.gd")
const DigSystemScript = preload("res://src/domain/jobs/dig_system.gd")
const ItemSystemScript = preload("res://src/domain/colony/item_system.gd")
const ColonySimulationScript = preload("res://src/domain/colony/colony_simulation.gd")

var results: Array[Dictionary] = []


func run() -> Array[Dictionary]:
	_test_autonomous_seal_and_dig_removal()
	_test_wet_seal_displacement_conserves_water()
	_test_earthworks()
	_test_platforms()
	_test_pillar_loss()
	return results


func _test_autonomous_seal_and_dig_removal() -> void:
	var context := _context()
	var world = context.world
	var colony = context.colony
	var seal_cell := Vector2i(7, 3)
	colony.add_item_pile(ItemSystemScript.GENERAL_MATERIAL, Vector2i(3, 3), 3)
	var request: Dictionary = colony.request_seal(seal_cell)
	_assert_true(request.ok, "Player can request a seal in connected excavated space")
	for _tick: int in range(300):
		colony.fixed_tick(0.05)
		if world.is_sealed(seal_cell):
			break
	_assert_true(world.is_sealed(seal_cell), "Mouse autonomously hauls material and constructs the requested seal")
	_assert_equal(colony.get_item_system().get_total_count(ItemSystemScript.GENERAL_MATERIAL), 2, "Seal construction consumes exactly one General Material")
	_assert_equal(colony.get_seal_system().get_completed_count(), 1, "Seal completion is recorded exactly once")
	_assert_true(not context.path_service.is_walkable(seal_cell), "Completed seal immediately updates path topology")
	for mouse: MouseAgent in colony.get_mice():
		_assert_true(mouse.current_cell != seal_cell, "Seal construction leaves its worker on an adjacent safe work cell")
	var dig_result: Dictionary = context.dig_system.designate_path([seal_cell])
	_assert_true(dig_result.ok, "Ordinary DIG designation can target a constructed seal")
	for _tick: int in range(300):
		colony.fixed_tick(0.05)
		if not world.is_sealed(seal_cell):
			break
	_assert_true(not world.is_sealed(seal_cell) and world.is_traversable(seal_cell), "Autonomous digging removes the seal and restores the original passage")
	_assert_equal(colony.get_item_system().get_total_count(ItemSystemScript.GENERAL_MATERIAL), 2, "Removing a seal does not duplicate refunded material")


func _test_wet_seal_displacement_conserves_water() -> void:
	var context := _context()
	var world = context.world
	var colony = context.colony
	var seal_cell := Vector2i(7, 3)
	world.set_water_units(seal_cell, 3)
	colony.add_item_pile(ItemSystemScript.GENERAL_MATERIAL, Vector2i(3, 3), 1)
	var request: Dictionary = colony.request_seal(seal_cell)
	_assert_true(request.ok, "Wet open cell remains a legal containment request")
	for _tick: int in range(300):
		colony.fixed_tick(0.05)
		if world.is_sealed(seal_cell):
			break
	var total_water := 0
	for index: int in range(world.width * world.height):
		total_water += world.get_water_units(world.index_to_cell(index))
	_assert_true(world.is_sealed(seal_cell), "Seal completion can displace a shallow local pool into available adjacent capacity")
	_assert_equal(world.get_water_units(seal_cell), 0, "No inaccessible water remains inside the solid seal cell")
	_assert_equal(total_water, 3, "Wet seal displacement conserves all water units")


func _test_earthworks() -> void:
	var context := _context()
	var world = context.world
	var colony = context.colony
	var works = colony.get_seal_system()
	var items = colony.get_item_system()
	var target := Vector2i(6, 5)
	_assert_true(not works.preview_build("SOIL", [target + Vector2i.UP]).ok, "Soil cannot float")
	_assert_true(works.preview_build("SOIL", [target, target + Vector2i.UP]).ok, "A supported mud column can be planned together")
	_assert_true(works.request_build("SOIL", [target]).ok, "A supported backfill plan can wait for dirt")
	_assert_true(not works.complete_seal(target, 1, "GENERAL_MATERIAL").ok, "A stale delivery cannot spend wood on a mud plan")
	var saved: Dictionary = works.to_save_data()
	works.cancel_request(target)
	_assert_true(works.apply_save_data(saved).ok and works.has_request(target), "Pending earthworks survive save and restore")
	_assert_true(not works.apply_save_data({"pending": [[1, "SOIL", -1, 0]]}).ok and works.has_request(target), "Invalid queues cannot overwrite existing plans")
	var source := Vector2i(4, 6)
	context.dig_system.designate_path([source])
	for _tick: int in range(500):
		colony.fixed_tick(0.05)
		if world.is_backfill(target):
			break
	_assert_true(world.is_backfill(target) and world.is_solid(target), "A mouse digs, transports soil, and creates solid ground")
	_assert_equal(items.get_total_count("SOIL"), 0, "One backfill consumes one excavated soil")
	var restored := GridScript.new(world.width, world.height)
	_assert_true(restored.apply_save_data(world.to_save_data()).ok and restored.is_backfill(target), "Backfill survives world save and restore")
	context.dig_system.designate_path([target])
	for _tick: int in range(300):
		colony.fixed_tick(0.05)
		if world.is_traversable(target):
			break
	_assert_equal(items.get_total_count("SOIL"), 1, "Re-excavating a mud block recovers exactly one soil")
	_assert_true(not world.is_backfill(target), "Re-excavating removes the fill marker")
	context.dig_system.designate_path([target + Vector2i.DOWN])
	for _tick: int in range(300):
		colony.fixed_tick(0.05)
		if items.get_total_count("SOIL") == 2:
			break
	_assert_equal(items.get_total_count("SOIL"), 2, "Ordinary soil also drops once")
	_assert_equal(items.get_piles().size(), 1, "Nearby soil merges without a hauling job")


func _test_pillar_loss() -> void:
	var context := _context()
	var world = context.world
	var colony = context.colony
	var ground := Vector2i(5, 6)
	world.set_excavated(ground + Vector2i.LEFT, true)  # Accessible side tunnel below the pillar.
	_assert_true(world.backfill(ground + Vector2i.UP) and world.backfill(ground + Vector2i.UP * 2), "Earth stacks above a firm base")
	_assert_true(context.dig_system.designate_path([ground]).ok, "The pillar footing can be excavated")
	for _tick: int in range(300):
		colony.fixed_tick(0.05)
		if world.is_traversable(ground):
			break
	_assert_true(world.is_traversable(ground + Vector2i.UP * 2), "Removing support dislodges stacked earth")
	_assert_equal(colony.get_item_system().get_total_count("SOIL"), 3, "Two dislodged blocks and one excavated tile are conserved")
	_assert_equal(colony.get_item_system().get_count_at(ground), 3, "Loose soil settles on the lower floor")


func _test_platforms() -> void:
	var context := _context(true)
	var world = context.world
	var colony = context.colony
	var works = colony.get_seal_system()
	var deck: Array[Vector2i] = []
	for x: int in range(1, 7):
		deck.append(Vector2i(x, 3))
	_assert_true(works.preview_build("PLATFORM", deck.slice(0, 2)).ok, "Two-cell cantilever is legal")
	_assert_true(not works.preview_build("PLATFORM", deck.slice(0, 3)).ok, "Three-cell cantilever is rejected")
	world.set_excavated(Vector2i(8, 3), false)
	_assert_true(not works.preview_build("PLATFORM", deck + [Vector2i(7, 3)]).ok, "Seven-cell span is rejected")
	world.set_excavated(Vector2i(7, 3), false)
	world.set_excavated(Vector2i(7, 4), false)  # Wall can be climbed from the pit floor.
	var plan: Dictionary = works.request_build("PLATFORM", deck)
	_assert_true(plan.ok and plan.material_required == 6, "A six-cell bridge costs six materials")
	colony.add_item_pile("GENERAL_MATERIAL", Vector2i(2, 4), 6)
	for _tick: int in range(900):
		colony.fixed_tick(0.05)
		if world.get_platform_cells().size() == 6:
			break
	_assert_equal(world.get_platform_cells().size(), 6, "Mice complete a bridge from the edges")
	_assert_true(world.has_floor(deck[3]) and world.is_traversable(deck[3]), "Bridge floor remains open to traffic")
	_assert_equal(colony.get_item_system().get_total_count("GENERAL_MATERIAL"), 0, "Bridge is paid per segment")
	var restored := GridScript.new(world.width, world.height)
	_assert_true(restored.apply_save_data(world.to_save_data()).ok and restored.has_floor(deck[3]), "Completed bridge and support survive loading")
	_assert_true(works.request_dismantle(deck[5]).ok, "A completed platform can be marked for removal")
	var service = preload("res://src/infrastructure/persistence/save_service.gd")
	var path := OS.get_temp_dir().path_join("digdown-earth-%s.json" % OS.get_process_id())
	var document := {"header": service.build_header(7, 42), "world": world.to_save_data(), "colony": colony.to_save_data()}
	var write: Dictionary = service.save_game(path, document)
	var read: Dictionary = service.load_game(path)
	_assert_true(write.ok and read.ok, "Earthworks pass the real JSON save service")
	if read.ok:
		var loaded := _context(true)
		_assert_true(loaded.world.apply_save_data(read.data.world).ok and loaded.colony.apply_save_data(read.data.colony).ok, "Restore the world and pending platform removal from JSON")
		_assert_true(loaded.world.has_floor(deck[3]) and loaded.colony.get_seal_system().has_request(deck[5]), "Loaded bridge supports workers until removal")
		for _tick: int in range(300):
			loaded.colony.fixed_tick(0.05)
			if not loaded.world.has_platform(deck[5]):
				break
		_assert_true(not loaded.world.has_platform(deck[5]), "A worker dismantles the requested segment after loading")
		_assert_equal(loaded.colony.get_item_system().get_total_count("GENERAL_MATERIAL"), 1, "Dismantling refunds one physical material")
		_assert_true(not loaded.colony.get_seal_system().request_dismantle(deck[5]).ok, "A segment cannot be salvaged twice")
		DirAccess.remove_absolute(path)
	world.set_excavated(Vector2i(7, 4), true)
	world.set_excavated(Vector2i(7, 3), true)
	_assert_true(not world.has_floor(deck[3]) and world.has_floor(deck[1]), "Removing an anchor disables unsupported decking beyond two cells")


func _context(grounded: bool = false) -> Dictionary:
	var balance := _balance()
	balance.pathfinding.grounded_movement = grounded
	var world := GridScript.new(10, 8, 4)
	for y: int in range(world.height):
		for x: int in range(world.width):
			var open := x >= 1 and x <= 8 and y >= 2 and y <= 5
			world.initialize_cell(Vector2i(x, y), CellDataScript.TerrainMaterial.SOFT_SOIL, open)
	world.metadata.start_cell = Vector2i(2, 3)
	var path_service := PathServiceScript.new()
	path_service.configure(world, balance)
	var dig_system := DigSystemScript.new()
	dig_system.configure(world, path_service, balance)
	var colony := ColonySimulationScript.new()
	colony.configure(world, path_service, dig_system, balance)
	return {
		"world": world,
		"path_service": path_service,
		"dig_system": dig_system,
		"colony": colony,
	}


func _balance() -> Dictionary:
	return {
		"initial_mouse_count": 2,
		"digging": {"base_dig_seconds": 0.8, "simulation_step_seconds": 0.05},
		"mouse": {
			"move_cells_per_second": 6.0,
			"dig_work_per_second": 1.0,
			"initial_hunger": 0.0,
			"hunger_per_second": 0.0,
			"initial_rest": 1.0,
			"rest_drain_per_second": 0.0,
		},
		"jobs": {
			"dig_priority": 10.0,
			"seal_priority": 35.0,
			"haul_priority": 20.0,
			"emergency_priority": 100.0,
			"travel_cost_weight": 0.25,
			"unreachable_retry_seconds": 0.2,
		},
		"pathfinding": {"max_walkable_water_units": 3},
		"zones": {"storage_capacity_per_cell": 12, "sleeping_capacity_per_cell": 1},
	}


func _assert_true(condition: bool, description: String) -> void:
	results.append({"passed": condition, "description": description, "details": "" if condition else "Expected true"})


func _assert_equal(actual: Variant, expected: Variant, description: String) -> void:
	var passed: bool = actual == expected
	results.append({"passed": passed, "description": description, "details": "" if passed else "Expected %s, got %s" % [expected, actual]})
