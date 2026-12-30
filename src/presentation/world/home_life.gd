extends Node2D

var life=preload("res://src/domain/colony/household.gd").new()
var page=PanelContainer.new()
var book=Button.new()
var prior=false
var rows=VBoxContainer.new()
var game
var art
var guide=""
var last=-1
var visitor_sound=AudioStreamPlayer.new()
var icons={"amber_drop":"life6","old_button":"life7","crystal_tear":"life8"}

func setup(g,demo,saved):
	game=g
	art=demo.sprites
	var n=0
	for id in life.Discovery.COLLECTIBLES:
		if icons.has(id):continue
		icons[id]="keepsakes"+str(n)
		n+=1
	life.configure(g.colony_simulation,g.world_grid,g.path_service,g.worldgen_result.feature_registry,saved)
	z_index=15
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var ui=g.get_node("UI/Root")
	ui.add_child(book)
	book.text="B  家園日記"
	book.position=Vector2(24,78)
	book.focus_mode=Control.FOCUS_NONE
	book.pressed.connect(toggle)
	ui.add_child(page)
	page.visible=false
	page.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	page.offset_left=-302
	page.offset_right=302
	page.offset_top=-265
	page.offset_bottom=265
	var bg=StyleBoxFlat.new()
	bg.bg_color=Color("2b201b")
	bg.border_color=Color("b98a53")
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(15)
	bg.content_margin_left=24
	bg.content_margin_right=24
	bg.content_margin_top=16
	bg.content_margin_bottom=16
	page.add_theme_stylebox_override("panel",bg)
	var panel=VBoxContainer.new()
	page.add_child(panel)
	var head=HBoxContainer.new()
	panel.add_child(head)
	var heading=label(head,"家園日記",25)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button(head,"回到洞穴  Esc",toggle)
	var scroll=ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation",8)
	scroll.add_child(rows)
	add_child(visitor_sound)
	visitor_sound.volume_db=-16
	var clip=AudioStreamWAV.new()
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate=22050
	var bytes=PackedByteArray()
	bytes.resize(44100)
	var rng=RandomNumberGenerator.new()
	rng.seed=27
	var sample=0.0
	for i in 22050:
		sample=lerpf(sample,rng.randf_range(-1,1),.42)
		var t=float(i)/22050
		var dt=fmod(t,.31)
		bytes.encode_s16(i*2,int(sample*26000*sin(minf(1,dt/.18)*PI)))
	clip.data=bytes
	visitor_sound.stream=clip
	update_home()

func label(parent,text,size=16):
	var l=Label.new()
	l.text=text
	l.add_theme_color_override("font_color",Color("ffda9e") if size>16 else Color("f1e3cd"))
	l.add_theme_font_size_override("font_size",size)
	parent.add_child(l)
	return l

func button(parent,text,fn):
	var b=Button.new()
	b.text=text
	b.pressed.connect(fn)
	parent.add_child(b)
	return b

func toggle():
	if page.visible:
		page.hide()
		game._paused=prior
		game._sync_camera_input()
		update_home()
	elif not game.world_camera.input_blocked and not is_instance_valid(game._zone_dialog):
		prior=game._paused
		game._paused=true
		page.show()
		page.move_to_front()
		game._sync_camera_input()
		fill()

func crop_at(p):
	for f in life.roots:
		if f.hidden or not life.world.is_solid(f.anchor):continue
		if p==f.anchor:return f
		if f.metadata.get("crop","")=="潮菇" and p==f.anchor+Vector2i.UP:return f
		if f.anchor==life.home+Vector2i(-1,4) and p==f.anchor+Vector2i.DOWN:return f
	return null

func handle(event):
	if event is InputEventKey and event.pressed and not event.echo:
		if page.visible and event.keycode==KEY_ESCAPE:
			toggle()
			return true
		if event.keycode==KEY_B and not (get_viewport().gui_get_focus_owner() is LineEdit):
			toggle()
			return true
	return page.visible

func fill(note=""):
	life.refresh()
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	if note!="":label(rows,note,17)
	var d=life.data
	var controls=HBoxContainer.new()
	rows.add_child(controls)
	if d.visitor:
		label(controls,"洞口有訪客",18)
		var yes=button(controls,"邀請入住",func():
			if life.invite():toggle()
			else:fill())
		yes.disabled=life.missing!=""
		button(controls,"先獨居",alone)
		label(rows,life.missing if life.missing!="" else "空窩、食物和通路都準備好了。")
	elif d.alone:button(controls,"重新開放來訪",alone)
	else:
		label(controls,"洞口很安靜。")
		button(controls,"暫停來訪",alone)
	label(rows,"住在這裏的鼠鼠",19)
	for m in life.sim.get_mice():
		var id=m.mouse_id
		var r=d.residents[id]
		var row=HBoxContainer.new()
		rows.add_child(row)
		icon(row,"life1" if m==life.sim.get_mice()[0] else "life2")
		var field=LineEdit.new()
		field.text=r.name
		field.max_length=10
		field.custom_minimum_size.x=135
		row.add_child(field)
		button(row,"改名",rename_mouse.bind(id,field))
		label(row,"  "+life.CHARACTERS[int(r.trait)])
	label(rows,"糧食與種植",19)
	label(rows,"可達食物 %d  ·  種子一次採收，活根和濕地菇會再生。"%life.stock)
	for root in life.roots:
		if root.hidden or not life.world.is_solid(root.anchor):continue
		var row=HBoxContainer.new()
		rows.add_child(row)
		var kind=root.metadata.get("crop","塊根")
		button(row,"定位",focus.bind(root.anchor))
		label(row,"%s   餘 %d  ·  %s"%[kind,int(root.metadata.food_reserve_units),"需鄰水再生" if kind=="潮菇" else "緩慢再生" if kind=="活根" else "採完即止"])
	var reason=life.garden_reason()
	if d.garden>=0:label(rows,"種植箱  ·  生長 %d%%，庫存達 8 份時暫停。"%int(100*minf(1,d.garden_work/40.0)))
	elif reason!="":label(rows,"種植箱  ·  "+reason)
	else:button(rows,"在倉庫播種  ·  2 食物＋2 建材",func():fill(life.plant()))
	label(rows,"帶回家的珍藏",19)
	var shelf=HFlowContainer.new()
	rows.add_child(shelf)
	var seen={}
	for item in d.objects:
		if item.placed and not seen.has(item.id):
			seen[item.id]=true
			var view=icon(shelf,icons.get(item.id,"life8"))
			view.tooltip_text=life.Discovery.COLLECTION_TITLES[item.id].zh
	if seen.is_empty():label(shelf,"窩旁還有空位，留給下一次發現。")
	label(rows,"小窩記事",19)
	for i in range(d.journal.size()-1,-1,-1):
		var e=d.journal[i]
		label(rows,"%02d:%02d    %s"%[int(e.time)/60,int(e.time)%60,e.text])

func icon(parent,key):
	var tex=TextureRect.new()
	tex.texture=art[key]
	tex.custom_minimum_size=Vector2(42,42)
	tex.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	parent.add_child(tex)
	return tex

func rename_mouse(id,field):
	var chosen=field.text.strip_edges()
	if chosen!="":
		life.data.residents[id].name=chosen
		fill("名字已改成「"+chosen+"」。")

func alone():
	life.data.alone=not life.data.alone
	life.data.visitor=false
	life.refresh()
	fill()

func focus(p):
	toggle()
	game.world_camera.focus_cell(p,16)

func advance(dt):
	life.advance(dt)
	if life.arrival_sound:
		visitor_sound.play()
		life.arrival_sound=false
	if last!=int(life.data.time*2):
		last=int(life.data.time*2)
		update_home()

func _process(_dt):
	book.visible=not game.world_camera.input_blocked and not is_instance_valid(game._zone_dialog)
	if not game._paused:queue_redraw()

func update_home():
	var d=life.data
	var sim=life.sim
	var zones=sim.get_zone_system()
	var storage=game._zone_ready(zones,Zone.Type.STORAGE)
	book.text="B  洞口有訪客" if d.visitor else "B  家園日記"
	guide="左牆嫩芽藏着種子，草窩下方有金光。按 1 選一處挖開。"
	if d.visitor:guide="洞口有訪客  ·  "+(life.missing if life.missing!="" else "按 B 邀請入住，或先獨居")
	elif d.dig>0:
		if d.dig<2:guide="再挖一格，看看附近有沒有新線索。"
		elif not storage:guide="按 3 在平地直拖兩格建倉庫，讓鼠鼠收好物資。"
		elif not zones.get_zones_by_type(Zone.Type.FOOD_FORAGE,true).any(func(z):return z.setup_state==Zone.SetupState.SET_UP and game.root_feature_system.harvest_root_at(z.identity_anchor)>=0):guide="按 B 找尚有存糧的根系，按 4 點旁邊的平地覓食。"
		elif life.beds.size()==1 and not d.alone and d.invitations>0:guide="想迎接同伴？按 2 在平地直拖兩格，為訪客鋪窩。"
		elif sim.get_production_system().completed_batches==0:guide="找灰色石紋或銅光，按 7 建 2 × 2 工坊，點工坊生產。"
		elif sim.get_capabilities().level<1:guide="按 V 查看群體工具升級，讓大家能挖開岩石。"
		elif d.garden<0:guide="按 B 在倉庫播種，或向深處找新的根系。"
		else:guide="試試在遠方建立補給點，縮短鼠鼠的搬運路線。"
	if life.stock<=1:guide="糧食不足  ·  尋找嫩芽，或按 B 定位有存糧的根系，按 4 設置覓食區。"
	if game.planner!=null and not game.planner.trapped.is_empty():guide="有鼠鼠回不了家，按 R 定位，搭梯或從側面挖通。"
	var updated={}
	for z in life.beds:
		var age=d.time-float(d.ages[str(z.zone_id)])
		updated[z.zone_id]="life4" if age>=180 and storage and life.stock>=2 else "home0" if age>=60 and life.stock>0 else "life3"
	if game.zone_overlay_view.bed_art!=updated:
		game.zone_overlay_view.bed_art=updated
		game.zone_overlay_view.queue_redraw()
	queue_redraw()

func draw_prop(key,point,width):
	var tex=art[key]
	var extent=tex.get_size()*width/tex.get_width()
	draw_texture_rect(tex,Rect2(point-Vector2(width*.5,extent.y),extent),false)

func _draw():
	var d=life.data
	var h=life.home
	if d.visitor and life.entrance.x>=0:
		var pt=Vector2(life.entrance)*16+Vector2(8,16)
		draw_prop("life2",pt+Vector2(sin(d.time*1.4)*3,-absf(sin(d.time*3))*.55),13)
		draw_circle(pt+Vector2(0,-21),2,Color("ffcd72"))
	for f in life.roots:
		var kind=f.metadata.get("crop","")
		if f.hidden or kind=="" or not life.world.is_solid(f.anchor):continue
		var pt=Vector2(f.anchor)*16+Vector2(8,0)
		if kind=="潮菇":
			var occupied=life.sim.get_zone_system().get_zone_at(f.anchor+Vector2i.UP)!=null
			draw_prop("world1",pt+Vector2(-4.6 if occupied else 0,0),8 if occupied else 14 if f.metadata.food_reserve_units>0 else 7)
		else:draw_prop("world0",pt+Vector2(0,16),13)
	if d.garden>=0:
		var z=life.sim.get_zone_system().get_zone(int(d.garden))
		if z!=null:draw_prop("life5",Vector2(z.identity_anchor)*16+Vector2(8,-6),13)
	var placed=0
	var displayed={}
	for item in d.objects:
		var key=icons.get(item.id,"life8")
		if item.placed and not life.beds.is_empty():
			if displayed.has(item.id):continue
			displayed[item.id]=true
			var bed=life.beds[placed%life.beds.size()]
			var slot=int(placed/life.beds.size())
			if slot<3:
				var stand=Vector2(bed.identity_anchor)*16+Vector2(0,-8)
				for dx in [1,14]:
					draw_line(stand+Vector2(dx,1),stand+Vector2(dx,3.5),Color("653a22"),1.4)
					draw_circle(stand+Vector2(dx,.9),.4,Color("e9b367"))
				draw_rect(Rect2(stand+Vector2(-1,0),Vector2(18,1.6)),Color("542d19"))
				draw_rect(Rect2(stand+Vector2(-1,0),Vector2(18,.6)),Color("b8793f"))
				draw_prop(key,stand+Vector2(2+slot*6,0),5.6)
			placed+=1
		elif not item.placed:
			var carrier=life.sim.get_mouse(item.carrier)
			if carrier==null:draw_prop(key,Vector2(life.world.index_to_cell(int(item.at)))*16+Vector2(8,16),7)
			else:draw_prop(key,Vector2(carrier.current_cell)*16+Vector2(4,4),6)
	var amber=h+Vector2i(-3,3)
	var feature=life.registry.get_feature(life.world.get_feature_id(amber))
	if feature!=null and feature.metadata.get("definition_id","")=="amber_drop" and feature.hidden:
		var center=Vector2(amber)*16+Vector2(8,7)
		for dir in [Vector2.UP,Vector2.RIGHT]:
			var arm=dir*(2.5+sin(d.time*3))
			draw_line(center-arm,center+arm,Color("ffd173"),.9)
