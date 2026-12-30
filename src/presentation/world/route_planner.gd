extends Node2D
var forecast := {}
var post_index := 0
var post_button
const MATERIALS = ["GENERAL_MATERIAL","STONE","METAL"]
const TITLES = ["木柱","石柱","金屬柱"]
var elapsed := 0.0
var suggested := Vector2i(-1,-1)
var game
var plan=preload("res://src/application/services/build_plan.gd").new()
var active=false
var rescue_preview=false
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
	post_button=button("6 木柱",cycle_post)
	refresh()

func cycle_post():
	if active:
		message("確認規劃後再立柱")
		return
	if not forecast.is_empty() and forecast.level>0: suggested=forecast.weak
	if game._current_tool == game.Tool.REINFORCE:
		post_index=(post_index+1)%3
		if post_index==2 and game.colony_simulation.get_capabilities().level<1:
			post_index=0
			message("升級加固工具後可用金屬柱")
	game._set_tool(game.Tool.REINFORCE)
	post_button.text="6 "+TITLES[post_index]
	refresh()

func select(kind):
	stroke=[]
	hint_time=0.0
	mode=""
	game._set_tool(game.Tool.DIG if kind=="DIG" else game.Tool.SOIL if kind=="SOIL" else game.Tool.PLATFORM)
	if kind in ["LADDER","LIFT"]:
		mode=kind
		if kind=="LIFT" and game.colony_simulation.get_capabilities().level<1:
			message("升降機尚未解鎖，請先升級加固工具 · J 木梯 / 8 泥階")
	last=[]
	refresh()

func current():
	if not mode.is_empty():return mode
	if game._is_zone_tool():return str(game._current_zone_type())
	return {game.Tool.DIG:"DIG",game.Tool.SOIL:"SOIL",game.Tool.PLATFORM:"PLATFORM"}.get(game._current_tool,"")

func toggle():
	rescue_preview=false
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
	rescue_preview=false
	if not plan.draft.is_empty():plan.draft.pop_back()
	plan.describe(plan.draft)
	last=[]
	refresh()

func confirm():
	if active and plan.commit():
		toggle()
		message("已排程 · 空白鍵繼續施工" if game._paused else "已確認施工，鼠鼠會依次執行")
	refresh()

func message(text):
	hint=text
	hint_time=3.0
	refresh()

func preview_on_load():
	game.world_view.get_node("FogOfWar")._recompute()
	_process(0.0)
	if not trapped.is_empty():locate()

func locate():
	if trapped.is_empty():return
	var p=trapped[0]
	game.world_camera.focus_cell(p,16)
	if active or not plan.queue.is_empty():return
	var steps=preload("res://src/application/services/rescue_plan.gd").new().suggest(game,plan,trapped)
	if not steps.is_empty():
		toggle()
		select("SOIL")
		rescue_preview=true
		plan.draft=steps
		plan.describe(steps)
		game.world_camera.focus_cell(steps[0].cells[0],16)
		refresh()
		return
	plan.describe([])
	select("LADDER")
	message("未找到短泥階路線 · 有建材可搭木梯，或按 1 從鼠鼠身旁挖側路")

func handle(e):
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_P:toggle();return true
			KEY_J:select("LADDER");return true
			KEY_K:select("LIFT");return true
			KEY_R:locate();return true
			KEY_6:cycle_post();return true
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
		if not mode.is_empty():
			var start=stroke[0]
			stroke=[start]
			var dy=signi(p.y-start.y)
			for i in absi(p.y-start.y):stroke.append(start+Vector2i(0,dy*(i+1)))
		elif game._is_zone_tool() and mode.is_empty():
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
			if not mode.is_empty() and stroke.size()>1:
				# Accept a stroke drawn towards the accessible end as well.
				var forward=plan.line(k,stroke)
				plan.describe(plan.draft+[forward] if active else [forward])
				if not plan.error.is_empty():stroke.reverse()
			var entry=plan.line(k,stroke)
			if active:
				rescue_preview=false
				plan.draft.append(entry)
				plan.describe(plan.draft)
			else:
				plan.describe([entry])
				if not plan.error.is_empty():message(plan.error)
				else:
					var result=game.seal_system.request_build(k,stroke)
					message(_supply_hint(k,stroke) if result.ok else "施工需要已挖開且未被佔用的空格")
		stroke=[]
	refresh()
	return true

func _supply_hint(kind,cells):
	var id=plan.Costs[kind]
	var paths=game.path_service
	var stock=0
	for pile in game.colony_simulation.get_item_system().get_piles():
		if pile.item_type!=id:continue
		if not game.colony_simulation.get_mice().any(func(m):return paths.is_reachable(m.current_cell,pile.cell)):continue
		for pos in game.world_grid.get_cardinal_neighbors(cells[0])+[cells[0]]:
			if paths.is_reachable(pile.cell,pos):
				stock+=pile.available_count()
				break
	var msg="已排程 · 可運到井口的%s %d / %d"%[ResourceVisuals.title(id,"zh"),stock,cells.size()]
	if stock<cells.size():msg+=" · 等待供料，受困可按 R 預覽泥階"
	return msg

func _process(dt):
	if not game._paused: elapsed+=dt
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
	if not game._paused and not game.colony_simulation.get_stability_system().spans.is_empty():queue_redraw()
	if not stroke.is_empty() and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		stroke=[]
		queue_redraw()
	var p=game._mouse_cell()
	var key=[p,game.colony_simulation.get_stability_system().revision,stroke.duplicate(),plan.draft.size(),game._current_tool,current(),game.path_service.get_topology_revision(),active,game._has_pointer_event,game.dig_system.get_designated_count()]
	if last!=key:
		last=key
		plan.route=[]
		forecast={}
		var system=game.colony_simulation.get_stability_system()
		if current()=="DIG" and game._has_pointer_event:
			var cuts=[]
			var queued=game.dig_system.get_designated_cells()
			if game._paint_action==game.PaintAction.DESIGNATE or game.world_grid.is_solid(p):
				cuts.append_array(queued)
				cuts.append_array(game._risk_cells)
			for step in plan.draft:
				if step.kind=="DIG":cuts.append_array(step.cells)
			if not stroke.is_empty():cuts.append_array(stroke)
			elif game.world_grid.is_solid(p) and game.world_view.get_node("FogOfWar").distance_to_frontier(p)<=1:
				cuts.append(p)
			if not cuts.is_empty():
				forecast=system.preview(cuts,p)
				if forecast.is_empty() and system.spans.has(p):forecast=system.spans[p]
			elif system.spans.has(p): forecast=system.spans[p]
			elif game.world_grid.is_traversable(p):
				var top=p
				while game.world_grid.is_traversable(top+Vector2i.UP):top+=Vector2i.UP
				forecast=system.spans.get(top,{})
		if not active:
			plan.warning=""
			if current()=="DIG" and game._has_pointer_event and game.world_grid.is_solid(p) and game.world_view.get_node("FogOfWar").distance_to_frontier(p)<=1:plan.preview(p)
		refresh()
	if active or not mode.is_empty():
		game.dig_cursor_view.hide()
		game._hover_view.hide()

func refresh():
	var k=current()
	post_button.visible=not active
	for i in [6,7]:bar.get_child(i).visible=active
	bar.get_child(0).text="Esc  取消" if active else "P  規劃"
	bar.get_child(9).visible=not plan.queue.is_empty()
	rescue.visible=not trapped.is_empty() and not active
	rescue.text="R 救援"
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
	elif not mode.is_empty():
		if k=="LIFT" and game.colony_simulation.get_capabilities().level<1:msg+=" · 未解鎖，需加固工具"
		else:msg+=" · 每格 "+("1 金屬" if k=="LIFT" else "1 建材")+" · 從可達處上下拖建"
		if not trapped.is_empty():msg+=" · R 救援"
	elif not trapped.is_empty():msg="%d 隻鼠鼠沒有回家路線 · R 預覽泥階救援，或按 1 挖側路"%trapped.size()
	elif not plan.warning.is_empty():msg=plan.warning
	elif not plan.route.is_empty():msg="青點為預計站位   ·   路程 %d 格   ·   向上可挖兩格"%(plan.route.size()-1)
	else:msg+="   ·   徒手攀爬 2 格   /   向上挖 2 格   /   按 P 暫停規劃"
	if game._current_tool==game.Tool.REINFORCE and hint_time<=0:
		var count=game.colony_simulation.get_item_system().get_total_count(MATERIALS[post_index])
		msg=TITLES[post_index]+"  ·  需要 1 "+ResourceVisuals.title(MATERIALS[post_index],"zh")+"（庫存 %d）  ·  點天花板下方，按 6 換材質"%count
	if not forecast.is_empty() and k=="DIG" and plan.error.is_empty() and hint_time<=0:
		var risk=["穩定","落沙","裂紋","危急"][forecast.level]
		var text="跨度 %d 格  ·  負荷 %s/%d  ·  %s"%[forecast.cells.size(),str(forecast.load),forecast.limit,risk]
		if forecast.level>0:text+="   ◆ 建議立柱" if active else "   ◆ 建議立柱（6）"
		if forecast.level==3 and game.colony_simulation.get_stability_system()._deadlines.has(forecast.weak):
			text+="  %d 秒"%ceili(game.colony_simulation.get_stability_system()._deadlines[forecast.weak])
		msg=text+("   |   "+msg if active or not plan.warning.is_empty() else "")
	if rescue_preview and plan.error.is_empty():
		msg="救援預覽 · 使用 %d 泥土鋪回家路線 · Enter 確認 / Esc 取消"%plan.draft.size()
	report.text=msg
	var size=panel.get_combined_minimum_size()
	panel.size=size
	panel.position=Vector2((get_viewport_rect().size.x-size.x)*.5,get_viewport_rect().size.y-size.y-10)
	queue_redraw()

func _draw():
	var system=game.colony_simulation.get_stability_system()
	var fog=game.world_view.get_node("FogOfWar")
	for roof in system.posts:
		var post=system.posts[roof]
		var color={"GENERAL_MATERIAL":"ce8950","STONE":"a5a6b3","METAL":"73c9dc"}.get(post.material,"ce8950")
		for y in range(roof.y+1,post.foot.y+1):
			var origin=Vector2(roof.x,y)*16
			draw_rect(Rect2(origin+Vector2(5,0),Vector2(6,16)),Color("37271f"))
			draw_rect(Rect2(origin+Vector2(6,0),Vector2(4,16)),Color(color))
			draw_rect(Rect2(origin+Vector2(6,0),Vector2(1,16)),Color("ffe9bd",.55))
			for dy in [0,13]:
				var wide=(dy==0 and y==roof.y+1) or (dy==13 and y==post.foot.y)
				draw_rect(Rect2(origin+Vector2(1 if wide else 4,dy),Vector2(14 if wide else 8,3)),Color(color).darkened(.25))
				draw_circle(origin+Vector2(8,dy+1),.8,Color("ffde99"))
	if game._current_tool==game.Tool.REINFORCE and system.spans.has(suggested):
		var start=Vector2(suggested)*16+Vector2(8,0)
		var end=Vector2(system.post_foot(suggested))*16+Vector2(8,16)
		draw_dashed_line(start,end,Color("ffdf75"),1.6,3.0)
	if not forecast.is_empty() and (forecast.level>0 or active or game._current_tool==game.Tool.REINFORCE):
		var tone=Color(["9fdda7","f6ce72","ff9852","ff6950"][forecast.level])
		for p in forecast.cells:
			if fog.distance_to_frontier(p)>1:continue
			var pt=Vector2(p)*16
			draw_rect(Rect2(pt,Vector2(16,1)),Color(tone,.78))
		for anchor in forecast.anchors:
			if fog.distance_to_frontier(anchor)<=1:draw_circle(Vector2(anchor)*16+Vector2(8,14),2.2,Color("95efc7"))
		if forecast.level>0 and fog.distance_to_frontier(forecast.weak)<=1:
			var center=Vector2(forecast.weak)*16+Vector2(8,-4)
			draw_colored_polygon(PackedVector2Array([center+Vector2.UP*4,center+Vector2.RIGHT*3,center+Vector2.DOWN*4,center+Vector2.LEFT*3]),Color("fff095"))
	for p in system.spans:
		var info=system.spans[p]
		if info.level==0 or system.get_warning_level(p)==0 or fog.distance_to_frontier(p)>1: continue
		var t=fmod(elapsed*(.48+info.level*.42)+absf(sin(p.x*54+p.y)),1.0)
		var pos=Vector2(p)*16+Vector2(3+absf(sin(p.x*7))*10,2+13*t*t)
		draw_circle(pos,.4+.26*info.level,Color("daa673",1-t))
		if info.level==3 and info.weak==p:
			var left=system._deadlines.get(p,8.0)
			if left<1.0:
				for drop in system.fall_zone(info):
					if game.world_grid.is_traversable(drop+Vector2i.DOWN):continue
					var y=lerpf(float(p.y),float(drop.y),(1.0-left)*(1.0-left))
					draw_rect(Rect2(Vector2(drop.x*16+3,y*16+2),Vector2(10,8)),Color("ac7146"))
			var c=Vector2(p)*16+Vector2(8+sin(elapsed*33)*.7,8)
			draw_colored_polygon(PackedVector2Array([c+Vector2(-5,4),c+Vector2(0,-5),c+Vector2(5,4)]),Color("ff784e"))
			draw_line(c+Vector2(0,-2),c+Vector2(0,1),Color("311500"),1.0)
			draw_circle(c+Vector2(0,2.5),.65,Color("311500"))

	if not mode.is_empty() and stroke.is_empty() and game._has_pointer_event and get_viewport().gui_get_hovered_control()==null:
		var cell=game._mouse_cell()
		if game.world_grid.is_in_bounds(cell) and fog.distance_to_frontier(cell)<=1:
			var ok=game.seal_system.preview_build(mode,[cell]).ok and (mode!="LIFT" or game.colony_simulation.get_capabilities().level>=1)
			var tint=Color("f2bc72") if ok else Color("dc7461")
			var corner=Vector2(cell)*16
			draw_rect(Rect2(corner+Vector2.ONE,Vector2(14,14)),tint,false,.5)
			for x in [4,12]:draw_line(corner+Vector2(x,2),corner+Vector2(x,14),tint,.8)
			for y in [4,8,12]:draw_line(corner+Vector2(4,y),corner+Vector2(12,y),tint,.8)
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
