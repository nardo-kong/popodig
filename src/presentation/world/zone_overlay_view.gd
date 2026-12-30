class_name ZoneOverlayView
extends Node2D

const ZoneScript = preload("res://src/domain/zones/zone.gd")

var _preview_anchors: Array = []
var _preview_rejected: Array = []
var _preview_width := 1
var zone_system
var _collection_count := 0
var cell_size := 16
var bed_art := {}
var artwork={}
var roots
var _empty_spots := {}
var _status_timer := 0.0

func _process(delta: float) -> void:
	if roots==null or zone_system==null:return
	_status_timer-=delta
	if _status_timer>0:return
	_status_timer=.35
	var empty := {}
	for zone in zone_system.get_zones_by_type(ZoneScript.Type.FOOD_FORAGE,true):
		if zone.is_unit and roots.harvest_root_at(zone.identity_anchor)<0:
			empty[zone.zone_id]=true
	if empty!=_empty_spots:
		_empty_spots=empty
		queue_redraw()

var editing := false
var selected_zone_type := ZoneScript.Type.SLEEPING


func configure(system, logical_cell_size: int) -> void:
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	zone_system = system
	cell_size = logical_cell_size
	if not zone_system.zones_changed.is_connected(_on_zones_changed):
		zone_system.zones_changed.connect(_on_zones_changed)
	if not zone_system.zone_validity_changed.is_connected(_on_zone_validity_changed):
		zone_system.zone_validity_changed.connect(_on_zone_validity_changed)
	if not zone_system.setup_state_changed.is_connected(_on_setup_state_changed):
		zone_system.setup_state_changed.connect(_on_setup_state_changed)
	queue_redraw()


func set_editing(value: bool, zone_type: int = ZoneScript.Type.SLEEPING) -> void:
	if editing == value and selected_zone_type == zone_type:
		return
	editing = value
	selected_zone_type = zone_type
	queue_redraw()


func set_unit_preview(anchors: Array, rejected: Array, width: int) -> void:
	_preview_anchors = anchors
	_preview_rejected = rejected
	_preview_width = width
	queue_redraw()


func _draw() -> void:
	if zone_system == null:
		return
	for entry: Dictionary in _preview_rejected:
		var rect := Rect2(Vector2(entry.cell) * cell_size, Vector2.ONE * cell_size)
		draw_rect(rect.grow(-1.0), Color("db665e", 0.28))
	for anchor: Vector2i in _preview_anchors:
		var rect := Rect2(Vector2(anchor + Vector2i.UP) * cell_size, Vector2(_preview_width, 2) * cell_size)
		draw_rect(rect.grow(-1.0), Color("92e8b4", 0.30))
		draw_rect(rect.grow(-1.0), Color("92e8b4"), false, 1.5)
		draw_line(rect.position + Vector2(1, rect.size.y - 2), rect.end - Vector2(1, 2), Color.WHITE, 2.0)
	for zone: Zone in zone_system.get_zones():
		var color := _zone_color(zone.zone_type)
		var is_selected := editing and zone.zone_type == selected_zone_type
		var fill_alpha := 0.28 if is_selected else 0.0
		if not zone.valid:
			color = Color("db665e")
			fill_alpha = 0.34 if editing else 0.17
		for cell: Vector2i in zone.cells:
			var rect := Rect2(Vector2(cell * cell_size) + Vector2.ONE, Vector2.ONE * (cell_size - 2))
			draw_rect(rect, Color(color, fill_alpha), true)
			if editing:
				draw_rect(rect, Color(color, 0.76 if is_selected else 0.34), false, 1.0)
				if not zone.valid:
					draw_line(rect.position + Vector2(3, 3), rect.end - Vector2(3, 3), color, 1.2)
					draw_line(Vector2(rect.end.x - 3, rect.position.y + 3), Vector2(rect.position.x + 3, rect.end.y - 3), color, 1.2)
		if zone.valid and zone.setup_state == ZoneScript.SetupState.SET_UP:
			_draw_dressing(zone)
		else:
			_draw_setup_marker(zone.identity_anchor, color)


func _draw_dressing(zone: Zone) -> void:
	if zone.is_unit and not artwork.is_empty():
		var tex=artwork[bed_art.get(zone.zone_id,"home0") if zone.zone_type==0 else "home"+str(zone.zone_type)]
		var width=[25.0,20.0,10.5,29.0][zone.zone_type]
		var size=tex.get_size()*width/tex.get_width()
		var point=Vector2(zone.identity_anchor*16)+Vector2(16 if zone.zone_type==3 else 8,16)
		if zone.zone_type==2:point.x+=1.6
		draw_set_transform(point,0,Vector2(1,.15))
		draw_circle(Vector2.ZERO,width*.52,Color("1a0b0880"))
		draw_circle(Vector2.ZERO,width*.39,Color("170b07ac"))
		draw_set_transform(Vector2.ZERO)
		var box=Rect2(point-Vector2(width/2,size.y+.3),size)
		draw_texture_rect(tex,Rect2(box.position+Vector2(.65,-.6),size),false,Color("220e0866"))
		if _empty_spots.has(zone.zone_id):
			draw_texture_rect(tex,box,false,Color("967b68"))
			for dx in [-1.2, .5]:
				draw_rect(Rect2(point+Vector2(dx,-14),Vector2(1,3)),Color("ffc275"))
		else:
			draw_texture_rect(tex,box,false,Color("eddac3"))
		return
	var color := _zone_color(zone.zone_type)
	for anchor: Vector2i in zone.dressing_anchors:
		var center := (Vector2(anchor) + Vector2(0.5, 0.5)) * cell_size
		var anchor_hash := absi(anchor.x * 15487 + anchor.y * 3313)
		match zone.zone_type:
			ZoneScript.Type.PRODUCTION:
				draw_rect(Rect2(center - Vector2(6, 3), Vector2(12, 5)), Color("876443"))
				draw_line(center + Vector2(-4, 2), center + Vector2(-4, 6), color, 2.0)
				draw_line(center + Vector2(4, 2), center + Vector2(4, 6), color, 2.0)
				draw_circle(center + Vector2(2, -4), 2, Color("b9c5c8"))
			ZoneScript.Type.SLEEPING:
				# Grass nest: soft pad, woven rim, hash-splayed grass strands.
				draw_circle(center, 5.5, Color("2c2521"))
				draw_circle(center, 4.4, Color("3d342c"))
				draw_arc(center, 5.0, 0.0, TAU, 16, color.lightened(0.18), 1.5)
				for strand: int in range(5):
					var angle := TAU * float(strand) / 5.0 + float(anchor_hash % 4) * 0.3
					var inner := center + Vector2(cos(angle), sin(angle)) * 2.2
					var outer := center + Vector2(cos(angle), sin(angle)) * 5.6
					draw_line(inner, outer, Color("8f9c62", 0.75), 0.9)
				draw_line(center + Vector2(-2.6, 1.0), center + Vector2(2.6, -1.0), color, 1.0)
				for keepsake: int in range(mini(3, _collection_count)):
					draw_circle(center + Vector2(float(keepsake) * 3.0 - 3.0, -7.0), 1.2, Color("d9c494"))
			ZoneScript.Type.STORAGE:
				# Woven basket: body, rim, cross-weave, hash-tilted handle.
				var basket := Rect2(center - Vector2(5, 3), Vector2(10, 7))
				draw_rect(basket.grow(0.8), Color(0.0, 0.0, 0.0, 0.25), true)
				draw_rect(basket, Color("3a3028"), true)
				draw_rect(basket, color.lightened(0.15), false, 1.3)
				for weave: int in range(3):
					var wx := basket.position.x + 2.0 + float(weave) * 2.5
					draw_line(Vector2(wx, basket.position.y + 1.0), Vector2(wx + 1.2, basket.end.y - 1.0), Color("6b5a42", 0.8), 0.7)
				draw_line(center + Vector2(-4, 0), center + Vector2(4, 0), color, 1.0)
				draw_arc(center + Vector2(0, -2.5), 3.0, PI, TAU, 10, color.lightened(0.1), 1.0)
			ZoneScript.Type.FOOD_FORAGE:
				# Forage marks: sprouted nibble clumps, hash-leaned stems.
				for sprout: int in range(2):
					var stem_base := center + Vector2(float(sprout) * 4.0 - 2.0, 3.5)
					var stem_tip := stem_base + Vector2(float((anchor_hash >> sprout) % 3) - 1.0, -5.0)
					draw_line(stem_base, stem_tip, Color("4d7a4a", 0.9), 0.9)
					draw_circle(stem_tip, 1.3, color.lightened(0.1 if sprout == 0 else 0.2))
				draw_line(center + Vector2(-4, 4), center + Vector2(4, -4), Color("4a3928"), 1.2)


func _draw_setup_marker(cell: Vector2i, color: Color) -> void:
	if cell.x < 0:
		return
	var center := (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size
	var points := PackedVector2Array([
		center + Vector2(0, -4),
		center + Vector2(4, 0),
		center + Vector2(0, 4),
		center + Vector2(-4, 0),
	])
	draw_colored_polygon(points, Color(color, 0.7))


func _zone_color(zone_type: int) -> Color:
	match zone_type:
		ZoneScript.Type.PRODUCTION:
			return Color("b9a18c")
		ZoneScript.Type.SLEEPING:
			return Color("9e88c9")
		ZoneScript.Type.STORAGE:
			return Color("d1a85c")
		ZoneScript.Type.FOOD_FORAGE:
			return Color("70ad72")
		_:
			return Color.MAGENTA


func _on_zones_changed(_change: Dictionary) -> void:
	queue_redraw()


func _on_zone_validity_changed(_zone_id: int, _valid: bool, _reasons: PackedStringArray) -> void:
	queue_redraw()


func _on_setup_state_changed(_zone_id: int, _setup_state: int) -> void:
	queue_redraw()


func set_collection_count(count: int) -> void:
	if _collection_count != count:
		_collection_count = count
		queue_redraw()
