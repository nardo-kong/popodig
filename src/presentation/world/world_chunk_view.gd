class_name WorldChunkView
extends Node2D

const CellDataScript = preload("res://src/domain/world/cell_data.gd")
const WorldChunkScript = preload("res://src/domain/world/world_chunk.gd")
const DigOverlayChunkViewScript = preload("res://src/presentation/world/dig_overlay_chunk_view.gd")
const TerrainAtlasViewScript = preload("res://src/presentation/world/terrain_atlas.gd")
const TerrainEdgeRulesScript = preload("res://src/presentation/world/terrain_edge_rules.gd")

# Overlap that hides filtering seams between adjacent organic tile silhouettes.
const TILE_OVERSHOOT_UNITS := 0.5
# Pass 01 keeps the legacy flat colors as underlay/fallback so presentation
# degrades gracefully if production assets are absent.
const EXTERIOR_BASE_COLOR := Color("302822")
const EXCAVATED_BASE_COLOR := Color("171413")

var soil_layer: Node2D
var soil_points=[]
var soil_tiles=[]
var world_grid
var world_chunk
var feature_registry
var water_system
var seal_system
var stability_system
var cell_size := 16
var show_cell_grid := false
var redraw_request_count := 0
var draw_count := 0
var dig_overlay_view: DigOverlayChunkView


func configure(
	grid,
	chunk,
	logical_cell_size: int,
	registry = null,
	_signal_config: Dictionary = {}
) -> void:
	soil_layer=Node2D.new()
	soil_layer.z_index=-1
	soil_layer.material=ShaderMaterial.new()
	soil_layer.material.shader=preload("res://earth.gdshader")
	soil_layer.draw.connect(_soil)
	add_child(soil_layer)
	world_grid = grid
	world_chunk = chunk
	feature_registry = registry
	cell_size = logical_cell_size
	position = Vector2(world_chunk.origin * cell_size)
	dig_overlay_view = DigOverlayChunkViewScript.new()
	dig_overlay_view.name = "DigOverlay"
	dig_overlay_view.z_index = 5
	add_child(dig_overlay_view)
	dig_overlay_view.configure(world_grid, world_chunk, cell_size)
	queue_redraw()


func set_grid_visible(value: bool) -> void:
	if show_cell_grid == value:
		return
	show_cell_grid = value
	request_terrain_redraw()


func configure_environment(water, seals, stability = null) -> void:
	water_system = water
	seal_system = seals
	stability_system = stability
	request_terrain_redraw()


func request_terrain_redraw() -> void:
	redraw_request_count += 1
	queue_redraw()


func request_dig_redraw() -> void:
	if dig_overlay_view != null:
		dig_overlay_view.request_overlay_redraw()


func _draw() -> void:
	if world_grid == null or world_chunk == null:
		return
	var atlas := TerrainAtlasViewScript.get_shared()
	draw_count += 1
	# Terrain rendering runs in grouped passes so the canvas batcher can merge
	# consecutive flat rects and consecutive textured quads instead of flushing
	# a state change per cell. Overlay pass restores per-cell visual layering
	# above terrain.
	var texture_cells: Array[Vector2] = []
	var texture_tiles: Array[Dictionary] = []
	for local_y: int in range(world_chunk.size.y):
		for local_x: int in range(world_chunk.size.x):
			var cell_coord: Vector2i = world_chunk.origin + Vector2i(local_x, local_y)
			var rect := Rect2(Vector2(local_x, local_y) * cell_size, Vector2.ONE * cell_size)
			var material: int = get_display_material(cell_coord)
			if material == CellDataScript.TerrainMaterial.EMPTY:
				draw_rect(rect, EXTERIOR_BASE_COLOR)
			elif world_grid.is_excavated(cell_coord):
				pass
				var burrow_tile: Dictionary = atlas.get_burrow_interior_tile(TerrainAtlasViewScript.cell_variant_hash(cell_coord))
				if not burrow_tile.is_empty():
					texture_cells.append(rect.position)
					texture_tiles.append(burrow_tile)
			else:
				var tile: Dictionary = atlas.get_tile_for_material(material, TerrainAtlasViewScript.cell_variant_hash(cell_coord))
				if not tile.is_empty():
					pass
					texture_cells.append(rect.position)
					texture_tiles.append(tile)
				else:
					draw_rect(rect, _legacy_material_color(material, cell_coord))
	soil_points=texture_cells
	soil_tiles=texture_tiles
	soil_layer.queue_redraw()
	# Terrain-transition pass (docs/art/12 §5): edge bands + notch silhouettes
	# hide the straight tile grid at material boundaries and excavated lips.
	_organic()
	for local_y: int in range(world_chunk.size.y):
		for local_x: int in range(world_chunk.size.x):
			var cell_coord: Vector2i = world_chunk.origin + Vector2i(local_x, local_y)
			var rect := Rect2(Vector2(local_x, local_y) * cell_size, Vector2.ONE * cell_size)
			if world_grid.is_excavated(cell_coord):
				_draw_excavated_shading(cell_coord, rect)
				_draw_landmark_dressing(cell_coord, rect)
			_draw_root_information(cell_coord, rect)
			_draw_water_information(cell_coord, rect)
			_draw_seal_information(cell_coord, rect)
			if world_grid.transit.has(cell_coord):
				var lift=world_grid.transit[cell_coord]=="LIFT"
				var base=rect.position
				for dx in [3,12]:
					draw_rect(Rect2(base+Vector2(dx,0),Vector2(2,16)),Color("70949e") if lift else Color("9b5629"))
					draw_rect(Rect2(base+Vector2(dx,0),Vector2(.6,16)),Color("efc180"))
				for dy in [2,7,12]:
					draw_rect(Rect2(base+Vector2(4,dy),Vector2(9,1.4)),Color("8ce7df") if lift else Color("deb174"))
				if lift:draw_circle(rect.get_center(),2,Color("fff8ac"))
			if world_grid.has_platform(cell_coord):
				var edge := Vector2(rect.position.x, rect.end.y - 3.0)
				var supported: bool = world_grid.has_floor(cell_coord)
				draw_rect(Rect2(edge, Vector2(cell_size, 3)), Color("754932") if supported else Color("933d36"))
				draw_rect(Rect2(edge, Vector2(cell_size - 1, 1)), Color("efc58a") if supported else Color("ff8974"))
			_draw_stability_information(cell_coord, rect)
			if world_grid.is_protected(cell_coord):
				draw_rect(rect.grow(-1.0), Color(0.68, 0.66, 0.61, 0.48), false, 1.0)
			if show_cell_grid:
				draw_rect(rect, Color(0.9, 0.82, 0.68, 0.12), false, 1.0)
	world_chunk.consume_dirty(WorldChunkScript.DIRTY_TERRAIN | WorldChunkScript.DIRTY_SIGNALS | WorldChunkScript.DIRTY_WATER | WorldChunkScript.DIRTY_STABILITY)


## Phase 15 spatial storytelling: revealed old-burrow cells carry faint
## nest-trace relics, and warm-chamber cells carry a soft warm tint (art
## bible §4 — decoration must never compete with signal cues).
func _draw_landmark_dressing(cell_coord: Vector2i, rect: Rect2) -> void:
	var feature = _feature_at(cell_coord)
	if feature == null or bool(feature.hidden):
		return
	var cell_hash := absi(cell_coord.x * 15487 + cell_coord.y * 3313)
	match String(feature.type_id):
		"old_burrow":
			var relic := cell_hash % 3
			var center := rect.get_center()
			if relic == 0:
				# Old nest: faded bedding ring.
				draw_arc(center + Vector2(0.0, 2.0), 3.4, 0.0, TAU, 12, Color("a08b6a", 0.3), 1.2)
				draw_circle(center + Vector2(0.0, 2.0), 2.0, Color("6b5a42", 0.28))
			elif relic == 1:
				# Scattered hoard debris.
				for index: int in range(3):
					var offset := Vector2(float((cell_hash >> (index * 3)) % 9) - 4.0, float((cell_hash >> (index * 4 + 2)) % 7) - 3.0)
					draw_circle(center + offset, 0.9, Color("8f7a58", 0.34))
			else:
				# Twig remains from the old structure.
				var flip := -1.0 if (cell_hash & 1) == 0 else 1.0
				draw_line(center + Vector2(-3.5, 2.5), center + Vector2(2.5 * flip, -1.5), Color("7a674c", 0.32), 0.9)
				draw_line(center + Vector2(0.5, 3.5), center + Vector2(4.0 * flip, 1.0), Color("7a674c", 0.26), 0.8)
		"warm_chamber":
			draw_rect(rect.grow(-0.5), Color(0.86, 0.62, 0.36, 0.10), true)
			if cell_hash % 4 == 0:
				draw_circle(rect.get_center(), 1.2, Color(0.94, 0.72, 0.42, 0.16))


func _legacy_material_color(material: int, cell_coord: Vector2i) -> Color:
	var base: Color
	match material:
		CellDataScript.TerrainMaterial.SOFT_SOIL:
			base = Color("76543c")
		CellDataScript.TerrainMaterial.DAMP_CLAY:
			base = Color("574a42")
		CellDataScript.TerrainMaterial.LOOSE_SOIL:
			base = Color("907158")
		CellDataScript.TerrainMaterial.STONE:
			base = Color("555351")
		CellDataScript.TerrainMaterial.FOUNDATION:
			base = Color("66615b")
		CellDataScript.TerrainMaterial.ROOT_SOIL:
			base = Color("6d5238")
		_:
			base = Color.MAGENTA
	var variation := float((cell_coord.x * 17 + cell_coord.y * 31) % 5 - 2) * 0.012
	return base.lightened(variation) if variation >= 0.0 else base.darkened(-variation)


func get_display_material(cell_coord: Vector2i) -> int:
	var material: int = int(world_grid.get_material(cell_coord))
	var feature = _feature_at(cell_coord)
	if feature != null and feature.hidden and feature.type_id in ["root_cluster", "water_reservoir"]:
		return _material_for_stratum(world_grid.get_stratum_id(cell_coord))
	return material


## Edge-band pass. Only boundary cells draw anything, so the cost stays
## proportional to the terrain perimeter rather than the cell count.
func _draw_terrain_edges() -> void:
	var atlas := TerrainAtlasViewScript.get_shared()
	for local_y: int in range(world_chunk.size.y):
		for local_x: int in range(world_chunk.size.x):
			var cell_coord: Vector2i = world_chunk.origin + Vector2i(local_x, local_y)
			if world_grid.is_exterior(cell_coord) or world_grid.is_excavated(cell_coord):
				continue
			var rect := Rect2(Vector2(local_x, local_y) * cell_size, Vector2.ONE * cell_size)
			var display_material := get_display_material(cell_coord)
			var faces := TerrainEdgeRulesScript.classify_faces(
				cell_coord,
				true,
				get_display_material,
				world_grid.is_excavated,
				world_grid.is_exterior
			)
			if faces.is_empty():
				continue
			var tile: Dictionary = atlas.get_tile_for_material(display_material, TerrainAtlasViewScript.cell_variant_hash(cell_coord))
			var edge_base: Color = tile.get("base_color", _legacy_material_color(display_material, cell_coord))
			for band: Dictionary in TerrainEdgeRulesScript.edge_bands(rect, faces, cell_size):
				if bool(band.gradient):
					var band_rect: Rect2 = band.rect
					var rim := edge_base.darkened(0.45)
					var inner := edge_base.darkened(0.12)
					var points: PackedVector2Array
					var colors: PackedColorArray
					match String(band.face):
						"top":
							points = PackedVector2Array([band_rect.position, Vector2(band_rect.end.x, band_rect.position.y), Vector2(band_rect.end.x, band_rect.end.y), Vector2(band_rect.position.x, band_rect.end.y)])
							colors = PackedColorArray([rim, rim, inner, inner])
						"bottom":
							points = PackedVector2Array([Vector2(band_rect.position.x, band_rect.end.y), band_rect.end, Vector2(band_rect.end.x, band_rect.position.y), Vector2(band_rect.position.x, band_rect.position.y)])
							colors = PackedColorArray([rim, rim, inner, inner])
						"left":
							points = PackedVector2Array([band_rect.position, Vector2(band_rect.position.x, band_rect.end.y), Vector2(band_rect.end.x, band_rect.end.y), Vector2(band_rect.end.x, band_rect.position.y)])
							colors = PackedColorArray([rim, rim, inner, inner])
						"right":
							points = PackedVector2Array([Vector2(band_rect.end.x, band_rect.position.y), Vector2(band_rect.end.x, band_rect.end.y), Vector2(band_rect.position.x, band_rect.end.y), band_rect.position])
							colors = PackedColorArray([rim, rim, inner, inner])
					draw_polygon(points, colors)
				else:
					draw_rect(band.rect, Color(edge_base.darkened(0.22), 0.42), true)
			var cell_hash := TerrainAtlasViewScript.cell_variant_hash(cell_coord)
			for face_name: String in faces:
				if String(faces[face_name]) != "exposed":
					continue
				for notch: PackedVector2Array in TerrainEdgeRulesScript.exposed_face_notches(rect, face_name, cell_hash):
					draw_colored_polygon(notch, Color(edge_base.darkened(0.3), 0.85))


## Excavated interior ambient shading: soft ceiling shadow under solid rock and
## faint side-wall falloff, so tunnels read as carved voids (art bible §5).
func _draw_excavated_shading(cell_coord: Vector2i, rect: Rect2) -> void:
	var above := cell_coord + Vector2i.UP
	if not world_grid.is_exterior(above) and not world_grid.is_excavated(above):
		var shadow := Rect2(rect.position, Vector2(rect.size.x, 5.0))
		draw_polygon(
			PackedVector2Array([shadow.position, Vector2(shadow.end.x, shadow.position.y), Vector2(shadow.end.x, shadow.end.y), Vector2(shadow.position.x, shadow.end.y)]),
			PackedColorArray([Color(0.0, 0.0, 0.0, 0.38), Color(0.0, 0.0, 0.0, 0.38), Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, 0.0)])
		)
	for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
		var neighbor := cell_coord + side
		if not world_grid.is_exterior(neighbor) and not world_grid.is_excavated(neighbor):
			var wall_rect := Rect2(rect.position, Vector2(3.0, rect.size.y)) if side == Vector2i.LEFT else Rect2(Vector2(rect.end.x - 3.0, rect.position.y), Vector2(3.0, rect.size.y))
			draw_rect(wall_rect, Color(0.0, 0.0, 0.0, 0.14), true)


func _draw_root_information(cell_coord: Vector2i, rect: Rect2) -> void:
	if world_grid.is_exterior(cell_coord):
		return
	var feature = _feature_at(cell_coord)
	if feature != null and feature.type_id == "root_cluster":
		if feature.hidden or not world_grid.is_solid(cell_coord) or feature.metadata.has("crop") or feature.get_meta("hanging",false):
			# Hidden feature cells deliberately share their stratum color and draw no
			# cell-perfect mark. Clues live in the surrounding field instead.
			return
		_draw_revealed_root(rect, cell_coord, int(world_grid.get_feature_id(cell_coord)))
		return
	if world_grid.is_traversable(cell_coord):
		return
	var value: int = int(world_grid.get_root_signal(cell_coord))
	var thresholds: Array = world_grid.metadata.get("signal_thresholds", {}).get("root_density", [1, 3, 5])
	if value < int(thresholds[0]):
		return
	var band := 1
	if value >= int(thresholds[2]):
		band = 3
	elif value >= int(thresholds[1]):
		band = 2
	var cue_hash := absi(cell_coord.x * 92821 + cell_coord.y * 68917)
	if (band == 1 and cue_hash % 4 != 0) or (band == 2 and cue_hash % 2 != 0):
		return
	var center := rect.get_center()
	var flip := -1.0 if ((cell_coord.x * 13 + cell_coord.y * 7) & 1) == 0 else 1.0
	var cue_color := Color("a99362", 0.38 + band * 0.10)
	# Fine curved threads at weak signal; denser thicker strands near the
	# feature, with small nutrient nodules at band 3 (art bible §9 Root).
	_draw_strand(center + Vector2(-5.0, 4.0 * flip), center + Vector2(4.0, -3.0 * flip), cue_color, 0.9 + band * 0.25, 1.2)
	if band >= 2:
		_draw_strand(center + Vector2(-1.0, 0.0), center + Vector2(5.0, 4.0 * flip), cue_color, 0.9 + band * 0.25, -1.0)
	if band >= 3:
		var nodule := center + Vector2(-4.0, -3.0 * flip)
		draw_circle(nodule, 1.6, Color("b7a06a", 0.72))
		draw_circle(nodule, 0.8, Color("8a7443", 0.8))


## Tapered organic strand: three segments with shrinking width and a
## perpendicular sway so lines read as living roots rather than UI strokes.
func _draw_strand(from: Vector2, to: Vector2, color: Color, width: float, sway: float) -> void:
	var mid_a := from.lerp(to, 0.33) + Vector2(-sway, sway * 0.4)
	var mid_b := from.lerp(to, 0.66) + Vector2(sway * 0.6, -sway * 0.3)
	draw_line(from, mid_a, color, width)
	draw_line(mid_a, mid_b, color, width * 0.72)
	draw_line(mid_b, to, color, width * 0.45)


func _draw_revealed_root(rect: Rect2, cell_coord: Vector2i, feature_id: int) -> void:
	var center := rect.get_center()
	var half := float(cell_size) * 0.5
	var feature_hash := absi(cell_coord.x * 92821 + cell_coord.y * 68917)
	# Major root network: strands connect across the whole cluster so the
	# revealed feature reads as one organism instead of per-cell decorations.
	var connected_any := false
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var neighbor := cell_coord + direction
		if world_grid.is_exterior(neighbor) or int(world_grid.get_feature_id(neighbor)) != feature_id:
			continue
		connected_any = true
		var tip := center + Vector2(direction) * half
		var sway := 1.6 if (feature_hash & 1) == 0 else -1.6
		_draw_strand(center, tip, Color("5d452e", 0.65), 5.0, sway)
		_draw_strand(center, tip, Color("a47a45", 0.95), 3.2, sway)
		_draw_strand(center, tip, Color("c49a5d", 0.7), 1.1, sway * 0.5)
	if not connected_any:
		draw_circle(center, 2.4, Color("a47a45", 0.95))
	# One short feeder rootlet per cell keeps texture without competing with
	# gameplay overlays above.
	if (feature_hash % 3) != 0:
		var branch_angle := float(feature_hash % 4) * (PI * 0.5) + 0.6
		var branch_tip := center + Vector2(cos(branch_angle), sin(branch_angle)) * 5.0
		_draw_strand(center, branch_tip, Color("8f6c3f", 0.6), 1.0, 0.8)


func _draw_water_information(cell_coord: Vector2i, rect: Rect2) -> void:
	if world_grid.is_exterior(cell_coord):
		return
	var units: int = int(world_grid.get_water_units(cell_coord))
	if units > 0:
		_draw_water_body(cell_coord, rect, units)
		return
	var feature = _feature_at(cell_coord)
	if feature != null and feature.type_id == "water_reservoir" and not feature.hidden:
		_draw_reservoir_pool(cell_coord, rect)
		return
	if world_grid.is_excavated(cell_coord):
		return
	# Wet-soil halo: solid cells touching standing water or a revealed
	# reservoir read darker/damp (art bible §9 moisture, §12 water halo).
	if _touches_visible_water(cell_coord):
		draw_rect(rect.grow(-0.5), Color(0.13, 0.16, 0.15, 0.3), true)
	var value: int = int(world_grid.get_moisture_signal(cell_coord))
	var thresholds: Array = world_grid.metadata.get("signal_thresholds", {}).get("moisture", [1, 3, 5])
	if value < int(thresholds[0]):
		return
	var band := 1
	if value >= int(thresholds[2]):
		band = 3
	elif value >= int(thresholds[1]):
		band = 2
	var cue_hash := absi(cell_coord.x * 51787 + cell_coord.y * 93139)
	if (band == 1 and cue_hash % 4 != 0) or (band == 2 and cue_hash % 2 != 0):
		return
	var center := rect.get_center()
	# Darker/smoother damp patch + tiny specular droplets at strong levels;
	# deliberately not a neon glow (art bible §9).
	draw_circle(center + Vector2(float((cue_hash % 5) - 2), 4.0), 1.6 + band * 0.7, Color("4c443c", 0.30 + band * 0.08))
	draw_circle(center + Vector2(float((cue_hash % 5) - 2), 4.0), 1.0 + band * 0.45, Color("73a6a5", 0.34 + band * 0.12))
	if band >= 3:
		draw_line(center + Vector2(-5.0, 5.0), center + Vector2(5.0, 4.0), Color("7bb1ad", 0.62), 1.0)


func _draw_water_body(cell_coord: Vector2i, rect: Rect2, units: int) -> void:
	var capacity := 4 if water_system == null else maxi(1, int(water_system.get_cell_capacity()))
	var ratio := clampf(float(units) / float(capacity), 0.0, 1.0)
	var height := maxf(3.0, rect.size.y * ratio)
	var water_rect := Rect2(Vector2(rect.position.x, rect.end.y - height), Vector2(rect.size.x, height))
	# Depth gradient: lighter surface, darker pool bottom.
	draw_polygon(
		PackedVector2Array([water_rect.position, Vector2(water_rect.end.x, water_rect.position.y), water_rect.end, Vector2(water_rect.position.x, water_rect.end.y)]),
		PackedColorArray([Color("46d7c3", 0.72), Color("5fa9bd", 0.72), Color("125365", 0.82), Color("2e6473", 0.82)])
	)
	# Meniscus highlight along the surface; the animated shimmer lives in
	# WaterFxView so the static pass stays dirty-driven.
	draw_line(Vector2(water_rect.position.x, water_rect.position.y + 0.5), Vector2(water_rect.end.x, water_rect.position.y + 0.5), Color("9fdde0", 0.85), 1.0)


## Revealed reservoir interior: one continuous contained pool across the whole
## cluster (art bible §12 "calm pool"). Cells fill edge-to-edge so neighbors
## merge; rims and the bright surface line appear only on boundary faces.
func _draw_reservoir_pool(cell_coord: Vector2i, rect: Rect2) -> void:
	# Full-cell flat fill: per-cell gradients would band across multi-row
	# pools, so the calm pool reads as one flat body; structure comes from the
	# boundary rims and the top meniscus line.
	draw_rect(rect, Color("4d9cb2", 0.8), true)
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var neighbor := cell_coord + direction
		var neighbor_feature = _feature_at(neighbor)
		var same_pool: bool = neighbor_feature != null and neighbor_feature.type_id == "water_reservoir" and not neighbor_feature.hidden
		if same_pool:
			continue
		# Boundary face: bright meniscus where the pool meets air above, dark
		# basin rim against soil on the other three faces.
		var rim_color := Color("9fdde0", 0.85) if direction == Vector2i.UP else Color("27505c", 0.8)
		var half := rect.size.x * 0.5
		var center := rect.get_center()
		match direction:
			Vector2i.UP:
				draw_line(Vector2(center.x - half + 1.5, rect.position.y + 2.0), Vector2(center.x + half - 1.5, rect.position.y + 2.0), rim_color, 1.2)
			Vector2i.DOWN:
				draw_line(Vector2(center.x - half + 1.5, rect.end.y - 2.0), Vector2(center.x + half - 1.5, rect.end.y - 2.0), rim_color, 1.2)
			Vector2i.LEFT:
				draw_line(Vector2(rect.position.x + 2.0, center.y - half + 1.5), Vector2(rect.position.x + 2.0, center.y + half - 1.5), rim_color, 1.2)
			Vector2i.RIGHT:
				draw_line(Vector2(rect.end.x - 2.0, center.y - half + 1.5), Vector2(rect.end.x - 2.0, center.y + half - 1.5), rim_color, 1.2)


func _touches_visible_water(cell_coord: Vector2i) -> bool:
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var neighbor := cell_coord + direction
		if int(world_grid.get_water_units(neighbor)) > 0:
			return true
		var feature = _feature_at(neighbor)
		if feature != null and feature.type_id == "water_reservoir" and not feature.hidden:
			return true
	return false


func _draw_seal_information(cell_coord: Vector2i, rect: Rect2) -> void:
	if world_grid.is_sealed(cell_coord):
		draw_rect(rect.grow(-1.0), Color("44545a", 0.96), true)
		draw_line(rect.position + Vector2(2.0, 5.0), Vector2(rect.end.x - 2.0, rect.position.y + 5.0), Color("83949a"), 1.0)
		draw_line(rect.position + Vector2(2.0, 10.0), Vector2(rect.end.x - 2.0, rect.position.y + 10.0), Color("83949a"), 1.0)
		draw_line(rect.position + Vector2(6.0, 1.0), rect.position + Vector2(6.0, 15.0), Color("687a80"), 1.0)
		return
	if seal_system != null and seal_system.has_request(cell_coord):
		draw_rect(rect.grow(-2.0), Color("70c5cf", 0.24), true)
		draw_rect(rect.grow(-2.0), Color("87d9dd", 0.88), false, 1.5)


func _draw_stability_information(cell_coord: Vector2i, rect: Rect2) -> void:
	if world_grid.is_exterior(cell_coord):
		return
	# Collapsed rubble keeps the resolved area legible (docs/systems/09 spec §8):
	# rough speckle plus a few angular chunks over the refilled solid cells,
	# distinct from natural terrain and from live warning states.
	if world_grid.is_rubble(cell_coord) and not world_grid.is_traversable(cell_coord):
		var rubble_hash := absi(cell_coord.x * 2246822519 + cell_coord.y * 3266489917)
		for speck: int in range(6):
			var sx := float((rubble_hash >> (speck * 4)) % 12) + 2.0
			var sy := float((rubble_hash >> (speck * 5 + 3)) % 11) + 2.0
			var radius := 0.8 + float((rubble_hash >> (speck * 2)) % 3) * 0.3
			var tone := Color("9c8568", 0.72) if (rubble_hash >> speck) & 1 == 0 else Color("453424", 0.72)
			draw_circle(rect.position + Vector2(sx, sy), radius, tone)
		for chunk: int in range(2):
			var cx := float((rubble_hash >> (chunk * 7)) % 10) + 3.0
			var cy := float((rubble_hash >> (chunk * 6 + 2)) % 9) + 4.0
			var half_w := 1.6 + float((rubble_hash >> (chunk + 3)) % 3) * 0.5
			var chunk_tone := Color("7a674c", 0.85) if chunk == 0 else Color("584734", 0.85)
			draw_colored_polygon(PackedVector2Array([
				rect.position + Vector2(cx - half_w, cy + 0.8),
				rect.position + Vector2(cx, cy - 1.2),
				rect.position + Vector2(cx + half_w, cy + 0.4),
				rect.position + Vector2(cx - 0.4, cy + 1.4),
			]), chunk_tone)
		draw_rect(rect.grow(-1.0), Color("5d4934", 0.5), false, 1.0)
	# Reinforced roof support: timber frame prop (beam + posts) with shadow,
	# replacing the Phase 8 placeholder lines.
	if world_grid.is_reinforced(cell_coord) and (stability_system==null or not stability_system.posts.has(cell_coord)):
		var beam := Rect2(rect.position + Vector2(1.0, 2.0), Vector2(rect.size.x - 2.0, 3.0))
		draw_rect(beam.grow(0.5), Color(0.0, 0.0, 0.0, 0.25), true)
		draw_rect(beam, Color("c9a86a"), true)
		draw_rect(beam, Color("6d5433"), false, 1.0)
		draw_line(beam.position + Vector2(1.0, 1.5), Vector2(beam.end.x - 1.0, beam.position.y + 1.5), Color("e0c28d", 0.7), 0.8)
		for post_x: float in [3.0, rect.size.x - 5.0]:
			var post := Rect2(rect.position + Vector2(post_x, beam.end.y), Vector2(2.0, rect.size.y - beam.end.y - 2.0))
			draw_rect(post, Color("b08e56"), true)
			draw_rect(post, Color("6d5433"), false, 0.8)
		draw_circle(beam.position + Vector2(2.5, 1.5), 0.6, Color("4a352b"))
		draw_circle(Vector2(beam.end.x - 2.5, beam.position.y + 1.5), 0.6, Color("4a352b"))
	# Reinforce request outline on open cells.
	if stability_system != null and stability_system.has_request(cell_coord):
		draw_rect(rect.grow(-2.0), Color("e5c06a", 0.22), true)
		draw_rect(rect.grow(-2.0), Color("f2d488", 0.9), false, 1.5)
	var value: int = int(world_grid.get_stability_base(cell_coord))
	if value > 0 and world_grid.is_traversable(cell_coord):
		var thresholds: Array = world_grid.metadata.get("signal_thresholds", {}).get("instability", [35, 60, 80])
		if value >= int(thresholds[1]):
			# Branching cracks: a main fissure plus one hash-derived offshoot,
			# wide enough to read at far zoom but still terrain-colored.
			var crack_hash := absi(cell_coord.x * 37039 + cell_coord.y * 65537)
			var crack_origin := rect.position + Vector2(float(crack_hash % 7) + 4.0, 2.0)
			var sway := float((crack_hash >> 3) % 5) - 2.0
			var mid := crack_origin + Vector2(sway, 5.5)
			var tip := mid + Vector2(-sway * 0.6, 5.5)
			draw_line(crack_origin, mid, Color("d8c49a", 0.72), 1.6)
			draw_line(mid, tip, Color("d8c49a", 0.6), 1.0)
			draw_line(mid, mid + Vector2(2.5 + sway, 2.5), Color("d8c49a", 0.5), 0.8)
		elif value >= int(thresholds[0]):
			var crumb_hash := absi(cell_coord.x * 15487 + cell_coord.y * 3313)
			for crumb: int in range(3):
				draw_circle(
					rect.position + Vector2(float((crumb_hash >> (crumb * 2)) % 12) + 2.0, float((crumb_hash >> (crumb * 3)) % 10) + 3.0),
					0.9,
					Color("c9b28a", 0.42)
				)


func _feature_at(cell_coord: Vector2i):
	if feature_registry == null:
		return null
	var feature_id: int = int(world_grid.get_feature_id(cell_coord))
	return null if feature_id < 0 else feature_registry.get_feature(feature_id)


func _material_for_stratum(stratum_id: int) -> int:
	match stratum_id:
		0:
			return CellDataScript.TerrainMaterial.SOFT_SOIL
		1:
			return CellDataScript.TerrainMaterial.DAMP_CLAY
		2, 3:
			return CellDataScript.TerrainMaterial.STONE
		_:
			return CellDataScript.TerrainMaterial.SOFT_SOIL

func _soil():
	for i in soil_points.size():
		var tile=soil_tiles[i]
		var rc=Rect2(soil_points[i],Vector2.ONE*cell_size)
		var cell=world_chunk.origin+Vector2i(soil_points[i]/cell_size)
		var inside=world_grid.is_excavated(cell)
		var rock: bool = not inside and get_display_material(cell) in [CellData.TerrainMaterial.STONE, CellData.TerrainMaterial.FOUNDATION]
		var tint = Color(.44,.38,.37,.995) if inside else Color(1,.9,.85)
		if rock:tint = Color(1,1,1,.96)
		soil_layer.draw_texture_rect_region(tile.texture,rc.grow(.13),tile.source_rect.grow(-9.0 if rock else -26.0),tint)

func _organic():
	for y in world_chunk.size.y:
		for x in world_chunk.size.x:
			var c=world_chunk.origin+Vector2i(x,y)
			if not world_grid.is_excavated(c):
				if get_display_material(c) in [4,5]:
					_rock_border(c,Vector2(x,y)*cell_size)
				continue
			var origin=Vector2(x*16+8,y*16+8)
			for d in [Vector2i.DOWN,Vector2i.UP,Vector2i.LEFT,Vector2i.RIGHT]:
				if not world_grid.is_solid(c+d):continue
				var side=Vector2(d.y,d.x)
				var normal=Vector2(d)
				var stone_edge = get_display_material(c+d) in [4,5]
				var floor_edge=d==Vector2i.DOWN
				var key=absi(c.x*119+c.y*941+d.x*17+d.y*739)
				var p=origin+normal*8
				# Continuous contour across tile boundaries, with a recessed inner shelf.
				var tangent=int(p.x if d.y else p.y)
				var colors=["514549","68636a","959598","c6bab0"] if stone_edge else (["50291c","894727","b96b37","efb864"] if floor_edge else ["41231a","62341f","854728","aa6032"])
				for j in 16:
					var t=tangent+j
					var v=absi(hash(Vector2i(t,key)))
					var at=p+side*(j-7.5)
					var wave=sin(t*.29)+sin(t*.133)
					var depth=.45+wave*.17 if floor_edge else 1.45+wave*.58+(v%4)*.22
					var lip=at-normal*depth
					var shade=2.6+wave*.65+(v%3)*.32
					if not floor_edge:
						draw_line(lip-normal*shade*2,lip,Color("763c202e"),1.04)
						draw_line(lip-normal*shade,lip,Color("1b0c0980"),1.04)
					draw_line(lip-normal*.55,at+normal*(3+wave*.8),Color(colors[0],.62),1.04)
					draw_line(lip,at+normal*(1.1+(v%5)*.34),Color(colors[1],.81),1.04)
					draw_line(lip,lip+normal*(.6+v%3*.26),Color(colors[2],.85),1.04)
					if v%4!=0:draw_line(lip,lip+normal*.48,Color(colors[3],.68),1.04)
					if v%3==0:draw_rect(Rect2(at+normal*(1+v%5),Vector2(.95,.66)),Color(colors[2],.56))
				if floor_edge and not world_grid.get_water_units(c):
					var a=p+Vector2(key%9-4,-.7)
					if key%5==0:
						for i in [-1,0,1]:
							var tip=a+Vector2(i*1.85,-3.2+abs(i)*1.25)
							draw_line(a,tip,Color("635323"),.68)
							draw_rect(Rect2(tip-Vector2(.8,.45),Vector2(1.75,1.1)),Color("818036"))
							draw_rect(Rect2(tip-Vector2(.7,.75),Vector2(1.1,.5)),Color("b2a349"))
					elif key%3==1:
						for i in 2:
							var b=a+Vector2(2.5*i,-.42+i*.4)
							draw_rect(Rect2(b-Vector2(1,0),Vector2(2.4-i*.6,1.2)),Color("72462e"))
							draw_rect(Rect2(b-Vector2(.55,.3),Vector2(1.4,.5)),Color("b68658"))
				if d==Vector2i.UP and key%5==1:
					for i in 2:
						var a=p+Vector2(2*i-2,1)
						draw_line(a,a+Vector2(-1,2+i),Color("66452a"),.58)
						draw_line(a+Vector2(-1,2+i),a+Vector2(.6,4+i),Color("827038"),.7)
			# Soften interior right angles without changing the playable grid.
			for sx in [-1,1]:
				for sy in [-1,1]:
					if not world_grid.is_solid(c+Vector2i(sx,0)) or not world_grid.is_solid(c+Vector2i(0,sy)):continue
					var corner=origin+Vector2(sx,sy)*8
					for j in 7:
						var pos=corner-Vector2(sx*(j+.5),0)
						draw_line(pos,pos-Vector2(0,sy*(7-j)),Color("1e0f0b52"),1.05)
						if j<4:draw_line(pos,pos-Vector2(0,sy*(4-j)),Color("64341ee0"),1.05)


func _rock_border(cell: Vector2i, origin: Vector2) -> void:
	for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var adjacent: Vector2i = cell + direction
		if not world_grid.is_solid(adjacent) or get_display_material(adjacent) in [4,5]:continue
		var n := Vector2(direction)
		var t := Vector2(n.y,n.x)
		var edge := origin + Vector2.ONE*8 + n*8
		for i in 16:
			var key := absi(hash(cell+Vector2i(i,0)))
			var pt := edge + t*(i-7.5)
			var depth := 0.45 + pow(absf(i-7.5)/7.5,3)*2.5 + (key%4)*.32
			draw_line(pt+n*.6,pt-n*(depth+.56),Color("312226bc"),1.05)
			draw_line(pt+n*.6,pt-n*depth,Color("744327"),1.05)
			if key%3==0:draw_rect(Rect2(pt-n*depth,Vector2(.7,.65)),Color("ac7144"))
