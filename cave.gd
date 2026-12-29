extends Node2D
var s
var h:Vector2i
var w
var art=Node2D.new()
var sprites={}
var zones
var hud
var info=Label.new()
var goal=Label.new()
var clock=0.0
var expanded=false
var lamp_node
var mushroom
var root_sprite
var fire
var harvested=0
var dig_count=0
var target
var motes=Node2D.new()

func setup(game, cave_mode):
	s=game
	w=s.world_grid
	h=w.metadata.start_cell
	zones=s.colony_simulation.get_zone_system()
	for key in ["home","world","mice"]: sheet(key)
	s.zone_overlay_view.artwork=sprites
	MouseView.poses=sprites
	if not cave_mode:
		for unused in [art,motes,goal,info]:unused.free()
		set_process(false)
		set_process_input(false)
		return
	if not s._loaded_from_save: build()
	add_child(art)
	art.position=Vector2(h*16)+Vector2(8,8)
	art.z_index=3
	lamp()
	prop("world0",-16,70,18,true)
	root_sprite=art.get_child(-1)
	prop("world1",112,104,16)
	mushroom=art.get_child(-1)
	light_at(-65,10,62,"ffb36c",0.34)
	fire=art.get_child(-1)
	light_at(116,98,48,"46ffed",0.77)
	light_at(-73,90,44,"ffb778",0.32)
	art.add_child(motes)
	motes.draw.connect(particles)
	s.world_camera.max_zoom=8.0
	s.world_camera.zoom_step=0.34
	if not s._loaded_from_save: focus()
	s.dig_system.cell_excavated.connect(func(_p): dig_count+=1)
	hud=s.get_node("UI/Root")
	for l in [info,goal]:
		l.mouse_filter=Control.MOUSE_FILTER_IGNORE
		var bg=StyleBoxFlat.new()
		bg.bg_color=Color("170f0acd")
		bg.set_corner_radius_all(5)
		bg.content_margin_left=9
		bg.content_margin_right=9
		l.add_theme_stylebox_override("normal",bg)
		l.add_theme_color_override("font_color",Color("ffda98"))
		l.add_theme_color_override("font_shadow_color",Color.BLACK)
		l.add_theme_constant_override("shadow_offset_y",2)
		l.add_theme_font_size_override("font_size",16)
		hud.add_child(l)
	info.position=Vector2(24,18)
	goal.position=Vector2(24,44)
	s._time_controls.offset_right=-15
	s._time_controls.offset_left=-395
	s._development_view.visible=false
	s.debug_inspector.visible=false
	s._set_tool(s.Tool.DIG)
	s._slow_poll()
	s._notifications._entries.clear()
	s.notifications_view.refresh(0)
	s._update_hud()
	print("CAVE ",zones.get_zones().size()," units, harvest ",s.root_feature_system.harvest_root_at(h+Vector2i(-1,6)))
	if "--capture" in OS.get_cmdline_user_args(): check()

func focus():
	s.world_camera.position=Vector2(h*16)+Vector2(8,42)
	s.world_camera.zoom=Vector2.ONE*3.52
	s.world_camera.reset_smoothing()

func build():
	for row in [[-3,-5,-3],[-2,-6,2],[-1,-6,4],[1,-6,5],[2,-6,4],[3,4,5],[4,5,6],[5,-7,4],[5,6,7],[6,-7,7],[4,-6,-4],[5,8,9],[6,8,9],[7,8,9]]:
		for x in range(row[1],row[2]+1):
			var c=h+Vector2i(x,row[0])
			if w.get_feature_id(c)<0:
				w.set_excavated(c,true)
				w.set_stability_base(c,0)
	for x in [8,9]:w.set_water_units(h+Vector2i(x,7),2)
	var a=h+Vector2i(-1,4)
	var f=GeneratedFeature.new("root_cluster",a,[a])
	f.metadata={"food_opportunity":true,"food_reserve_units":24,"initial_food_yield":2,"food_produced_total":0,"forage_interval_seconds":8.0,"food_depleted":false,"lifecycle_state":"SIGNAL","reveal_count":0}
	s.worldgen_result.feature_registry.add_feature(f)
	w.set_feature_id(a,f.id)
	w.set_material(a,CellData.TerrainMaterial.ROOT_SOIL)
	s.root_feature_system.reveal_feature(f.id,a+Vector2i.DOWN)
	s._ensure_qa_mice(2)
	var mice=s.colony_simulation.get_mice()
	mice[0].current_cell=h+Vector2i(-4,2)
	mice[0].rest=0.06
	mice[1].current_cell=h+Vector2i(3,2)
	for unit in [[Zone.Type.SLEEPING,-4,2],[Zone.Type.STORAGE,0,2],[Zone.Type.PRODUCTION,-6,6]]:
		var foot=h+Vector2i(unit[1],unit[2])
		var selection=[foot,foot+Vector2i.UP]
		if unit[0]==Zone.Type.PRODUCTION:selection.append_array([foot+Vector2i.RIGHT,foot+Vector2i(1,-1)])
		var plan=zones.preview_units(unit[0],selection)
		if plan.anchors.is_empty():
			push_error(str(plan))
			continue
		zones.confirm_units(unit[0],selection,plan.anchors)
		var z=zones.get_zone_at(foot)
		zones.begin_setup(z.zone_id)
		zones.apply_setup_material(z.zone_id,z.setup_material_required,20)
	s.colony_simulation.add_item_pile("STONE",h+Vector2i(-3,6),4)
	s._tutorial_flags.clear()

func _input(e):
	if s==null or s.world_camera.input_blocked or s._zone_dialog!=null:return
	if e is InputEventMagnifyGesture:
		s.world_camera._set_zoom(s.world_camera.zoom.x*e.factor)
		get_viewport().set_input_as_handled()
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_V:
				expanded=not expanded
				s._development_view.visible=expanded
			KEY_G: focus()
			KEY_EQUAL,KEY_MINUS:s.world_camera._set_zoom(s.world_camera.zoom.x+(0.55 if e.keycode==KEY_EQUAL else -0.55))
			_:return
		get_viewport().set_input_as_handled()

func _process(dt):
	if hud==null:return
	if not s._paused:clock+=dt
	fire.energy=0.34+0.035*sin(clock*2.4)+0.014*sin(clock*5)
	lamp_node.rotation=0.013*sin(clock*1.3)
	lamp_node.visible=w.is_solid(h+Vector2i(-4,-4))
	fire.enabled=lamp_node.visible
	mushroom.visible=w.has_floor(h+Vector2i(7,6))
	root_sprite.visible=w.is_solid(h+Vector2i(-1,4))
	motes.queue_redraw()
	hud.get_node("TutorialPanel").visible=false
	hud.get_node("GameplayHud").visible=expanded
	s.debug_inspector.visible=expanded
	info.text="暖燈洞穴   /   "+s.colony_status_label.text+"　·　"+s._tool_name()
	var hint="1  挖左牆嫩芽　·　4  點下層橙色塊根建覓食區"
	if dig_count>0:hint="按 4 點下層橙色塊根，確認建設"
	if zones.get_zones_by_type(Zone.Type.FOOD_FORAGE,true).size()>0:hint="觀察鼠鼠採集和搬運　·　按 2 在平地直拖兩格建第二個窩"
	if s._is_zone_tool():hint="在有地板的空位直拖兩格，放開確認　·　工坊需要 2 × 2"
	if s._current_tool==s.Tool.FOOD_FORAGE:hint="點下層橙色塊根，確認覓食區　·　按 1 回到挖掘"
	if s._feedback_seconds_remaining>0 and s._last_feedback not in ["feedback.choose_frontier","feedback.paint_zone"]:hint=s.dig_feedback_label.text
	goal.text=hint+"　　V 工具列　 G 全景　 ± 縮放"
	if s._current_tool==s.Tool.DIG and s._mouse_cell()==h+Vector2i(-1,5):goal.text="食用塊根　·　按 4 再點一下，確認建設覓食區"
	if not expanded and s._has_pointer_event and s.dig_cursor_view.visible and not s.dig_cursor_view.valid and not s.world_camera.input_blocked:
		var tip=s._tool_tip(s._mouse_cell())
		if not tip.is_empty():goal.text=str(tip.title)+"　·　"+str(tip.action).split("\n")[0]
	if s._paused:info.text="暫停　"+info.text

func particles():
	for i in 24:
		var p=Vector2(-65+sin(i*41.3)*32+sin(clock+i)*2,35-fmod(clock*2+i*13.13,59))
		if lamp_node.visible:motes.draw_circle(p,0.32,Color(1,.78,.37,.38+.32*sin(clock+i)))
	for i in 6:
		var x=123+i*5
		var c=h+Vector2i(8 if x<136 else 9,7)
		if w.get_water_units(c)==2:motes.draw_line(Vector2(x,112+sin(clock*2+i)),Vector2(x+3,112+sin(clock*2+i)),Color("97ffee"),0.5)

func check():
	await get_tree().create_timer(0.8).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://play.png")
	var foot=h+Vector2i(-1,6)
	s._set_tool(s.Tool.FOOD_FORAGE)
	for down in [true,false]:
		var event=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT
		event.pressed=down
		event.position=s.world_view.get_global_transform_with_canvas()*(Vector2(foot+Vector2i.UP)*16+Vector2(8,8))
		s._handle_dig_input(event)
	if s._zone_dialog!=null:s._zone_dialog.get_ok_button().pressed.emit()
	s._set_tool(s.Tool.DIG)
	s._begin_paint(s.PaintAction.DESIGNATE,h+Vector2i(-6,0))
	s._end_paint()
	for i in 700:s.colony_simulation.fixed_tick(0.05)
	var z=zones.get_zone_at(foot)
	print("CHECK dig=",dig_count," forage=",z.setup_state if z else -1," batches=",s.colony_simulation.get_production_system().completed_batches," root=",s.worldgen_result.feature_registry.get_feature(w.get_feature_id(foot+Vector2i(0,-2))).metadata)
	await get_tree().create_timer(.45).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://later.png")
	get_tree().quit()
func sheet(name):
	var im = load("res://look/"+name+".png").get_image()
	if im.is_compressed():im.decompress()
	for i in 4:
		var part = im.get_region(Rect2i((i%2)*627,(i/2)*627,627,627))
		var a = Vector2i(627,627)
		var b = Vector2i.ZERO
		for y in 627:
			for x in 627:
				if part.get_pixel(x,y).a > 0.45:
					a = a.min(Vector2i(x,y))
					b = b.max(Vector2i(x,y))
		var tex = part.get_region(Rect2i(a,b-a+Vector2i.ONE))
		tex.generate_mipmaps()
		sprites[name+str(i)] = ImageTexture.create_from_image(tex)

func prop(id,x,y,w,hang=false):
	var s = Sprite2D.new()
	s.texture = sprites[id]
	s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	s.scale = Vector2.ONE * w / s.texture.get_width()
	s.position = Vector2(x,y) + Vector2(0, (1 if hang else -1)*s.texture.get_height()*s.scale.y/2)
	art.add_child(s)

func light_at(x,y,r,c,power):
	var t = GradientTexture2D.new()
	t.width = 256
	t.height = 256
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(.5,.5)
	t.fill_to = Vector2(1,.5)
	t.gradient = Gradient.new()
	t.gradient.colors = PackedColorArray([Color.WHITE,Color(1,1,1,0)])
	var l = PointLight2D.new()
	l.texture = t
	l.texture_scale = r/128.0
	l.color = Color(c)
	l.energy = power
	l.position = Vector2(x,y)
	art.add_child(l)

func lamp():
	var n = Node2D.new()
	lamp_node=n
	n.position=Vector2(-67,-52)
	art.add_child(n)
	var arm=Node2D.new()
	arm.position.y=32
	n.add_child(arm)
	for row in [[ -13,-18,39,3,"58321e"],[-13,-18,39,1,"aa6b3b"],[-12,-17,36,1,"86512b"],[-2,-18,1,4,"e8b674"],[19,-18,1,8,"d39550"],[18,-18,3,2,"e8b674"],[17,-10,5,5,"9c541e"],[18,-11,3,2,"dd912e"],[16,-7,7,2,"e59737"],[18,-10,1,4,"ffe592"],[19,-5,1,1,"ffea9a"],[-1,-32,2,28,"483123"],[0,-32,0.6,28,"b48153"],[-4,-5,8,10,"663620"],[-5,-3,10,6,"ad6228"],[-4,-3,8,6,"ffa739"],[-3,-3,6,7,"ffda69"],[-2,-2,4,5,"fff7b6"],[-6,-6,12,2,"75432a"],[-5,-7,10,2,"ac7146"],[-3,-8,6,1,"dfa768"],[-3,-6,1,1,"713e25"],[0,-7,1,1,"713e25"],[2,-6,1,1,"713e25"],[-4,4,8,1,"a65326"],[-2,5,4,1,"744128"]]:
		var p = Polygon2D.new()
		var r = Rect2(row[0],row[1],row[2],row[3])
		p.polygon = PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])
		p.color = Color(row[4])
		arm.add_child(p)
	var glow = Sprite2D.new()
	var g = GradientTexture2D.new()
	g.width = 256
	g.height = 256
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(.5,.5)
	g.fill_to = Vector2(1,.5)
	g.gradient = Gradient.new()
	g.gradient.offsets = PackedFloat32Array([0,.28,1])
	g.gradient.colors = PackedColorArray([Color("ff992b78"), Color("ff86234c"),Color("ff842000")])
	glow.texture = g
	glow.scale = Vector2.ONE*.4
	glow.material = CanvasItemMaterial.new()
	glow.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	arm.add_child(glow)
