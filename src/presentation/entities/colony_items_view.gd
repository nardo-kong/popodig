class_name ColonyItemsView
extends Node2D

var zones
var item_system
var cell_size := 16
var _refresh_accumulator := 0.0
var _last_signature := ""


func configure(system, logical_cell_size: int, zone_system=null) -> void:
	zones=zone_system
	if zones!=null:
		zones.zones_changed.connect(func(_change):queue_redraw())
		zones.setup_state_changed.connect(func(_id,_state):queue_redraw())
		zones.zone_validity_changed.connect(func(_id,_valid,_reasons):queue_redraw())
	item_system = system
	cell_size = logical_cell_size
	_last_signature = ""
	_refresh_signature()


func _process(delta: float) -> void:
	if item_system == null:
		visible = false
		return
	visible = true
	_refresh_accumulator += delta
	if _refresh_accumulator < 0.1:
		return
	_refresh_accumulator = 0.0
	_refresh_signature()


func _draw() -> void:
	if item_system == null:
		return
	for pile in item_system.get_piles():
		if int(pile.count) <= 0:
			continue
		_draw_pile(pile)


func _draw_pile(pile) -> void:
	var zone=zones.get_zone_at(pile.cell) if zones!=null else null
	if zone!=null and zone.valid and zone.setup_state==Zone.SetupState.SET_UP and pile.item_type in ["FOOD","GENERAL_MATERIAL"]:return
	var center := (Vector2(pile.cell) + Vector2(0.5, 0.5)) * cell_size
	var id := String(pile.item_type)
	if id == "SOIL":
		# A low, unobtrusive heap keeps the tunnel and discoveries readable.
		var foot := center + Vector2(0, cell_size * 0.5 - 2)
		draw_line(foot+Vector2(-5,1.3),foot+Vector2(5,1.3),Color("31160d91"),1.4)
		for i in 9:
			var height=.5+sin(i*PI/8)*1.8+absi(hash(Vector2i(foot)+Vector2i(i,0)))%3*.36
			var base=foot+Vector2(i-4,1.4)
			draw_line(base,base-Vector2(0,height),Color("8e5331"),1.1)
			draw_rect(Rect2(base-Vector2(.5,height),Vector2(1,.6)),Color("ca8751"))
		return
	var icon := ResourceVisuals.texture(id)
	if icon != null:
		var box=ResourceVisuals.fitted_rect(id,center,15.0)
		box.position.y=center.y+7.6-box.size.y
		draw_line(Vector2(box.position.x+1,box.end.y),box.end-Vector2(1,0),Color("18090587"),1.2)
		draw_texture_rect(icon,box,false,Color("eddac3"))



func _refresh_signature() -> void:
	var parts: PackedStringArray = []
	for pile in item_system.get_piles():
		parts.append("%s:%s:%s:%s" % [pile.pile_id, pile.item_type, pile.cell, pile.count])
	var signature := "|".join(parts)
	if signature == _last_signature:
		return
	_last_signature = signature
	queue_redraw()
