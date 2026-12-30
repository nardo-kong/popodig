class_name SealSystem
extends RefCounted

const WorldGridScript = preload("res://src/domain/world/world_grid.gd")

signal seal_requested(request_id: int, cell: Vector2i)
signal seal_completed(request_id: int, cell: Vector2i)
signal seal_cancelled(request_id: int, cell: Vector2i, reason_code: String)

const REASON_OK := "OK"
const REASON_OUT_OF_BOUNDS := "OUT_OF_BOUNDS"
const REASON_NOT_OPEN := "NOT_OPEN"
const REASON_EXTERIOR := "EXTERIOR"
const REASON_ALREADY_SEALED := "ALREADY_SEALED"
const REASON_ALREADY_REQUESTED := "ALREADY_REQUESTED"
const REASON_REQUEST_NOT_FOUND := "REQUEST_NOT_FOUND"
const REASON_INSUFFICIENT_MATERIAL := "INSUFFICIENT_MATERIAL"
const REASON_WATER_DISPLACEMENT_BLOCKED := "WATER_DISPLACEMENT_BLOCKED"

var _world
var _items
var _dig
var _occupied: Callable
var _water_system
var _requests: Dictionary = {}
var _next_request_id := 1
var _completed_count := 0


var _features

func blocks_backfill(cell: Vector2i) -> bool:
	var id: int = _world.get_feature_id(cell)
	if id < 0:return false
	var feature = _features.get_feature(id) if _features != null else null
	# Empty cavern volume is not a resource, even when its feature id persists.
	return feature == null or feature.type_id != "natural_cavity"

func configure(world_grid, water_system = null, item_system = null, dig_system = null, features = null) -> void:
	_features = features
	if _dig != null and _dig.soil_recovered.is_connected(_recover_soil):
		_dig.soil_recovered.disconnect(_recover_soil)
	_items = item_system
	_dig = dig_system
	if _dig != null and _items != null:
		_dig.soil_recovered.connect(_recover_soil)
	if _world != null and _world.cell_changed.is_connected(_on_world_cell_changed):
		_world.cell_changed.disconnect(_on_world_cell_changed)
	_world = world_grid
	_water_system = water_system
	_requests.clear()
	_next_request_id = 1
	_completed_count = 0
	if _world != null:
		_world.cell_changed.connect(_on_world_cell_changed)


func set_occupancy_filter(filter: Callable) -> void:
	_occupied = filter


func _recover_soil(cell: Vector2i) -> void:
	var origin := cell
	# Merge only across open cells, never through a wall or into a warehouse.
	# A loose clod lands on the first floor below the excavation.
	while not _world.has_floor(cell) and _world.is_traversable(cell + Vector2i.DOWN):
		cell += Vector2i.DOWN
	var nearby := {cell: true}
	for neighbor: Vector2i in _world.get_cardinal_neighbors(cell):
		if _world.is_traversable(neighbor):
			nearby[neighbor] = true
			for second: Vector2i in _world.get_cardinal_neighbors(neighbor):
				if _world.is_traversable(second):
					nearby[second] = true
	for pile in _items.get_piles():
		if pile.item_type == "SOIL" and nearby.has(pile.cell) and not _world.has_floor(pile.cell) and pile.reserved_count == 0:
			var landing: Vector2i = pile.cell
			while not _world.has_floor(landing) and _world.is_traversable(landing + Vector2i.DOWN):
				landing += Vector2i.DOWN
			if landing == cell and _items.get_cell_capacity(cell) <= 0:
				_items.get_pile(pile.pile_id).cell = cell
				_items.add_pile("SOIL", cell, 1)
				return
		if pile.item_type == "SOIL" and nearby.has(pile.cell) and _world.has_floor(pile.cell) and _items.get_cell_capacity(pile.cell) <= 0:
			if _items.add_pile("SOIL", pile.cell, 1) >= 0:
				return
	if _items.get_cell_capacity(cell) <= 0 and _items.add_pile("SOIL", cell, 1) >= 0:
		return
	for candidate: Vector2i in nearby:
		if _items.get_cell_capacity(candidate) <= 0 and _items.add_pile("SOIL", candidate, 1) >= 0:
			return
	# A fully stocked floor can catch a falling clod. The original open
	# excavation remains a valid fallback when every nearby slot is reserved.
	_items.add_pile("SOIL", origin, 1)


func preview_build(kind: String, cells: Array) -> Dictionary:
	var result := {
		"ok": false, "reason_code": "INVALID_PLAN",
		"material_type": "METAL" if kind=="LIFT" else "SOIL" if kind == "SOIL" else "GENERAL_MATERIAL",
		"material_required": cells.size(),
	}
	if cells.is_empty() or kind not in ["LADDER", "LIFT", "SOIL", "PLATFORM"]:
		return result
	var planned := {}
	for cell: Vector2i in cells:
		var reason := inspect_request(cell)
		if reason != REASON_OK:
			result.reason_code = reason
			return result
		if planned.has(cell) or _world.is_protected(cell) or _world.has_platform(cell):
			return result
		if kind == "SOIL" and (_world.get_zone_id(cell) >= 0 or _world.get_zone_id(cell + Vector2i.DOWN) >= 0 or blocks_backfill(cell)):
			result.reason_code = "OCCUPIED"
			return result
		planned[cell] = true
	for cell: Vector2i in cells:
		var below := cell + Vector2i.DOWN
		if kind == "SOIL" and not _world.is_solid(below) and not planned.has(below):
			result.reason_code = "NO_SUPPORT"
			return result
		if kind == "PLATFORM" and not _world.platform_supported(cell, planned):
			result.reason_code = "SPAN_TOO_LONG"
			return result
	result.ok = true
	result.reason_code = REASON_OK
	return result


func request_build(kind: String, cells: Array) -> Dictionary:
	var result := preview_build(kind, cells)
	if not result.ok:
		return result
	for cell: Vector2i in cells:
		_requests[cell] = {
			"request_id": _next_request_id, "cell": cell, "kind": kind,
			"material_type": result.material_type, "material_required": 1, "blocked": false,
		}
		_next_request_id += 1
		_world.mark_region_dirty(Rect2i(cell, Vector2i.ONE), WorldGridScript.CHANGE_TERRAIN)
	return result


func request_dismantle(cell: Vector2i) -> Dictionary:
	if not _world.has_platform(cell) and not _world.transit.has(cell):
		return _result(false, "NO_PLATFORM", -1, cell)
	if _requests.has(cell):
		return _result(false, REASON_ALREADY_REQUESTED, -1, cell)
	var id := _next_request_id
	_next_request_id += 1
	_requests[cell] = {
		"request_id": id, "cell": cell, "kind": "DISMANTLE",
		"material_type": "", "material_required": 0, "blocked": false,
	}
	_world.mark_region_dirty(Rect2i(cell, Vector2i.ONE), WorldGridScript.CHANGE_TERRAIN)
	return _result(true, REASON_OK, id, cell)


func _can_build(request: Dictionary) -> bool:
	var cell: Vector2i = request.cell
	match request.get("kind", "SEAL"):
		"DISMANTLE":
			return _world.has_platform(cell) or _world.transit.has(cell)
		"SOIL":
			return (
				_world.get_zone_id(cell + Vector2i.DOWN) < 0 and
				_world.is_solid(cell + Vector2i.DOWN) and _world.get_zone_id(cell) < 0
				and not _world.is_protected(cell) and not _world.has_platform(cell)
				and not _world.is_backfill(cell)
			)
		"PLATFORM":
			var planned := {}
			for other: Vector2i in _requests:
				if _requests[other].get("kind", "") == "PLATFORM":
					planned[other] = true
			if not _world.platform_supported(cell, planned):
				return false
			# Build from an actual edge. Longer bridges become usable when joined.
			for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
				if _world.is_solid(cell + side) or _world.has_floor(cell + side) or _world.has_platform(cell + side):
					return true
			return _world.is_solid(cell + Vector2i.DOWN)
	return true


func request_seal(cell: Vector2i) -> Dictionary:
	var reason := inspect_request(cell)
	if reason != REASON_OK:
		return _result(false, reason, -1, cell)
	var request := {
		"request_id": _next_request_id,
		"cell": cell,
		"material_type": "GENERAL_MATERIAL",
		"material_required": 1,
		"blocked": false,
	}
	_next_request_id += 1
	_requests[cell] = request
	_world.mark_region_dirty(Rect2i(cell, Vector2i.ONE), WorldGridScript.CHANGE_TERRAIN)
	seal_requested.emit(int(request.request_id), cell)
	return _result(true, REASON_OK, int(request.request_id), cell)


func inspect_request(cell: Vector2i) -> String:
	if _world == null or not _world.is_in_bounds(cell):
		return REASON_OUT_OF_BOUNDS
	if _world.is_exterior(cell):
		return REASON_EXTERIOR
	if _world.is_sealed(cell) or _world.has_platform(cell) or _world.transit.has(cell):
		return REASON_ALREADY_SEALED
	if _requests.has(cell):
		return REASON_ALREADY_REQUESTED
	if not _world.is_excavated(cell):
		return REASON_NOT_OPEN
	return REASON_OK


func complete_seal(cell: Vector2i, delivered_material: int, item_type: String = "GENERAL_MATERIAL") -> Dictionary:
	var request: Dictionary = _requests.get(cell, {})
	if request.is_empty():
		return _result(false, REASON_REQUEST_NOT_FOUND, -1, cell)
	if delivered_material != int(request.material_required) or item_type != request.material_type:
		return _result(false, REASON_INSUFFICIENT_MATERIAL, int(request.request_id), cell)
	if not _world.is_excavated(cell) or _world.is_exterior(cell) or _world.is_sealed(cell):
		_cancel_internal(cell, REASON_NOT_OPEN)
		return _result(false, REASON_NOT_OPEN, int(request.request_id), cell)
	if not _can_build(request):
		return _result(false, "NO_SUPPORT", int(request.request_id), cell)
	var kind: String = request.get("kind", "SEAL")
	if kind == "SOIL":
		if _occupied.is_valid() and _occupied.call(cell):
			return _result(false, "OCCUPIED", int(request.request_id), cell)
		if _items != null and not _items.clear_for_backfill(cell):
			return _result(false, "OCCUPIED", int(request.request_id), cell)
	if kind not in ["PLATFORM", "DISMANTLE","LADDER","LIFT"] and not _displace_water(cell):
		request.blocked = true
		_requests[cell] = request
		return _result(false, REASON_WATER_DISPLACEMENT_BLOCKED, int(request.request_id), cell)
	var built := false
	match kind:
		"DISMANTLE":
			if _items == null or _items.add_pile("METAL" if _world.transit.get(cell)=="LIFT" else "GENERAL_MATERIAL", cell, 1) < 0:
				return _result(false, "NO_REFUND_SPACE", int(request.request_id), cell)
			built = _world.remove_platform(cell) if _world.has_platform(cell) else _world.set_transit(cell,"")
		"LADDER","LIFT":
			built=_world.set_transit(cell,kind)
		"PLATFORM":
			built = _world.build_platform(cell)
		"SOIL":
			built = _world.backfill(cell)
		"SEAL":
			built = _world.set_sealed(cell, true)
	if not built:
		return _result(false, REASON_NOT_OPEN, int(request.request_id), cell)
	_requests.erase(cell)
	_world.mark_region_dirty(Rect2i(cell, Vector2i.ONE), WorldGridScript.CHANGE_TERRAIN)
	if _water_system != null:
		_water_system.wake_region(cell)
	if kind == "SEAL":
		_completed_count += 1
		seal_completed.emit(int(request.request_id), cell)
	return _result(true, REASON_OK, int(request.request_id), cell)


func cancel_request(cell: Vector2i) -> Dictionary:
	if not _requests.has(cell):
		return _result(false, REASON_REQUEST_NOT_FOUND, -1, cell)
	var request: Dictionary = _requests[cell]
	_cancel_internal(cell, "PLAYER_CANCELLED")
	return _result(true, REASON_OK, int(request.request_id), cell)


func has_request(cell: Vector2i) -> bool:
	return _requests.has(cell)


func get_requests() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var stale: Array[Vector2i] = []
	for cell: Vector2i in _requests:
		if not _world.is_excavated(cell) or _world.is_exterior(cell) or _world.is_sealed(cell):
			stale.append(cell)
		elif not bool((_requests[cell] as Dictionary).get("blocked", false)) and _can_build(_requests[cell]):
			result.append((_requests[cell] as Dictionary).duplicate(true))
	for cell: Vector2i in stale:
		_cancel_internal(cell, REASON_NOT_OPEN)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.request_id) < int(b.request_id)
	)
	return result


func get_completed_count() -> int:
	return _completed_count


func _displace_water(cell: Vector2i) -> bool:
	var units: int = int(_world.get_water_units(cell))
	if units <= 0:
		return true
	var capacity := 4 if _water_system == null else int(_water_system.get_cell_capacity())
	var candidates: Array[Vector2i] = []
	var free_total := 0
	for neighbor: Vector2i in _world.get_cardinal_neighbors(cell):
		if not _world.is_excavated(neighbor) or _world.is_exterior(neighbor) or _world.is_sealed(neighbor):
			continue
		var free := maxi(0, capacity - int(_world.get_water_units(neighbor)))
		if free <= 0:
			continue
		candidates.append(neighbor)
		free_total += free
	if free_total < units:
		return false
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y > b.y or (a.y == b.y and _world.cell_to_index(a) < _world.cell_to_index(b))
	)
	var remaining := units
	for target: Vector2i in candidates:
		var current: int = int(_world.get_water_units(target))
		var amount := mini(remaining, capacity - current)
		_world.set_water_units(target, current + amount)
		remaining -= amount
		if _water_system != null:
			_water_system.wake_region(target)
		if remaining <= 0:
			break
	_world.set_water_units(cell, 0)
	return remaining == 0


func _cancel_internal(cell: Vector2i, reason_code: String) -> void:
	var request: Dictionary = _requests.get(cell, {})
	if request.is_empty():
		return
	_requests.erase(cell)
	_world.mark_region_dirty(Rect2i(cell, Vector2i.ONE), WorldGridScript.CHANGE_TERRAIN)
	seal_cancelled.emit(int(request.request_id), cell, reason_code)


func _on_world_cell_changed(changed_cell: Vector2i, change_flags: int) -> void:
	if change_flags == 0:
		return
	for cell: Vector2i in _requests:
		if absi(cell.x - changed_cell.x) + absi(cell.y - changed_cell.y) > 1:
			continue
		var request: Dictionary = _requests[cell]
		if bool(request.get("blocked", false)):
			request.blocked = false
			_requests[cell] = request


func _result(ok: bool, reason_code: String, request_id: int, cell: Vector2i) -> Dictionary:
	return {
		"ok": ok,
		"reason_code": reason_code,
		"request_id": request_id,
		"cell": cell,
	}


func to_save_data() -> Dictionary:
	var pending: Array = []
	for cell: Vector2i in _requests:
		var request: Dictionary = _requests[cell]
		pending.append([request.request_id, request.get("kind", "SEAL"), cell.x, cell.y])
	return {"pending": pending, "next_id": _next_request_id}


func apply_save_data(data: Dictionary) -> Dictionary:
	var restored := {}
	var ids := {}
	var next_id := maxi(1, int(data.get("next_id", 1)))
	if data.get("pending", []) is not Array:
		return {"ok": false, "error": "invalid construction queue"}
	for entry: Variant in data.get("pending", []):
		if entry is not Array or entry.size() != 4 or entry[1] not in ["LADDER", "LIFT", "SOIL", "PLATFORM", "SEAL", "DISMANTLE"]:
			return {"ok": false, "error": "invalid construction request"}
		for field: int in [0, 2, 3]:
			if (entry[field] is not int and entry[field] is not float) or int(entry[field]) != entry[field]:
				return {"ok": false, "error": "invalid construction coordinate"}
		var cell := Vector2i(int(entry[2]), int(entry[3]))
		var id := int(entry[0])
		if id < 1 or ids.has(id) or restored.has(cell) or not _world.is_traversable(cell) or (_world.has_platform(cell) or _world.transit.has(cell)) != (entry[1] == "DISMANTLE"):
			return {"ok": false, "error": "invalid construction site"}
		ids[id] = true
		next_id = maxi(next_id, id + 1)
		restored[cell] = {
			"request_id": id, "cell": cell, "kind": entry[1], "blocked": false,
			"material_type": {"SOIL": "SOIL", "LIFT":"METAL", "DISMANTLE": ""}.get(entry[1], "GENERAL_MATERIAL"),
			"material_required": 0 if entry[1] == "DISMANTLE" else 1,
		}
	_requests = restored
	_next_request_id = next_id
	return {"ok": true, "error": ""}
