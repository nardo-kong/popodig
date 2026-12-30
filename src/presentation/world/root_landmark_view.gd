extends Node2D

var registry
var fog
var cell_size := 16
var _elapsed := 0.0
var _roots
var _hovered_root := -1


func configure(features, visibility, logical_cell_size: int, roots = null) -> void:
	_roots = roots
	registry = features
	fog = visibility
	cell_size = logical_cell_size


func highlight_root(id: int) -> void:
	if _hovered_root != id:
		_hovered_root = id
		queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 0.25:
		_elapsed = 0.0
		queue_redraw()


func _draw() -> void:
	if registry == null:
		return
	if _hovered_root >= 0 and _roots != null:
		for foot: Vector2i in _roots.available_positions(_hovered_root):
			if fog.distance_to_frontier(foot) > 1 or fog.distance_to_frontier(foot + Vector2i.UP) > 1:
				continue
			var rect := Rect2(Vector2(foot + Vector2i.UP) * cell_size, Vector2(1, 2) * cell_size).grow(-1.0)
			draw_rect(rect, Color("b3e18e", 0.2))
			draw_rect(rect, Color("b3e18e"), false, 1.0)
			draw_line(Vector2(rect.position.x, rect.end.y), rect.end, Color("e4f7ae"), 2.0)
	for feature in registry.get_features("root_cluster"):
		# The home scene paints its own hanging roots and mushroom caps.
		if feature.hidden or feature.metadata.has("crop") or feature.get_meta("hanging", false):
			continue
		for cell: Vector2i in feature.cells:
			if fog.distance_to_frontier(cell) <= 1 and (_roots == null or _roots._world.is_solid(cell)):
				var center := (Vector2(cell) + Vector2.ONE * 0.5) * cell_size
				draw_texture_rect(ResourceVisuals.texture("ROOT"), ResourceVisuals.fitted_rect("ROOT", center, 22.0), false)
				break
