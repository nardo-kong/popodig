extends RefCounted

const Names = {"DIG":"挖掘","SOIL":"泥階","PLATFORM":"平台","LADDER":"木梯","LIFT":"升降機","0":"睡窩","1":"倉儲","2":"覓食","3":"工坊"}
const Costs = {"SOIL":"SOIL","PLATFORM":"GENERAL_MATERIAL","LADDER":"GENERAL_MATERIAL","LIFT":"METAL"}
var game
var draft=[]
var queue=[]
var warning=""
var costs={}
var error=""
var route=[]
var blocked=""

func line(kind, cells):
	return {"kind":kind,"cells":cells.duplicate()}

func _worker_reaches(path, origins, cell):
	for start in origins:
		if path.is_reachable(start,cell):return true
	return false

func describe(steps):
	costs={}
	error=""
	warning=""
	if steps.is_empty():return
	var w=game.world_grid.forecast_copy()
	var path=GridPathService.new()
	path.configure(w,{"pathfinding":{"grounded_movement":true}})
	var origin=w.metadata.start_cell
	var origins=game.colony_simulation.get_mice().map(func(m):return m.current_cell)
	var used={}
	var units=game.colony_simulation.get_zone_system()
	var impact=[]
	var anchored=[]
	for entry in steps:
		var k=entry.kind
		var cells=entry.cells
		if cells.is_empty():
			error="請先選格"
			return
		if k.is_valid_int():
			var type=int(k)
			var width=2 if type==3 else 1
			var selected={}
			var anchors=[]
			for p in cells:selected[p]=true
			for p in cells:
				var valid=true
				for dx in width:
					var foot=p+Vector2i(dx,0)
					for space in [foot,foot+Vector2i.UP]:
						if not selected.has(space) or used.has(space) or not w.is_traversable(space) or w.get_zone_id(space)>=0 or units._is_unit_head(space) or w.transit.has(space):valid=false
					if not w.has_floor(foot) or path.find_path(origin,foot).is_empty():valid=false
				if type==2 and game.root_feature_system.harvest_root_at(p)<0:valid=false
				if valid:
					anchors.append(p)
					for dx in width:
						var foot=p+Vector2i(dx,0)
						anchored.append(foot)
						used[foot]=true
						used[foot+Vector2i.UP]=true
			if anchors.is_empty():
				error=Names[k]+"需要可達、有地面且淨高兩格的位置"
				return
			entry.anchors=anchors
			costs.GENERAL_MATERIAL=costs.get("GENERAL_MATERIAL",0)+anchors.size()*units.UNIT_COST[type]
			continue
		if k=="LIFT" and game.colony_simulation.get_capabilities().level<1:
			error="升降機需先升級加固工具，每格另需 1 金屬"
			return
		var planned={}
		for p in cells:planned[p]=true
		for p in cells:
			if used.has(p) or game.seal_system.has_request(p):
				error="施工位置重疊"
				return
			if k=="DIG":
				if game.dig_system._validate_excavatable(p)!="OK" or w.get_dig_state(p)!=0:
					error="有地格不能挖掘或已標記"
					return
				var ok=false
				for pos in w.get_cardinal_neighbors(p)+[p+Vector2i(0,2)]:
					if pos.y==p.y+2 and not w.is_traversable(p+Vector2i.DOWN):continue
					if _worker_reaches(path,origins,pos):ok=true;break
				if not ok:
					error="無可達工作位，請先規劃梯子或平台"
					return
				impact.append(p)
				w.set_excavated(p,true)
			else:
				if not w.is_traversable(p) or w.is_protected(p) or w.has_platform(p) or w.transit.has(p):
					error="施工需要空格"
					return
				var buildable=false
				var sites=w.get_cardinal_neighbors(p)
				if k=="SOIL":sites.sort_custom(func(a,b):return w.has_floor(a) and not w.has_floor(b))
				for near in sites+[p]:
					if near==p and k=="SOIL":continue
					if not _worker_reaches(path,origins,near):continue
					if k=="SOIL" and origins.has(p):
						if not path.is_reachable(p,near):continue
						for i in origins.size():
							if origins[i]==p:origins[i]=near
					buildable=true
					break
				if not buildable:
					error="鼠鼠碰不到這格，請從牠身旁或可站穩的井口開始"
					return
				if k=="SOIL":
					if game.seal_system.blocks_backfill(p) or not w.backfill(p):
						error="泥階須從穩固地面逐層向上填"
						return
				elif k=="PLATFORM":
					if not w.platform_supported(p,planned):
						error="平台缺支撐，請縮短跨度"
						return
					w.build_platform(p)
				else:
					w.set_transit(p,k)
				var resource=Costs[k]
				costs[resource]=costs.get(resource,0)+1
				used[p]=true
	for foot in anchored:
		if not w.has_floor(foot) or path.find_path(origin,foot).is_empty():
			error="後續施工會切斷房間通路或承托"
			return
	if game.colony_simulation.removal_impact(impact).danger:warning="可能損毀設施或中斷路線"
	for start in origins:
		if path.find_path(start,path.landing(origin,true)).is_empty():
			warning="有鼠鼠可能無法回家"

func preview(p):
	route=[]
	warning=""
	if not game.dig_system.inspect_designation(p).ok:return
	var paths=game.path_service
	var best=[]
	for m in game.colony_simulation.get_mice():
		for pos in game.dig_system.work_sites(p):
			var r=paths.find_path(m.current_cell,pos)
			if not r.is_empty() and (best.is_empty() or r.size()<best.size()):best=r
	if best.is_empty():
		warning="需先完成前段挖掘"
		return
	route=best
	var w=game.world_grid.forecast_copy()
	w.set_excavated(p,true)
	var paths_after=GridPathService.new()
	paths_after.configure(w,{"pathfinding":{"grounded_movement":true}})
	var home=paths_after.landing(w.metadata.start_cell,true)
	if paths_after.find_path(best.back(),home).is_empty():warning="挖後可能無法返回，先建梯子"
	if game.colony_simulation.removal_impact([p]).danger:warning="可能失去承托或中斷路線"

func commit():
	describe(draft)
	if not error.is_empty() or draft.is_empty():return false
	queue.append_array(draft)
	draft=[]
	dispatch()
	return true

func dispatch():
	blocked=""
	while not queue.is_empty():
		var entry=queue[0]
		var k=entry.kind
		if k=="DIG":
			for p in entry.cells:
				if game.world_grid.is_traversable(p):continue
				if game.world_grid.get_dig_state(p)==0 and not game.dig_system.designate_path([p]).ok:blocked="挖掘通路中斷"
				return
		elif k.is_valid_int():
			var units=game.colony_simulation.get_zone_system()
			var result=units.confirm_units(int(k),entry.cells,entry.anchors,game.root_feature_system)
			if not result.ok:
				blocked="房間位置已變，請重畫"
				return
		else:
			var pending=[]
			for p in entry.cells:
				if game.seal_system.has_request(p):return
				if k=="SOIL" and game.world_grid.is_backfill(p):continue
				if k=="PLATFORM" and game.world_grid.has_platform(p):continue
				if game.world_grid.transit.get(p)==k:continue
				pending.append(p)
			if not pending.is_empty():
				if not game.seal_system.request_build(k,pending).ok:blocked="施工位置已變"
				return
		queue.pop_front()

func save_queue():
	var result=[]
	for e in queue:
		result.append([e.kind,e.cells.map(game.world_grid.cell_to_index),e.get("anchors",[]).map(game.world_grid.cell_to_index)])
	return result

func load_queue(data):
	if not data is Array:return
	for row in data:
		if not row is Array or row.size()!=3 or not Names.has(row[0]):continue
		var e={"kind":row[0],"cells":[],"anchors":[]}
		for i in [1,2]:
			if not row[i] is Array:return
			for index in row[i]:
				if typeof(index) not in [TYPE_FLOAT,TYPE_INT] or index<0 or index>=game.world_grid.width*game.world_grid.height:return
				e["cells" if i==1 else "anchors"].append(game.world_grid.index_to_cell(int(index)))
		queue.append(e)
