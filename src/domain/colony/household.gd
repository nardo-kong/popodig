extends RefCounted

const Discovery = preload("res://src/domain/features/discovery_system.gd")
const NAMES = ["栗子","小灰","豆乳","芝麻","松果","麥芽","花生","奶霜"]
const CHARACTERS = ["好奇 · 喜歡亮晶晶","慢熱 · 喜歡睡窩","活潑 · 愛打招呼","悠閒 · 愛梳毛"]
var data = {"time":0.0,"dig":0,"residents":{},"journal":[],"invitations":1,"alone":false,"visitor":false,
	"objects":[],"ages":{},"first_bed":-1,"garden":-1,"trapped":[],"seen":[],"garden_work":0.0}
var sim
var world
var paths
var registry
var home
var beds=[]
var entrance=Vector2i(-1,-1)
var delay=0.5
var idle={}
var roots=[]
var stock=0
var missing=""
var arrival_sound=false

func configure(colony,grid,path,features,saved):
	sim=colony
	world=grid
	paths=path
	registry=features
	home=world.metadata.start_cell
	data.merge(saved.duplicate(true),true)
	if saved.is_empty():
		for offset in [Vector2i(-3,3),Vector2i(-4,3),Vector2i(-2,3)]:
			if Discovery._can_place(world,home+offset):
				Discovery._add(registry,world,home+offset,"amber_drop","small")
				break
		add_crop(home+Vector2i(-8,6),"活根",5)
		add_crop(home+Vector2i(7,7),"潮菇",3)
		for f in registry.get_features("natural_cavity"):
			if not f.hidden:data.seen.append(f.id)
		record("arrival","找到一處避風的小洞，鋪好了第一個草窩。")
	for f in registry.get_features("root_cluster"):
		if f.metadata.get("food_opportunity",false):roots.append(f)
	for m in sim.get_mice():identify(m)
	for item in data.objects:
		var m=sim.get_mouse(item.carrier)
		if m!=null and not item.placed:m.set_meta("keepsake",true)
	sim.get_discovery_system().discovered.connect(found)
	sim._dig_system.cell_excavated.connect(excavated)
	refresh()

func add_crop(p,kind,count):
	if not Discovery._can_place(world,p):return
	var f=GeneratedFeature.new("root_cluster",p,[p])
	f.metadata={"food_opportunity":true,"food_reserve_units":count,"food_produced_total":0,"initial_food_yield":0,
		"forage_interval_seconds":7.0,"food_depleted":false,"lifecycle_state":"SIGNAL","reveal_count":0,"crop":kind,"growth":0.0}
	world.set_feature_id(p,registry.add_feature(f))
	world.set_material(p,CellData.TerrainMaterial.ROOT_SOIL)
	for q in world.get_cardinal_neighbors(p):
		if world.is_traversable(q):
			sim.get_root_feature_system().reveal_feature(f.id,q)
			break

func record(key,text):
	for e in data.journal:
		if e.key==key:return
	data.journal.append({"key":key,"time":int(data.time),"text":text})

func identify(m):
	var i=data.residents.size()
	if not data.residents.has(m.mouse_id):
		data.residents[m.mouse_id]={"name":NAMES[i%NAMES.size()],"trait":i%4,"joined":data.time}
	m.set_meta("resident",true)
	m.set_meta("gesture","")
	m.set_meta("keepsake",false)

func found(event):
	if not Discovery.COLLECTIBLES.has(event.definition_id):return
	var p=paths.landing(event.cell,true)
	data.objects.append({"id":event.definition_id,"at":world.cell_to_index(p),"carrier":"","placed":false})
	record("first_find","在泥裏看見了"+Discovery.COLLECTION_TITLES[event.definition_id].zh+"。")

func excavated(_p):
	data.dig+=1
	for f in registry.get_features("natural_cavity"):
		if not f.hidden and not data.seen.has(f.id):
			data.seen.append(f.id)
			if f.cells.size()>=8:record("cave","挖通了第一座大洞穴，裏面足足有 %d 格。"%f.cells.size())

func usable(p):
	return world.is_traversable(p) and world.has_floor(p) and world.get_water_units(p)==0 and not sim.get_stability_system().is_job_blocked(p) and not sim.get_stability_system().impact_cells.has(p)

func refresh():
	beds=[]
	var mice=sim.get_mice()
	var start=mice[0].current_cell
	for z in sim.get_zone_system().get_zones_by_type(Zone.Type.SLEEPING,true):
		if z.setup_state==Zone.SetupState.SET_UP and usable(z.identity_anchor) and not paths.find_path(start,z.identity_anchor).is_empty():
			beds.append(z)
			if not data.ages.has(str(z.zone_id)):data.ages[str(z.zone_id)]=data.time
	if not beds.is_empty():
		var bed=beds[0].zone_id
		if data.first_bed<0:data.first_bed=bed
		if data.first_bed!=bed and sim.get_zone_system().get_zone(int(data.first_bed))==null:record("moving","告別最初的小窩，在新的地方安頓下來。")
		if beds.size()>1:record("bed","親手為同伴多鋪了一個窩。")
	stock=sim.get_item_system().reachable_available_count("FOOD",start)
	entrance=Vector2i(-1,-1)
	for dx in [4,3,2,1,0,-1,-2]:
		var p=home+Vector2i(dx,2)
		if usable(p) and not paths.find_path(p,start).is_empty():
			entrance=p
			break
	missing=""
	if beds.size()<=mice.size():missing="按 2 在平地直拖兩格，建一個可達的空窩"
	elif stock<2:missing="備好兩份可達的食物"
	elif entrance.x<0:missing="先接通入口與小窩"
	if not data.visitor and not data.alone and data.invitations>0 and data.dig>=2 and (data.time>=180 or beds.size()>mice.size()):
		data.visitor=true
		arrival_sound=true
		record("visitor","洞口傳來沙沙聲，有隻小鼠在探頭。")
	var stuck=[]
	for m in mice:
		if sim._dig_system.rescue_origins.has(m.current_cell):stuck.append(m.mouse_id)
		elif data.trapped.has(m.mouse_id) and not paths.find_path(m.current_cell,paths.landing(home,true)).is_empty():
			record("rescue","接通歸途，"+data.residents[m.mouse_id].name+"終於能回家了。")
	data.trapped=stuck

func invite():
	refresh()
	if not data.visitor or not missing.is_empty():return false
	var m=sim.add_mouse("mouse_%d"%(sim.get_mice().size()+1),entrance)
	if m==null:return false
	identify(m)
	data.invitations-=1
	data.visitor=false
	record("join"+m.mouse_id,data.residents[m.mouse_id].name+"搬進來了。今晚多了一個小鼻鼾。")
	m._start_travel(beds.back().identity_anchor,"SOCIAL")
	refresh()
	return true

func garden_reason():
	if data.garden>=0:return "種植箱已安置"
	if sim.get_capabilities().level<1:return "升級加固工具後可種植"
	if not sim.get_zone_system().get_zones_by_type(Zone.Type.STORAGE,true).any(func(z):return z.setup_state==Zone.SetupState.SET_UP and usable(z.identity_anchor) and not paths.find_path(sim.get_mice()[0].current_cell,z.identity_anchor).is_empty()):return "需要可達的倉庫"
	return ""

func plant():
	if not garden_reason().is_empty():return garden_reason()
	for z in sim.get_zone_system().get_zones_by_type(Zone.Type.STORAGE,true):
		var p=z.identity_anchor
		if z.setup_state!=Zone.SetupState.SET_UP or not usable(p) or paths.find_path(sim.get_mice()[0].current_cell,p).is_empty():continue
		if not sim.get_item_system().consume_reachable_bundle({"FOOD":2,"GENERAL_MATERIAL":2},p).ok:return "材料不足或運不到倉庫"
		data.garden=z.zone_id
		record("garden","在倉庫旁種下第一批穀苗。")
		return "已播種"
	return "找不到空間"

func grow(dt):
	for f in roots:
		var kind=f.metadata.get("crop","")
		if kind=="" or f.hidden or not world.is_solid(f.anchor):continue
		if kind=="潮菇" and not world.get_cardinal_neighbors(f.anchor).any(func(p):return world.get_water_units(p)>0):continue
		if f.metadata.food_reserve_units>=(5 if kind=="活根" else 3):continue
		f.metadata.growth+=dt
		if f.metadata.growth>=(55 if kind=="活根" else 32):
			f.metadata.growth=0.0
			f.metadata.food_reserve_units+=1
			f.metadata.food_depleted=false
	if data.garden<0:return
	var z=sim.get_zone_system().get_zone(int(data.garden))
	if z==null:
		data.garden=-1
		data.garden_work=0.0
	elif z.valid and usable(z.identity_anchor) and sim.get_item_system().get_count_at(z.identity_anchor)<8:
		data.garden_work+=dt
		if data.garden_work>=40 and sim.add_item_pile("FOOD",z.identity_anchor,1)>=0:data.garden_work=0.0

func advance(dt):
	data.time+=dt
	delay-=dt
	var due=delay<=0.00001
	if due:
		delay+=.5
		refresh()
		grow(.5)
	for m in sim.get_mice():
		if m.state==MouseAgent.State.EATING:m.set_meta("ate_until",data.time+1.2)
		m.set_meta("nibble",data.time<m.get_meta("ate_until",-1.0) and m.state==MouseAgent.State.IDLE)
		if m._action_kind=="SOCIAL" and (sim._dig_system.get_designated_count()>0 or sim.get_job_system().get_pending_count()>0 or stock<=1):
			m._reset_action()
		if m.state!=MouseAgent.State.IDLE:
			idle[m.mouse_id]=0.0
			m.set_meta("gesture","")
		else:idle[m.mouse_id]=idle.get(m.mouse_id,0.0)+dt
	if not due:return
	if sim._dig_system.get_designated_count()>0 or sim.get_job_system().get_pending_count()>0 or stock<=1:
		for obj in data.objects:
			var carrier=sim.get_mouse(obj.carrier)
			if carrier!=null:
				obj.at=world.cell_to_index(carrier.current_cell)
				carrier.set_meta("keepsake",false)
				obj.carrier=""
		return
	for item in data.objects:
		if not item.placed:transport(item)
	var residents=sim.get_mice()
	for i in residents.size():
		var m=residents[i]
		if m.state!=MouseAgent.State.IDLE or idle[m.mouse_id]<1 or beds.is_empty() or m.danger_state or m.get_meta("keepsake",false):continue
		var personality=int(data.residents[m.mouse_id].trait)
		var phase=int(data.time+personality*3)%18
		var nest=beds[i% beds.size()].identity_anchor
		var friend=residents.any(func(other):return other!=m and other.current_cell.distance_squared_to(m.current_cell)<=4)
		m.set_meta("gesture","life1" if friend and phase<(6 if personality==2 else 4) else "life0" if phase<(10 if personality==3 else 7) else "mice3" if phase<10 and m.current_cell==nest and data.objects.any(func(o):return o.placed and o.id=="amber_drop") else "")
		if phase==(7 if personality==1 else 10) and m.current_cell!=nest:m._start_travel(nest,"SOCIAL")
		if phase==16 and m.current_cell==nest and (personality!=1 or int(data.time/18)%2==0):
			var target=nest+Vector2i(2 if i%2==0 else -2,0)
			if usable(target) and not residents.any(func(other):return other!=m and other.current_cell==target) and not beds.any(func(z):return z.identity_anchor==target):m._start_travel(target,"SOCIAL")

func transport(item):
	var p=world.index_to_cell(int(item.at))
	var m=sim.get_mouse(item.carrier)
	if m!=null:
		m.set_meta("keepsake",true)
		item.at=world.cell_to_index(m.current_cell)
		if m.danger_state or m._action_kind not in ["SOCIAL","NONE"] or beds.is_empty():
			m.set_meta("keepsake",false)
			item.carrier=""
		elif m.current_cell==beds[0].identity_anchor:
			item.placed=true
			item.carrier=""
			m.set_meta("keepsake",false)
			record("display"+item.id,"把"+Discovery.COLLECTION_TITLES[item.id].zh+"放在窩旁。")
		elif m.state==MouseAgent.State.IDLE:
			if not m._start_travel(beds[0].identity_anchor,"SOCIAL"):
				m.set_meta("keepsake",false)
				item.carrier=""
		return
	if beds.is_empty():return
	item.carrier=""
	var best=null
	var distance=INF
	for candidate in sim.get_mice():
		if candidate.state!=MouseAgent.State.IDLE or candidate.danger_state or candidate.get_meta("keepsake",false):continue
		var route=paths.find_path(candidate.current_cell,p)
		if not route.is_empty() and route.size()<distance:
			best=candidate
			distance=route.size()
	if best==null:return
	if best.current_cell!=p:best._start_travel(p,"SOCIAL")
	elif best._start_travel(beds[0].identity_anchor,"SOCIAL"):
		item.carrier=best.mouse_id
		best.set_meta("keepsake",true)
