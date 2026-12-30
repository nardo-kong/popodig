class_name StabilitySystem
extends RefCounted

# Phase 8 local stability model (docs/systems/09_STABILITY_COLLAPSE_SPEC.md).
# Stability is local, legible, and bounded: horizontal roof spans between
# supports warn through escalating bands, then collapse within a configured
# radius. No global load paths are calculated.

signal warning_changed(cell: Vector2i, level: int)
signal critical_warning(cells: Array)
signal region_collapsed(cells: Array, absorbed_water_units: int)
signal danger_cleared()

const WorldGridScript = preload("res://src/domain/world/world_grid.gd")
const CellDataScript = preload("res://src/domain/world/cell_data.gd")

const LEVEL_STABLE := 0
const LEVEL_CRUMBS := 1
const LEVEL_CRACKING := 2
const LEVEL_CRITICAL := 3

const REASON_OK := "OK"
const REASON_OUT_OF_BOUNDS := "OUT_OF_BOUNDS"
const REASON_NOT_OPEN := "NOT_OPEN"
const REASON_EXTERIOR := "EXTERIOR"
const REASON_NO_ROOF := "NO_ROOF"
const REASON_ALREADY_REINFORCED := "ALREADY_REINFORCED"
const REASON_ALREADY_REQUESTED := "ALREADY_REQUESTED"
const REASON_REQUEST_NOT_FOUND := "REQUEST_NOT_FOUND"
const REASON_INSUFFICIENT_MATERIAL := "INSUFFICIENT_MATERIAL"

const SUPPORT_FEATURE_TYPES: Array[String] = ["root_cluster", "rock_mass"]

# Mirrors config/balance/core.json "stability"; balance values override.
const DEFAULT_CONFIG := {
	"span_short": 6,
	"span_moderate": 12,
	"span_high": 24,
	"crumbs_ratio": 0.6,
	"cracking_ratio": 0.85,
	"critical_grace_seconds": 8.0,
	"max_collapse_radius": 3,
	"reinforce_material_per_cell": 1,
	"item_damage_fraction": 0.25,
}

var revision := 0
var impact_cells := {}
var posts := {} # roof -> built foot and recipe
var spans := {} # open ceiling cell -> shared assessment
var _world
var _feature_registry
var _dig_system
var _water_system
var _config: Dictionary = {}
var _thresholds: Array[int] = [35, 60, 80]
var _span_by_material := {}
var _crumbs_ratio := 0.6
var _cracking_ratio := 0.85
var _critical_grace_seconds := 8.0
var _max_collapse_radius := 3
var _reinforce_material_required := 1

var _pending_rows: Dictionary = {}
var _deadlines: Dictionary = {}
var _requests: Dictionary = {}
var _next_request_id := 1
var _completed_count := 0
var _critical_cells: Dictionary = {}
var _absorbed_water_units := 0
var _collapsed_cells_total := 0
var _mutating := false
var _safe_start_radius := 0


func configure(
	world_grid,
	feature_registry,
	dig_system,
	water_system,
	balance: Dictionary = {},
	instability_thresholds: Array = []
) -> void:
	_disconnect_sources()
	_world = world_grid
	_feature_registry = feature_registry
	_dig_system = dig_system
	_water_system = water_system
	_config = DEFAULT_CONFIG.duplicate()
	_config.merge(balance.get("stability", {}), true)
	_safe_start_radius = maxi(0, int(_config.get("safe_start_radius", 0)))
	_span_by_material = {
		CellDataScript.TerrainMaterial.LOOSE_SOIL: maxi(1, int(_config.get("span_short", 3))),
		CellDataScript.TerrainMaterial.DAMP_CLAY: maxi(1, int(_config.get("span_short", 3))),
		CellDataScript.TerrainMaterial.SOFT_SOIL: maxi(1, int(_config.get("span_moderate", 6))),
		CellDataScript.TerrainMaterial.ROOT_SOIL: maxi(1, int(_config.get("span_moderate", 6))),
		CellDataScript.TerrainMaterial.STONE: maxi(1, int(_config.get("span_high", 12))),
		CellDataScript.TerrainMaterial.FOUNDATION: maxi(1, int(_config.get("span_high", 12))),
	}
	_crumbs_ratio = clampf(float(_config.get("crumbs_ratio", 0.6)), 0.01, 0.99)
	_cracking_ratio = clampf(float(_config.get("cracking_ratio", 0.85)), _crumbs_ratio, 1.0)
	_critical_grace_seconds = maxf(0.0, float(_config.get("critical_grace_seconds", 8.0)))
	_max_collapse_radius = maxi(1, int(_config.get("max_collapse_radius", 3)))
	_reinforce_material_required = maxi(1, int(_config.get("reinforce_material_per_cell", 1)))
	var thresholds := instability_thresholds if instability_thresholds.size() == 3 else [35, 60, 80]
	_thresholds = [int(thresholds[0]), int(thresholds[1]), int(thresholds[2])]
	if _thresholds[0] <= 0 or _thresholds[1] <= _thresholds[0] or _thresholds[2] <= _thresholds[1]:
		_thresholds = [35, 60, 80]
	impact_cells.clear()
	posts.clear()
	spans.clear()
	_pending_rows.clear()
	_deadlines.clear()
	_requests.clear()
	_next_request_id = 1
	_completed_count = 0
	_critical_cells.clear()
	_absorbed_water_units = 0
	_collapsed_cells_total = 0
	if _world != null:
		_world.cell_changed.connect(_on_world_cell_changed)
		_evaluate_row_range(0, _world.height - 1)
	if _dig_system != null:
		_dig_system.cell_excavated.connect(_on_cell_excavated)


func _evaluate_row_range(from_row: int, to_row: int) -> void:
	if _world == null:
		return
	for row: int in range(maxi(0, from_row), mini(_world.height - 1, to_row) + 1):
		_evaluate_row(row)
	_update_impact()


func fixed_tick(delta_seconds: float) -> Dictionary:
	var result := {
		"rows_evaluated": 0,
		"collapses": 0,
		"cells_filled": 0,
		"critical_cells": _critical_cells.size(),
	}
	if delta_seconds <= 0.0 or _world == null:
		return result
	if not _pending_rows.is_empty():
		result.rows_evaluated += _drain_pending_rows(256)
	result.collapses += _advance_deadlines(delta_seconds)
	if not _pending_rows.is_empty():
		result.rows_evaluated += _drain_pending_rows(256)
	result.cells_filled = _collapsed_cells_total
	result.critical_cells = _critical_cells.size()
	return result


func request_reinforce(cell: Vector2i, material := "GENERAL_MATERIAL") -> Dictionary:
	if material not in ["GENERAL_MATERIAL","STONE","METAL"]:
		return _result(false,"INVALID_MATERIAL",-1,cell)
	var reason := inspect_request(cell)
	if reason != REASON_OK:
		return _result(false, reason, -1, cell)
	var request := {
		"request_id": _next_request_id,
		"cell": cell,
		"material_type": material,
		"material_required": _reinforce_material_required,
	}
	_next_request_id += 1
	_requests[cell] = request
	_mark_region_dirty(cell)
	return _result(true, REASON_OK, int(request.request_id), cell)


func inspect_request(cell: Vector2i) -> String:
	if _world == null or not _world.is_in_bounds(cell):
		return REASON_OUT_OF_BOUNDS
	if _world.is_exterior(cell):
		return REASON_EXTERIOR
	if not _world.is_traversable(cell):
		return REASON_NOT_OPEN
	if _world.is_reinforced(cell + Vector2i.UP):
		return REASON_ALREADY_REINFORCED
	if _requests.has(cell):
		return REASON_ALREADY_REQUESTED
	if not _world.is_solid(cell + Vector2i.UP):
		return REASON_NO_ROOF
	return REASON_OK


func complete_reinforcement(cell: Vector2i, delivered_material: int) -> Dictionary:
	var request: Dictionary = _requests.get(cell, {})
	if request.is_empty():
		return _result(false, REASON_REQUEST_NOT_FOUND, -1, cell)
	if delivered_material < int(request.material_required):
		return _result(false, REASON_INSUFFICIENT_MATERIAL, int(request.request_id), cell)
	if inspect_request(cell) == REASON_OUT_OF_BOUNDS or not _world.is_traversable(cell):
		_cancel_internal(cell, REASON_NOT_OPEN)
		return _result(false, REASON_NOT_OPEN, int(request.request_id), cell)
	var roof := cell + Vector2i.UP
	if not _world.is_solid(roof) or _world.is_reinforced(roof):
		_cancel_internal(cell, REASON_NO_ROOF)
		return _result(false, REASON_NO_ROOF, int(request.request_id), cell)
	_mutating = true
	var foot = post_foot(cell)
	posts[roof] = {"foot":foot,"material":request.material_type}
	_world.set_reinforced(roof, true)
	_mutating = false
	_requests.erase(cell)
	_completed_count += 1
	_queue_row_range(cell.y - 2, cell.y + 2)
	_mark_region_dirty(cell)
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
	for cell: Vector2i in _requests:
		result.append((_requests[cell] as Dictionary).duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.request_id) < int(b.request_id)
	)
	return result


func get_completed_count() -> int:
	return _completed_count


func get_warning_level(cell: Vector2i) -> int:
	if _world == null or not _world.is_in_bounds(cell):
		return LEVEL_STABLE
	var value: int = _world.get_stability_base(cell)
	if value < _thresholds[0]:
		return LEVEL_STABLE
	if value < _thresholds[1]:
		return LEVEL_CRUMBS
	if value < _thresholds[2]:
		return LEVEL_CRACKING
	return LEVEL_CRITICAL


func get_warning_level_name(level: int) -> String:
	match level:
		LEVEL_CRUMBS:
			return "CRUMBS"
		LEVEL_CRACKING:
			return "CRACKING"
		LEVEL_CRITICAL:
			return "CRITICAL"
		_:
			return "STABLE"


func is_job_blocked(cell: Vector2i) -> bool:
	return get_warning_level(cell) == LEVEL_CRITICAL


func is_danger_active() -> bool:
	return not _critical_cells.is_empty()


func is_cell_in_danger_region(cell: Vector2i) -> bool:
	return impact_cells.has(cell)


func get_danger_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for value: Variant in _critical_cells.keys():
		if value is Vector2i:
			result.append(value as Vector2i)
	return result


func get_absorbed_water_units() -> int:
	return _absorbed_water_units


func get_reinforced_support_bonus(cell: Vector2i) -> int:
	if _world != null and _world.is_in_bounds(cell) and _world.is_reinforced(cell):
		return maxi(1, int(_config.get("span_high", 12)))
	return 0


func get_debug_snapshot() -> Dictionary:
	return {
		"critical_cells": _critical_cells.size(),
		"pending_rows": _pending_rows.size(),
		"reinforce_requests": _requests.size(),
		"reinforce_completed": _completed_count,
		"absorbed_water_units": _absorbed_water_units,
		"collapsed_cells_total": _collapsed_cells_total,
	}


func queue_region(cell: Vector2i) -> void:
	_queue_row_range(cell.y - 2, cell.y + 2)


func _drain_pending_rows(limit: int) -> int:
	# Include both halves of formerly connected stepped ceilings.
	for cell in spans.keys():
		if _pending_rows.has(cell.y-1):
			for member in spans[cell].cells:
				_pending_rows[member.y-1] = true
	var processed := 0
	var keys: Array = _pending_rows.keys()
	keys.sort()
	for row_value: Variant in keys:
		if processed >= limit:
			break
		var row := int(row_value)
		_pending_rows.erase(row_value)
		if row >= 0 and (_world == null or row < _world.height):
			_evaluate_row(row)
		processed += 1
	if processed>0: _update_impact()
	return processed


func _update_impact():
	revision += 1
	impact_cells.clear()
	for p in _critical_cells:
		if spans.has(p) and spans[p].weak==p:
			for cell in fall_zone(spans[p]):
				impact_cells[cell] = p


func post_foot(cell: Vector2i) -> Vector2i:
	while _is_open(cell + Vector2i.DOWN):
		cell += Vector2i.DOWN
	return cell


func _evaluate_row(row_y: int) -> void:
	var covered := {}
	for x in _world.width:
		var roof := Vector2i(x,row_y)
		var cell := roof + Vector2i.DOWN
		if covered.has(cell):
			continue
		if not _is_roof_cell(roof) or _is_support_member(roof):
			spans.erase(cell)
			_apply_warning(cell,LEVEL_STABLE)
			continue
		var info := assess(roof)
		var fresh := false
		for member in info.cells:
			covered[member] = true
			spans[member] = info
			if info.level == LEVEL_CRITICAL and not _critical_cells.has(member) and not _is_safe_start(member):
				fresh = true
			_apply_warning(member,info.level)
		if fresh:
			critical_warning.emit(fall_zone(info))


# Follow an exposed roof only where both sides share open space.
func next_roof(roof: Vector2i, dx: int) -> Vector2i:
	for dy in [0,-1,1]:
		var other := roof + Vector2i(dx,dy)
		if not _is_roof_cell(other):
			continue
		if dy != 0 and not _is_open(Vector2i(other.x if dy < 0 else roof.x, maxi(roof.y,other.y)+1)):
			continue
		return other
	return Vector2i(-1,-1)


func assess(roof: Vector2i) -> Dictionary:
	var cells := [roof + Vector2i.DOWN]
	var anchors := []
	var load_value := 0.0
	for dx in [-1,1]:
		var cursor := roof
		while true:
			var n := next_roof(cursor,dx)
			if n.x < 0:
				var end := cursor + Vector2i(dx,0)
				if _is_grounded_end(end):
					anchors.append(end)
				else:
					load_value += 0.5
				break
			if _is_support_member(n):
				anchors.append(n)
				break
			cursor = n
			if dx < 0: cells.push_front(n+Vector2i.DOWN)
			else: cells.append(n+Vector2i.DOWN)
	var limit := int(_config.span_high)
	var weakest: Vector2i = cells[0]
	var best := -INF
	for i in cells.size():
		var p: Vector2i = cells[i]
		var strength := int(_span_by_material.get(_world.get_material(p+Vector2i.UP),_config.span_moderate))
		limit = mini(limit,strength)
		var wet: bool = _world.get_water_units(p)>0
		load_value += 2.0 if wet else 1.0
		var score := float(mini(i+1,cells.size()-i)) * (2.0 if wet else 1.0) / strength
		if score > best and not _is_safe_start(p) and not _world.is_protected(p):
			weakest = p
			best = score
	var ratio := load_value / maxi(limit,1)
	var level := LEVEL_CRITICAL if ratio>=1 else LEVEL_CRACKING if ratio>=_cracking_ratio else LEVEL_CRUMBS if ratio>=_crumbs_ratio else LEVEL_STABLE
	return {"cells":cells,"anchors":anchors,"weak":weakest,"limit":limit,"load":load_value,"level":level if best > -INF else LEVEL_STABLE}


func preview(cuts: Array, focus := Vector2i(-1,-1)) -> Dictionary:
	if cuts.is_empty(): return {}
	var sim = get_script().new()
	sim._world = _world.forecast_copy()
	sim._feature_registry = _feature_registry
	sim._config = _config
	sim._span_by_material = _span_by_material
	sim._safe_start_radius = _safe_start_radius
	sim._crumbs_ratio = _crumbs_ratio
	sim._cracking_ratio = _cracking_ratio
	var candidates := {}
	for p in cuts:
		if sim._world.set_excavated(p,true):
			for dx in [-1,0,1]:
				for dy in [-2,-1,0]:
					candidates[p+Vector2i(dx,dy)] = true
	for roof in posts:
		if sim.post_foot(roof+Vector2i.DOWN) != posts[roof].foot:
			sim._world.set_reinforced(roof,false)
			candidates[roof] = true
	var worst := {}
	var seen := {}
	for roof in candidates:
		if seen.has(roof) or not sim._is_roof_cell(roof) or sim._is_support_member(roof): continue
		var info: Dictionary = sim.assess(roof)
		for p in info.cells: seen[p+Vector2i.UP] = true
		if focus.x>=0:
			var nearby=false
			for member in info.cells:
				if absi(member.x-focus.x)<=1 and absi(member.y-focus.y)<=2:
					nearby=true
					break
			if not nearby and not posts.has(roof):continue
		if worst.is_empty() or info.level > worst.level or (info.level == worst.level and info.load/info.limit > worst.load/worst.limit):
			worst = info
	return worst


func _is_roof_cell(cell: Vector2i) -> bool:
	if _world.is_exterior(cell) or not _world.is_solid(cell) or _world.is_protected(cell):
		return false
	return _is_open(cell + Vector2i.DOWN)


func _is_grounded_end(cell: Vector2i) -> bool:
	if not _world.is_in_bounds(cell) or _world.is_exterior(cell):
		return true
	if not _world.is_solid(cell):
		return false
	return not _is_open(cell + Vector2i.DOWN)


func _apply_warning(open_cell: Vector2i, level: int) -> void:
	if not _is_open(open_cell) or _is_safe_start(open_cell):
		level = LEVEL_STABLE
	var value := 0
	match level:
		LEVEL_CRUMBS:
			value = _thresholds[0]
		LEVEL_CRACKING:
			value = _thresholds[1]
		LEVEL_CRITICAL:
			value = _thresholds[2] + 5
	if level != LEVEL_CRITICAL and _critical_cells.has(open_cell):
		_deadlines.erase(open_cell)
		_note_critical_removed(open_cell)
	var previous_level := get_warning_level(open_cell)
	if previous_level == level and not (level == LEVEL_CRITICAL and not _deadlines.has(open_cell)):
		return
	_mutating = true
	_world.set_stability_base(open_cell, value)
	_mutating = false
	warning_changed.emit(open_cell, level)
	if level == LEVEL_CRITICAL:
		if not _deadlines.has(open_cell):
			_deadlines[open_cell] = _critical_grace_seconds
		if not _critical_cells.has(open_cell):
			_critical_cells[open_cell] = true
	else:
		_deadlines.erase(open_cell)
		_note_critical_removed(open_cell)


func _note_critical_removed(cell: Vector2i) -> void:
	if _critical_cells.erase(cell) and _critical_cells.is_empty():
		danger_cleared.emit()


func _advance_deadlines(delta_seconds: float) -> int:
	var expired: Array[Vector2i] = []
	for cell_value: Variant in _deadlines.keys():
		if not cell_value is Vector2i:
			continue
		var remaining: float = float(_deadlines[cell_value]) - delta_seconds
		if remaining <= 0.0:
			expired.append(cell_value as Vector2i)
		else:
			_deadlines[cell_value] = remaining
	if expired.is_empty():
		return 0
	expired.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.y < b.y or (a.y == b.y and a.x < b.x)
	)
	var count := 0
	for p in expired:
		if not _deadlines.has(p) or not spans.has(p): continue
		var info: Dictionary = spans[p]
		for member in info.cells:
			if _deadlines.has(member):
				_deadlines[member] = _critical_grace_seconds
		_perform_collapse(info)
		count += 1
	return count


func fall_zone(info: Dictionary) -> Array[Vector2i]:
	var zone: Array[Vector2i] = []
	for cell in info.cells:
		if absi(cell.x-info.weak.x)>mini(1,_max_collapse_radius): continue
		while _is_open(cell) and not _world.is_protected(cell) and not _is_safe_start(cell):
			zone.append(cell)
			cell += Vector2i.DOWN
	return zone


func _perform_collapse(info: Dictionary) -> void:
	var cluster := {}
	for p in fall_zone(info):
		if not _is_open(p+Vector2i.DOWN):
			cluster[p] = true
	var filled: Array[Vector2i] = []
	var cells: Array = cluster.keys()
	cells.sort_custom(func(a: Variant, b: Variant) -> bool:
		var a_cell: Vector2i = a
		var b_cell: Vector2i = b
		return a_cell.y < b_cell.y or (a_cell.y == b_cell.y and a_cell.x < b_cell.x)
	)
	for cell_value: Variant in cells:
		var cell: Vector2i = cell_value
		_displace_water_before_fill(cell, cluster)
		_cancel_internal(cell, "COLLAPSED")
		if _world.set_excavated(cell, false):
			_deadlines.erase(cell)
			_note_critical_removed(cell)
			_world.set_stability_base(cell, 0)
			_world.set_rubble(cell, true)
			filled.append(cell)
	_collapsed_cells_total += filled.size()
	if not filled.is_empty():
		_queue_row_range(filled[0].y - 3, filled[-1].y + 3)
		region_collapsed.emit(filled, 0)


func _displace_water_before_fill(cell: Vector2i, cluster: Dictionary) -> void:
	var units: int = _world.get_water_units(cell)
	if units <= 0:
		return
	var capacity := 4 if _water_system == null else maxi(1, int(_water_system.get_cell_capacity()))
	var candidates: Array[Vector2i] = []
	for neighbor: Vector2i in _world.get_cardinal_neighbors(cell):
		if cluster.has(neighbor) or not _is_open(neighbor):
			continue
		if _world.get_water_units(neighbor) >= capacity:
			continue
		candidates.append(neighbor)
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _world.cell_to_index(a) < _world.cell_to_index(b)
	)
	var remaining := units
	for target: Vector2i in candidates:
		var current: int = _world.get_water_units(target)
		var amount := mini(remaining, capacity - current)
		_world.set_water_units(target, current + amount)
		if _water_system != null:
			_water_system.wake_region(target)
		remaining -= amount
		if remaining <= 0:
			break
	_absorbed_water_units += remaining
	_world.set_water_units(cell, 0)


func _cancel_internal(cell: Vector2i, reason_code: String) -> void:
	var request: Dictionary = _requests.get(cell, {})
	if request.is_empty():
		return
	_requests.erase(cell)
	_mark_region_dirty(cell)


func _is_open(cell: Vector2i) -> bool:
	return _world.is_in_bounds(cell) and _world.is_traversable(cell)


func _is_support_member(cell: Vector2i) -> bool:
	if _world.is_reinforced(cell) or _world.is_sealed(cell):
		return true
	var material: int = _world.get_material(cell)
	if material in [CellDataScript.TerrainMaterial.STONE, CellDataScript.TerrainMaterial.FOUNDATION]:
		return true
	var feature_id: int = _world.get_feature_id(cell)
	if feature_id >= 0 and _feature_registry != null:
		var feature = _feature_registry.get_feature(feature_id)
		if feature != null and String(feature.type_id) in SUPPORT_FEATURE_TYPES:
			return true
	return false


func _queue_row_range(from_row: int, to_row: int) -> void:
	if _world == null:
		return
	for row: int in range(maxi(0, from_row), mini(_world.height - 1, to_row) + 1):
		_pending_rows[row] = true


func _mark_region_dirty(cell: Vector2i) -> void:
	if _world == null:
		return
	_world.mark_region_dirty(Rect2i(cell - Vector2i(1, 2), Vector2i(3, 4)), WorldGridScript.CHANGE_TERRAIN)


func _on_world_cell_changed(cell: Vector2i, change_flags: int) -> void:
	if _mutating:
		return
	if change_flags & WorldGridScript.CHANGE_TERRAIN:
		for roof in posts.keys():
			if cell.x != roof.x: continue
			if not _world.is_solid(roof) or not _is_open(roof+Vector2i.DOWN) or post_foot(roof+Vector2i.DOWN) != posts[roof].foot:
				posts.erase(roof)
				_world.set_reinforced(roof,false)
				_queue_row_range(roof.y-1,roof.y+1)
	# CHANGE_WATER included: flooded ceilings weaken spans (Phase 14, spec 09
	# §10), so water entering or leaving a tunnel must re-rate the roof run.
	if (change_flags & (WorldGridScript.CHANGE_TERRAIN | WorldGridScript.CHANGE_STABILITY | WorldGridScript.CHANGE_WATER)) != 0:
		_queue_row_range(cell.y - 2, cell.y + 2)


func _on_cell_excavated(cell: Vector2i) -> void:
	_queue_row_range(cell.y - 3, cell.y + 3)


func _disconnect_sources() -> void:
	if _world != null and _world.cell_changed.is_connected(_on_world_cell_changed):
		_world.cell_changed.disconnect(_on_world_cell_changed)
	if _dig_system != null and _dig_system.cell_excavated.is_connected(_on_cell_excavated):
		_dig_system.cell_excavated.disconnect(_on_cell_excavated)


func _result(ok: bool, reason_code: String, request_id: int, cell: Vector2i) -> Dictionary:
	return {
		"ok": ok,
		"reason_code": reason_code,
		"request_id": request_id,
		"cell": cell,
	}


## Phase 10 persistence (docs/tech/15 spec 09 §12): warning deadlines, pending
## reinforcement requests, and counters. Rubble/support flags live in the grid.
func to_save_data() -> Dictionary:
	var deadlines: Array = []
	for cell: Vector2i in _deadlines.keys():
		deadlines.append([cell.x, cell.y, snappedf(float(_deadlines[cell]), 0.01)])
	var requests: Array = []
	for cell: Vector2i in _requests.keys():
		var request: Dictionary = _requests[cell]
		requests.append({
			"request_id": int(request.request_id),
			"cell": [cell.x, cell.y],
			"material_type": request.material_type,
			"material_required": int(request.material_required),
		})
	var critical: Array = []
	for cell: Vector2i in _critical_cells.keys():
		critical.append([cell.x, cell.y])
	var pending_rows: Array = []
	for row: Variant in _pending_rows.keys():
		pending_rows.append(int(row))
	return {
		"posts": posts.keys().map(func(p): return [p.x,p.y,posts[p].foot.y,posts[p].material]),
		"deadlines": deadlines,
		"requests": requests,
		"next_request_id": _next_request_id,
		"completed_count": _completed_count,
		"critical_cells": critical,
		"pending_rows": pending_rows,
		"collapsed_cells_total": _collapsed_cells_total,
		"absorbed_water_units": _absorbed_water_units,
	}


func apply_save_data(data: Dictionary) -> Dictionary:
	posts.clear()
	for row in data.get("posts",[]):
		if row is not Array or row.size()!=4: return {"ok":false,"error":"Malformed post"}
		posts[Vector2i(row[0],row[1])] = {"foot":Vector2i(row[0],row[2]),"material":row[3]}
	_deadlines.clear()
	for entry: Variant in data.get("deadlines", []):
		if entry is not Array or entry.size() != 3:
			return {"ok": false, "error": "malformed stability deadline"}
		_deadlines[Vector2i(int(entry[0]), int(entry[1]))] = float(entry[2])
	_requests.clear()
	for entry: Variant in data.get("requests", []):
		if entry is not Dictionary:
			return {"ok": false, "error": "malformed stability request"}
		var cell_entry: Array = entry.cell
		if cell_entry.size() != 2:
			return {"ok": false, "error": "malformed stability request cell"}
		var cell := Vector2i(int(cell_entry[0]), int(cell_entry[1]))
		_requests[cell] = {
			"request_id": int(entry.request_id),
			"cell": cell,
			"material_type": entry.get("material_type","GENERAL_MATERIAL"),
			"material_required": int(entry.material_required),
		}
		_next_request_id = maxi(_next_request_id, int(entry.request_id) + 1)
	_critical_cells.clear()
	for entry: Variant in data.get("critical_cells", []):
		if entry is not Array or entry.size() != 2:
			return {"ok": false, "error": "malformed stability critical cell"}
		_critical_cells[Vector2i(int(entry[0]), int(entry[1]))] = true
	_pending_rows.clear()
	for row: Variant in data.get("pending_rows", []):
		_pending_rows[int(row)] = true
	_next_request_id = maxi(1, int(data.get("next_request_id", 1)))
	_completed_count = int(data.get("completed_count", 0))
	_collapsed_cells_total = int(data.get("collapsed_cells_total", 0))
	_absorbed_water_units = int(data.get("absorbed_water_units", 0))
	_evaluate_row_range(0,_world.height-1)
	return {"ok": true, "error": ""}


func _is_safe_start(cell: Vector2i) -> bool:
	if _safe_start_radius <= 0 or _world == null:
		return false
	var start: Vector2i = _world.metadata.get("start_cell", Vector2i(-1000, -1000))
	return absi(cell.x - start.x) + absi(cell.y - start.y) <= _safe_start_radius
