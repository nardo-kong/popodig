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
	var ui=game.get_node("UI/Root")
	var skin=ui.theme.duplicate() if ui.theme else Theme.new()
	for state in ["normal","hover","pressed","disabled","focus"]:
		var style=StyleBoxFlat.new()
		style.bg_color=Color({"normal":"42291ce6","hover":"724424","pressed":"8a532b","disabled":"30221a99","focus":"00000000"}[state])
		style.border_color=Color("d59754" if state=="focus" else "aa714178")
		style.set_border_width_all(1)
		style.set_corner_radius_all(5)
		style.set_content_margin_all(4)
		skin.set_stylebox(state,"Button",style)
	for role in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		skin.set_color(role,"Button",Color("ffdfac" if role=="font_color" else "fff1c8"))
	ui.theme=skin
	w=s.world_grid
	h=w.metadata.start_cell
	zones=s.colony_simulation.get_zone_system()
	for key in ["home","world","mice"]: sheet(key)
	if game.first_home:
		sheet("life",3)
		sheet("keepsakes",4)
	s.zone_overlay_view.artwork=sprites
	s.zone_overlay_view.roots=game.root_feature_system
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
	var tap=w.get_feature_id(h+Vector2i(-1,4))
	var feature=s.worldgen_result.feature_registry.get_feature(tap)
	if feature!=null and feature.type_id=="root_cluster":feature.set_meta("hanging",true)
	prop("world0",-16,71,21,true)
	root_sprite=art.get_child(-1)
	prop("world1",112,104,16)
	mushroom=art.get_child(-1)
	light_at(-67,-18,53,"ffa14b",0.22)
	fire=art.get_child(-1)
	light_at(132,107,35,"6ee1cc",0.14)
	light_at(-73,90,44,"ffb778",0.16)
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
		bg.bg_color=Color("2a180fdf")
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
	goal.position=Vector2(24,46)
	s._time_controls.offset_right=-15
	s._time_controls.offset_left=-395
	s._development_view.visible=false
	s.debug_inspector.visible=false
	s._set_tool(s.Tool.DIG)
	s._slow_poll()
	s._notifications._entries.clear()
	s.notifications_view.refresh(0)
	s._update_hud()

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
	if s.first_home:
		# Load-bearing stone ribs divide the two exposed lower ceilings.
		for offset in [Vector2i(-5,3),Vector2i(3,4)]:
			var rib=h+offset
			if w.is_solid(rib) and w.get_feature_id(rib)<0:
				w.set_material(rib,CellData.TerrainMaterial.STONE)
	for x in [8,9]:w.set_water_units(h+Vector2i(x,7),2)
	var a=h+Vector2i(-1,4)
	var f=GeneratedFeature.new("root_cluster",a,[a])
	f.metadata={"food_opportunity":true,"food_reserve_units":10 if s.first_home else 24,"initial_food_yield":0 if s.first_home else 2,"food_produced_total":0,"forage_interval_seconds":8.0,"food_depleted":false,"lifecycle_state":"SIGNAL","reveal_count":0}
	s.worldgen_result.feature_registry.add_feature(f)
	w.set_feature_id(a,f.id)
	w.set_material(a,CellData.TerrainMaterial.ROOT_SOIL)
	s.root_feature_system.reveal_feature(f.id,a+Vector2i.DOWN)
	if not s.first_home:s._ensure_qa_mice(2)
	var mice=s.colony_simulation.get_mice()
	mice[0].current_cell=h+Vector2i(-4,2)
	mice[0].rest=0.85 if s.first_home else 0.06
	if not s.first_home:mice[1].current_cell=h+Vector2i(3,2)
	for unit in [[Zone.Type.SLEEPING,-4,2],[Zone.Type.STORAGE,0,2],[Zone.Type.PRODUCTION,-6,6]]:
		if s.first_home and unit[0]!=Zone.Type.SLEEPING:continue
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
	if not s.first_home:s.colony_simulation.add_item_pile("STONE",h+Vector2i(-3,6),4)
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
	fire.energy=0.22+0.021*sin(clock*2.4)+0.014*sin(clock*5)
	lamp_node.rotation=0.013*sin(clock*1.3)
	lamp_node.visible=w.is_solid(h+Vector2i(-4,-4))
	fire.enabled=lamp_node.visible
	mushroom.visible=not s.first_home and w.has_floor(h+Vector2i(7,6))
	var anchor=h+Vector2i(-1,4)
	var root=s.worldgen_result.feature_registry.get_feature(w.get_feature_id(anchor))
	root_sprite.visible=w.is_solid(anchor) and root!=null and root.get_meta("hanging",false) and w.is_traversable(anchor+Vector2i.DOWN)
	root_sprite.modulate=Color("a08770") if root_sprite.visible and root.metadata.food_reserve_units<=0 else Color.WHITE
	motes.queue_redraw()
	hud.get_node("TutorialPanel").visible=false
	hud.get_node("GameplayHud").visible=expanded
	s.debug_inspector.visible=expanded
	info.text="暖燈洞穴   /   "+s.colony_status_label.text+"　·　"+s._tool_name()
	var hint="1  挖左牆嫩芽　·　4  點下層橙色塊根建覓食區"
	if dig_count>0:hint="按 4 點下層橙色塊根，確認建設"
	if zones.get_zones_by_type(Zone.Type.FOOD_FORAGE,true).size()>0:hint="觀察鼠鼠採集和搬運　·　按 2 在平地直拖兩格建第二個窩"
	if s._is_zone_tool():hint="在有地板的空位直拖兩格，放開確認　·　工坊需要 2 × 2"
	if s._current_tool==s.Tool.FOOD_FORAGE:hint="點根系旁的平地或潮菇，確認覓食區　·　按 1 回到挖掘" if s.first_home else "點下層橙色塊根，確認覓食區　·　按 1 回到挖掘"
	if s._feedback_seconds_remaining>0 and s._last_feedback not in ["feedback.choose_frontier","feedback.paint_zone"]:hint=s.dig_feedback_label.text
	if s.household!=null and s._current_tool==s.Tool.DIG:hint=s.household.guide
	goal.text=hint+"　　V 工具列　 G 全景　 ± 縮放"
	if not s.first_home and s._current_tool==s.Tool.DIG and s._mouse_cell()==h+Vector2i(-1,5):goal.text="食用塊根　·　按 4 再點一下，確認建設覓食區"
	if not expanded and (not s.first_home or w.is_solid(s._mouse_cell())) and s._has_pointer_event and s.dig_cursor_view.visible and not s.dig_cursor_view.valid and not s.world_camera.input_blocked:
		var tip=s._tool_tip(s._mouse_cell())
		if not tip.is_empty():goal.text=str(tip.title)+"　·　"+str(tip.action).split("\n")[0]
	if s.planner!=null and (s.planner.active or not s.planner.mode.is_empty()):
		info.text="暖燈洞穴   ·   "+s.colony_status_label.text+"   ·   "+s.planner.plan.Names.get(s.planner.current(),"規劃")
		goal.text="左鍵拖選   ·   右鍵撤回   ·   Enter 確認   ·   Esc 放棄" if s.planner.active else "從可達處向上或向下拖建   ·   按 1 返回挖掘"
	if s.first_home: info.text=info.text.replace("暖燈洞穴","初來小窩")
	if s._paused:info.text="暫停　"+info.text

func particles():
	for i in 24:
		var p=Vector2(-65+sin(i*41.3)*32+sin(clock+i)*2,35-fmod(clock*2+i*13.13,59))
		if lamp_node.visible:motes.draw_circle(p,0.32,Color(1,.78,.37,.38+.32*sin(clock+i)))
	for i in 6:
		var x=123+i*5
		var c=h+Vector2i(8 if x<136 else 9,7)
		if w.get_water_units(c)==2:motes.draw_line(Vector2(x,112+sin(clock*2+i)),Vector2(x+3,112+sin(clock*2+i)),Color("97ffee"),0.5)

func sheet(name,columns=2):
	var im = load("res://look/"+name+".png").get_image()
	if im.is_compressed():im.decompress()
	for i in columns*columns:
		var side=im.get_width()/columns
		var part=im.get_region(Rect2i((i%columns)*side,(i/columns)*side,side,side))
		var a = Vector2i(side,side)
		var b = Vector2i.ZERO
		for y in side:
			for x in side:
				if part.get_pixel(x,y).a > 0.45:
					a = a.min(Vector2i(x,y))
					b = b.max(Vector2i(x,y))
		var tex = part.get_region(Rect2i(a,b-a+Vector2i.ONE))
		# Sample the illustrations on one soft pixel grid at normal play zoom.
		var factor=minf(1.0,96.0/maxi(tex.get_width(),tex.get_height()))
		tex.resize(maxi(1,roundi(tex.get_width()*factor)),maxi(1,roundi(tex.get_height()*factor)),Image.INTERPOLATE_LANCZOS)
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
	arm.draw.connect(func():
		# Crooked wooden bracket, bindings, brass bell and acorn lantern.
		for x in range(-13,26):
			var y=-17+floor(sin(x*.2)*.78)
			arm.draw_rect(Rect2(x,y,1,3.5),Color("462112"))
			arm.draw_rect(Rect2(x,y+.45,1,1.8),Color("915328"))
			arm.draw_rect(Rect2(x,y+.45,1,.5),Color("cb8142"))
		for x in [-11,0,20]:
			for dx in [-1,0,1]:
				arm.draw_line(Vector2(x+dx,-18),Vector2(x+dx-.5,-14),Color("c48b45" if dx else "885226"),.8)
		arm.draw_line(Vector2(-9,-32),Vector2(-10,-15),Color("512914"),1.7)
		arm.draw_line(Vector2(-9,-32),Vector2(-10,-15),Color("a16836"),.6)
		for x in [0,20]:
			arm.draw_line(Vector2(x,-15),Vector2(x,-7),Color("49250f"),1.1)
			arm.draw_line(Vector2(x,-15),Vector2(x,-7),Color("c89756"),.42)
		arm.draw_circle(Vector2(20,-5),1.05,Color("ffc35b"))
		for j in 6:
			var r=1.5+floor(j*j*.08)
			arm.draw_rect(Rect2(20-r,-11+j,2*r,1),Color("b27329" if j!=4 else "f3b640"))
			arm.draw_rect(Rect2(20-r+.4,-11+j,.72,1),Color("ffdf76"))
		for i in 16:
			var wide=[1,2,4,5,6,6,5,5,5,5,5,4,4,3,2,1][i]
			var y=i-9
			arm.draw_rect(Rect2(-wide,y,2*wide,1),Color("4a2111"))
			if i<6:
				arm.draw_rect(Rect2(-wide+.5,y,2*wide-1,1),Color("8d481c"))
				for x in range(1-wide,wide,2):
					arm.draw_rect(Rect2(x+i%2-.4,y,.85,.75),Color("e79536" if i<5 else "713a16"))
			elif wide>=2:
				arm.draw_rect(Rect2(-wide+.7,y,2*wide-1.4,1),Color("f59823"))
				arm.draw_rect(Rect2(-wide+1.5,y,2*wide-3,1),Color("ffd455"))
		arm.draw_circle(Vector2(0,.5),2.45,Color("fff5ae"))
	)
	var glow = Sprite2D.new()
	var g = GradientTexture2D.new()
	g.width = 256
	g.height = 256
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(.5,.5)
	g.fill_to = Vector2(1,.5)
	g.gradient = Gradient.new()
	g.gradient.offsets = PackedFloat32Array([0,.28,1])
	g.gradient.colors = PackedColorArray([Color("ff992b48"), Color("ff86234c"),Color("ff842000")])
	glow.texture = g
	glow.scale = Vector2.ONE*.31
	glow.material = CanvasItemMaterial.new()
	glow.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	arm.add_child(glow)
