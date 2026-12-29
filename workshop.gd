extends ColorRect

var game
var production
var zone_id := -1
var heading: Label
var status: Label
var details: Label
var note: Label
var meter: ProgressBar
var supply: Button
var buttons := {}
var elapsed := 0.0
var rows: VBoxContainer

func line(size: int, tint: String) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color(tint))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(l)
	return l

func button(parent: Control, caption: String, callback: Callable) -> Button:
	var b := Button.new()
	b.text = caption
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 38
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func configure(owner_game):
	game = owner_game
	production = game.colony_simulation.get_production_system()
	color = Color("130d084d")
	z_index = 190
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	center.add_child(panel)
	panel.custom_minimum_size.x = 430
	var style := StyleBoxFlat.new()
	style.bg_color = Color("241b16")
	style.border_color = Color("ac8050")
	style.set_border_width_all(1)
	style.set_corner_radius_all(14)
	style.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", style)
	rows = VBoxContainer.new()
	panel.add_child(rows)
	rows.add_theme_constant_override("separation", 12)
	heading = line(22,"ffdc97")
	for key in ["building","metal"]:
		var id = key
		var recipe = production.RECIPES[id]
		var b = button(rows,"",choose.bind(id))
		b.icon = ResourceVisuals.texture(recipe.output)
		b.add_theme_constant_override("icon_max_width",30)
		b.toggle_mode = true
		buttons[id] = b
	rows.add_child(HSeparator.new())
	status = line(17,"ffe2af")
	meter = ProgressBar.new()
	meter.custom_minimum_size.y = 24
	rows.add_child(meter)
	details = line(15,"eadcc9")
	note = line(14,"d5b992")
	var bar := HBoxContainer.new()
	rows.add_child(bar)
	supply = button(bar,"",toggle_supply)
	button(bar,"關閉   Esc",dismiss)
	hide()

func open(id: int):
	zone_id = id
	note.text = "選擇配方後，鼠鼠會自動重複加工。"
	show()
	game._sync_camera_input()
	refresh()

func dismiss():
	hide()
	game._sync_camera_input()

func _gui_input(event):
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		dismiss()
		accept_event()

func choose(id):
	if production.status(zone_id).recipe == id:
		refresh()
		return
	var result = production.set_recipe(zone_id,id)
	note.text = "配方已切換，鼠鼠會自動供料。" if result.ok else "鼠鼠已接單，請等這批完成後再切換。"
	refresh()

func toggle_supply():
	production.set_enabled(zone_id,not production.status(zone_id).enabled)
	note.text = "暫停只會停止新訂單，已接單的鼠鼠會完成這批。"
	refresh()

func _process(delta):
	if not visible:return
	elapsed += delta
	if elapsed >= 0.2:
		elapsed = 0
		refresh()

func refresh():
	var zone = game.colony_simulation.get_zone_system().get_zone(zone_id)
	if zone == null or zone.zone_type != Zone.Type.PRODUCTION:
		dismiss()
		return
	var st = production.status(zone_id)
	var items = game.colony_simulation.get_item_system()
	heading.text = "工坊  %02d    /    生產管理" % zone_id
	for id in buttons:
		var recipe = production.RECIPES[id]
		var selected = id == st.recipe
		var b = buttons[id]
		b.set_pressed_no_signal(selected)
		b.text = ("使用中   " if selected else "選用   ") + "%d %s  →  %d %s     %d 秒" % [recipe.count,ResourceVisuals.title(recipe.input,"zh"),recipe.yield,ResourceVisuals.title(recipe.output,"zh"),recipe.seconds]
		b.add_theme_color_override("font_pressed_color",Color("ffd38b"))
	meter.value = st.fraction*100
	status.text = game._development_view._status_text(st)
	if st.reason=="SETTING_UP":
		status.text = "佈置中，尚欠 %d 建材" % maxi(0,zone.setup_material_required-zone.setup_material_delivered)
	if game._paused:status.text += "  ·  遊戲暫停"
	details.text = "本批加工  %.1f / %.1f 秒    ·    %s庫存 %d" % [st.progress,st.seconds,ResourceVisuals.title(st.input,"zh"),items.get_total_count(st.input)]
	if st.reason == "INPUT_UNREACHABLE":details.text += "\n可送達的原料尚欠 %d 份。" % st.missing
	supply.text = "暫停供料" if st.enabled else "繼續供料"
