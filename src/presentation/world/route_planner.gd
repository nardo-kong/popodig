extends Node2D
var game
var plan=preload("res://src/application/services/build_plan.gd").new()
var active=false
var prior=false
var mode=""
var stroke=[]
var bar=HBoxContainer.new()
var report=Label.new()
var apply
var rescue
var timer=0.0
var last=[]
var trapped=[]
var hint=""
var hint_time=0.0
var panel=PanelContainer.new()

func button(title,fn):
	var b=Button.new()
	b.text=title
	b.focus_mode=Control.FOCUS_NONE
	b.pressed.connect(fn)
	bar.add_child(b)
	return b

func setup(g):
	game=g
	plan.game=g
	z_index=29
	var ui=g.get_node("UI/Root")
	var old_hud=ui.get_node("GameplayHud")
	old_hud.offset_top-=78
	old_hud.offset_bottom-=78
	ui.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	panel.grow_horizontal=Control.GROW_DIRECTION_BOTH
	panel.grow_vertical=Control.GROW_DIRECTION_BEGIN
	panel.offset_bottom=-8
	panel.offset_top=-86
	var style=StyleBoxFlat.new()
	style.bg_color=Color("231912ee")
	style.set_corner_radius_all(8)
	style.set_content_margin_all(7)
	panel.add_theme_stylebox_override("panel",style)
	var rows=VBoxContainer.new()
	panel.add_child(rows)
	rows.add_child(report)
	report.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	report.add_theme_color_override("font_color",Color("ffdb9e"))
	rows.add_child(bar)
	bar.alignment=BoxContainer.ALIGNMENT_CENTER
	button("P  規劃",toggle)
	button("1  挖掘",select.bind("DIG"))
	button("8  泥階",select.bind("SOIL"))
	button("9  平台",select.bind("PLATFORM"))
	button("J  木梯",select.bind("LADDER"))
	button("K  升降機",select.bind("LIFT"))
	button("撤回",undo)
	apply=button("確認施工 ↵",confirm)
	rescue=button("定位求救",locate)
	button("停止後續",stop_queue)
	refresh()

func select(kind):
	mode=""
	game._set_tool(game.Tool.DIG if kind=="DIG" else game.Tool.SOIL if kind=="SOIL" else game.Tool.PLATFORM)
	if kind in ["LADDER","LIFT"]:mode=kind
	last=[]
	refresh()

func current():
	if not mode.is_empty():return mode
	if game._is_zone_tool():return str(game._current_zone_type())
	return {game.Tool.DIG:"DIG",game.Tool.SOIL:"SOIL",game.Tool.PLATFORM:"PLATFORM"}.get(game._current_tool,"")

func toggle():
	if active:
		active=false
		game._paused=prior
		stroke=[]
		plan.draft=[]
		plan.error=""
		plan.warning=""
	else:
		if not plan.queue.is_empty():
			message("已有施工順序，請等候或停止後續工程")
			return
		prior=game._paused
		game._paused=true
		active=true
		game._end_paint()
		select("DIG")
	last=[]
	refresh()

func stop_queue():
	plan.queue.clear()
	plan.blocked=""
	message("停止後續工程，已派發的工作保留")

func undo():
	if not plan.draft.is_empty():plan.draft.pop_back()
	plan.describe(plan.draft)
	last=[]
	refresh()

func confirm():
	if active and plan.commit():
		toggle()
		message("已確認施工，鼠鼠會依次執行")
	refresh()

func message(text):
	hint=text
	hint_time=3.0
	refresh()

func locate():
	if trapped.is_empty():return
	var p=trapped[0]
	game.world_camera.focus_cell(p,16)
	select("LADDER")
	message("由可達的井口向下拉木梯，或按 1 從側面挖通")

func handle(e):
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_P:toggle();return true
			KEY_J:select("LADDER");return true
			KEY_K:select("LIFT");return true
			KEY_R:locate();return true
		if active:
			match e.keycode:
				KEY_ESCAPE:toggle();return true
				KEY_ENTER,KEY_KP_ENTER:confirm();return true
				KEY_BACKSPACE,KEY_Z:undo();return true
				KEY_SPACE,KEY_5,KEY_6,KEY_F9,KEY_H,KEY_C,KEY_I:return true
	if not active and mode.is_empty():return false
	if e is InputEventMouseMotion and not stroke.is_empty():
		var p=game._viewport_position_to_cell(e.position)
		if not game.world_grid.is_in_bounds(p):return true
		if game._is_zone_tool() and mode.is_empty():
			var a=stroke[0]
			stroke=[a]
			for y in range(mini(a.y,p.y),maxi(a.y,p.y)+1):
				for x in range(mini(a.x,p.x),maxi(a.x,p.x)+1):
					if Vector2i(x,y)!=a:stroke.append(Vector2i(x,y))
		else:
			for q in game._cardinal_line(stroke.back(),p):
				if not stroke.has(q):stroke.append(q)
		queue_redraw()
		return true
	if not e is InputEventMouseButton:return false
	var p=game._viewport_position_to_cell(e.position)
	if e.button_index==MOUSE_BUTTON_RIGHT:
		if e.pressed:
			if active:undo()
			elif game.seal_system.has_request(p):game.seal_system.cancel_request(p)
			elif game.world_grid.transit.has(p):game._confirm_removal([p],true)
		return true
	if e.button_index!=MOUSE_BUTTON_LEFT:return false
	if e.pressed:
		if game.world_grid.is_in_bounds(p):stroke=[p]
	elif not stroke.is_empty():
		var k=current()
		if not k.is_empty():
			var entry=plan.line(k,stroke)
			if active:
				plan.draft.append(entry)
				plan.describe(plan.draft)
			else:
				plan.describe([entry])
				if not plan.error.is_empty():message(plan.error)
				else:
					var result=game.seal_system.request_build(k,stroke)
					message("已安排施工" if result.ok else "無法施工，請檢查空位")
		stroke=[]
	refresh()
	return true

func _process(dt):
	timer-=dt
	hint_time-=dt
	var modal=game.world_camera.input_blocked or is_instance_valid(game._zone_dialog)
	panel.visible=not modal
	visible=not modal
	if active:game._paused=true
	if timer<=0:
		timer=.25
		if not game._paused and not plan.queue.is_empty():plan.dispatch()
		trapped=[]
		var home=game.path_service.landing(game.world_grid.metadata.start_cell,true)
		for m in game.colony_simulation.get_mice():
			if game.path_service.find_path(m.current_cell,home).is_empty():trapped.append(m.current_cell)
		refresh()
	if modal:return
	if not stroke.is_empty() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		stroke=[]
		queue_redraw()
	var p=game._mouse_cell()
	var key=[p,current(),game.path_service.get_topology_revision(),active,game._has_pointer_event,game.dig_system.get_designated_count()]
	if last!=key:
		last=key
		plan.route=[]
		if not active:
			plan.warning=""
			if current()=="DIG" and game._has_pointer_event and game.world_grid.is_solid(p) and game.world_view.get_node("FogOfWar").distance_to_frontier(p)<=1:plan.preview(p)
		refresh()
	if active or not mode.is_empty():
		game.dig_cursor_view.hide()
		game._hover_view.hide()

func refresh():
	var k=current()
	for i in [6,7]:bar.get_child(i).visible=active
	bar.get_child(0).text="Esc  取消" if active else "P  規劃"
	bar.get_child(9).visible=not plan.queue.is_empty()
	rescue.visible=not trapped.is_empty()
	apply.disabled=plan.draft.is_empty() or not plan.error.is_empty()
	var msg=plan.Names.get(k,"施工")
	if active:
		msg+="  ·  %d 筆   "%plan.draft.size()
		for id in plan.costs:
			var stock=game.colony_simulation.get_item_system().get_total_count(id)
			msg+=ResourceVisuals.title(id,"zh")+" %d/%d  "%[plan.costs[id],stock]
		msg+=plan.error if not plan.error.is_empty() else plan.warning if not plan.warning.is_empty() else "2 睡窩   3 倉儲   4 覓食   7 工坊   ·   需求 / 庫存"
	elif hint_time>0:msg=hint
	elif not plan.queue.is_empty():msg="施工剩餘 %d 筆  "%plan.queue.size()+plan.blocked
	elif not trapped.is_empty():msg="%d 隻鼠鼠求救   ·   R 定位，接通梯子或挖救援通道"%trapped.size()
	elif not plan.warning.is_empty():msg=plan.warning
	elif not plan.route.is_empty():msg="青點為預計站位   ·   路程 %d 格   ·   向上可挖兩格"%(plan.route.size()-1)
	elif not mode.is_empty():msg+="  ·  每格 "+("1 金屬，需加固工具" if k=="LIFT" else "1 建材")+"   左鍵拖建   右鍵拆除"
	else:msg+="   ·   徒手攀爬 2 格   /   向上挖 2 格   /   按 P 暫停規劃"
	report.text=msg
	var size=panel.get_combined_minimum_size()
	panel.size=size
	panel.position=Vector2((get_viewport_rect().size.x-size.x)*.5,get_viewport_rect().size.y-size.y-10)
	queue_redraw()

func _draw():
	for entry in plan.draft+plan.queue+[plan.line(current(),stroke)]:
		var tone=Color("f3b458") if entry.kind=="DIG" else Color("7bcde6") if entry.kind.is_valid_int() else Color("89ddab")
		for p in entry.cells:
			var r=Rect2(Vector2(p)*16,Vector2(16,16)).grow(-.5)
			draw_rect(r,Color(tone,.24))
			draw_rect(r,tone,false,.65)
	var prev=null
	for p in plan.route:
		var center=Vector2(p)*16+Vector2(8,8)
		if prev!=null:draw_line(prev,center,Color("78e5d8"),.7)
		draw_circle(center,1.1,Color("aaffdf"))
		prev=center
	if prev!=null:draw_arc(prev,4,0,TAU,24,Color("8af6dc"),1.1)
	for p in trapped:
		var pt=Vector2(p)*16+Vector2(8,-5)
		draw_circle(pt,4,Color("ac3724"))
		draw_line(pt+Vector2(0,-2.5),pt+Vector2(0,.7),Color.WHITE,1)
		draw_circle(pt+Vector2(0,2),.65,Color.WHITE)
