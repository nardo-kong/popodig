class_name WorldHoverInfo
extends RefCounted

var _world
var _registry
var _items
var _fog
var _discoveries
var _zones
var _signals
var _roots


func configure(world, registry, items, fog, discoveries, zones, signals, roots = null) -> void:
	_world = world
	_registry = registry
	_items = items
	_fog = fog
	_discoveries = discoveries
	_zones = zones
	_signals = signals
	_roots = roots


func inspect(cell: Vector2i, locale: String = "zh") -> Dictionary:
	var zh := locale.begins_with("zh")
	if not _world.is_in_bounds(cell):
		return {}
	# Never inspect authoritative objects behind fully dark terrain. Even
	# material names / pile counts would spoil a buried cavity or feature.
	if _fog.distance_to_frontier(cell) > 3:
		return _entry("unknown", "尚未探索" if zh else "Unexplored", "這裡還看不清楚。" if zh else "You cannot see what is here yet.", "從已挖開的邊緣逐步探索。" if zh else "Explore outwards from an open passage.")
	var rows: Array[Dictionary] = []
	if _fog.distance_to_frontier(cell) <= 1:
		for pile_id: int in _items.get_pile_ids_at(cell):
			var pile = _items.get_pile(pile_id)
			if pile != null and pile.count > 0:
				rows.append({"icon": pile.item_type, "name": ResourceVisuals.title(pile.item_type, locale), "count": pile.count, "purpose": ResourceVisuals.purpose(pile.item_type, locale)})
	if not rows.is_empty():
		var result := _entry("resource", ("地上的物資" if zh else "Supplies on the ground"), "\n".join(rows.map(func(row: Dictionary) -> String: return "%s × %d\n%s" % [row.name, row.count, row.purpose])), "食物會自動取用；按 3 在乾燥空地劃倉儲，鼠鼠會搬進去。" if zh else "Mice eat automatically. Press 3 and mark a dry open store to gather supplies.", str(rows[0].icon))
		result["title"] = "%s × %d" % [rows[0].name, rows[0].count] if rows.size() == 1 else result.title
		result["body"] = str(rows[0].purpose) if rows.size() == 1 else result.body
		result["items"] = rows
		if rows.size() == 1:
			var actions := {
				"SOIL": ["按 8 從地面向上回填。每格消耗 1 份泥土。", "Press 8 to fill upwards from ground. Each tile uses 1 soil."],
				"FOOD": ["不用逐隻餵食。按 3，在乾燥空地劃倉儲，鼠鼠會自動搬運。", "No individual feeding is needed. Press 3 to mark a dry open store; mice will gather the food."],
				"GENERAL_MATERIAL": ["按 2／3／7 在空地劃區，鼠鼠會用建材自動佈置。", "Use 2 / 3 / 7 to mark a zone on open ground. Mice bring materials to set it up."],
				"STONE": ["按 7 建工坊，選「石材 → 建材」。", "Make a workshop (7), then choose Stone → materials."],
				"ORE": ["在工坊選「礦石 → 金屬」，鼠鼠會自主供料加工。", "Choose Ore → metal in a workshop. Mice supply and craft automatically."],
				"METAL": ["備齊可到達的材料，在家園面板升級鼠群工具。", "Gather the reachable costs, then upgrade colony tools in the home panel."],
			}
			var words: Array = actions.get(str(rows[0].icon), [result.action, result.action])
			result["action"] = str(words[0 if zh else 1])
		return result
	var feature = _registry.get_feature(_world.get_feature_id(cell))
	if feature != null and feature.type_id == "root_cluster" and not feature.hidden:
		var reserve := int(feature.metadata.get("food_reserve_units", 0))
		var edible: bool = bool(feature.metadata.get("food_opportunity", reserve > 0))
		if not edible:
			return _entry("root", "樹根｜天然結構" if zh else "Tree roots · natural structure", "這片根系沒有可採集的食物。" if zh else "These roots do not offer gatherable food.", "可沿根系周圍探索，尋找其他食物來源。" if zh else "Explore around the roots for other food sources.", "ROOT")
		var limit := RootFeatureSystem.worker_limit(feature)
		var total := reserve + int(feature.metadata.get("food_produced_total", 0))
		var workers := 0 if _roots == null else int(_roots.worker_count(feature.id))
		var size_word: String = (["小型", "中型", "大型"] if zh else ["Small", "Medium", "Large"])[limit - 1]
		var title := ("%s食用樹根" if zh else "%s edible roots") % size_word
		if reserve <= 0:
			return _entry("root", title, "這片根系的食物已採完，仍可承托地面。" if zh else "Depleted roots still support the ground.", "可以改建覓食位，另找有食物的根系。" if zh else "Repurpose the forage spot and find fresh roots.", "ROOT")
		var body := ("食物 %d／%d　採集鼠鼠 %d／%d" if zh else "Food %d/%d · Gathering %d/%d") % [reserve, total, workers, limit]
		var action := "按 4，緊貼樹根劃 1×2 格乾燥空間，腳下要有承托。一個採集位即可。" if zh else "Press 4. Mark one dry 1×2 space touching roots, with a floor below. One spot is enough."
		return _entry("root", title, body, action, "ROOT")
	if feature != null and feature.type_id == "discovery" and not bool(feature.metadata.get("claimed", false)) and _discoveries.signal_band(cell) > 0:
		var definition: Dictionary = DiscoverySystem.definition_for(str(feature.metadata.get("definition_id", "")))
		var kind := str(definition.get("kind", ""))
		var titles := {"food": ["小芽｜食物線索", "Sprout · food clue"], "material": ["細纖維｜建材線索", "Fibres · building-material clue"], "stone": ["灰色石紋｜石材線索", "Grey stone · raw-stone clue"], "ore": ["銅色微光｜礦石線索", "Copper glint · ore clue"], "collectible": ["閃光｜收藏線索", "Glimmer · keepsake clue"]}
		var words: Array = titles.get(kind, ["土壁線索", "Clue in the wall"])
		var result := _entry("clue", str(words[0 if zh else 1]), "這是土裡的線索，還不是地上的物資。挖近後才會知道藏著什麼。" if zh else "This is a clue in the soil, not a supply pile. Dig closer to discover what it holds.", "選挖掘（1），左鍵拖曳相連的土格，讓鼠鼠挖過去。" if zh else "Select Dig (1) and drag connected soil cells to send mice towards it.")
		result["glyph"] = kind
		return result
	if _signals != null and _world.is_solid(cell) and _world.get_root_signal(cell) > 0:
		return _entry("root_clue", "細根鬚｜樹根線索" if zh else "Root threads · roots nearby", "土壁的分岔細線提示附近可能有根系；還未看見完整樹根。" if zh else "Branching threads suggest roots nearby; the full roots have not been exposed.", "沿根鬚探索；找到樹根後，再在旁邊設覓食區。" if zh else "Follow the threads, then place a forage zone beside exposed roots.")
	if _world.is_traversable(cell):
		var zone = _zones.get_zone_at(cell)
		if zone != null:
			var names := {Zone.Type.SLEEPING: ["睡眠區", "Sleeping area"], Zone.Type.STORAGE: ["倉儲區", "Storage"], Zone.Type.FOOD_FORAGE: ["覓食區", "Forage zone"], Zone.Type.PRODUCTION: ["工坊", "Workshop"]}
			var words: Array = names.get(zone.zone_type, ["已劃定區域", "Designated zone"])
			var body := "鼠鼠會自動佈置和使用這片區域。" if zh else "Mice set up and use this zone automatically."
			if zone.zone_type == Zone.Type.FOOD_FORAGE:
				body = "每隻鼠鼠採集 8 秒獲得 1 份食物，另需搬運時間。" if zh else "Each mouse gathers 1 food in 8 seconds, plus hauling time."
				if zone.is_unit and _roots != null and _roots.harvest_root_at(zone.identity_anchor) < 0:
					body = "此處已無法採集。請檢查根系儲量、承托和積水。" if zh else "Unavailable. Check the roots, floor and water."
			return _entry("zone", str(words[0 if zh else 1]), body, "可用右鍵清除區域，重新安排位置。" if zh else "Use right-click to erase the zone and change the layout.")
		return _entry("space", "已挖開的空間" if zh else "Open space", "這裡可以規劃生活與工作區。" if zh else "Plan living and working areas here.", "2 睡眠 · 3 倉儲 · 4 覓食 · 7 工坊" if zh else "2 Sleep · 3 Store · 4 Forage · 7 Workshop")
	var mat: int = _world.get_material(cell)
	if feature != null and feature.hidden and feature.type_id in ["root_cluster", "water_reservoir"]:
		mat = [1,2,4,4][clampi(_world.get_stratum_id(cell),0,3)]
	var names := ["地表外", "泥土", "濕黏土", "鬆土", "岩石", "基岩", "根土"] if zh else ["Exterior", "Soil", "Damp clay", "Loose soil", "Rock", "Bedrock", "Root soil"]
	var terrain_title: String = names[mat]
	if mat == 2 and _world.get_stratum_id(cell)>=2:terrain_title="深層黏土" if zh else "Deep clay"
	return _entry("ground", terrain_title, "未挖開的地層" if zh else "Solid terrain", "按 1 查看挖掘條件。" if zh else "Press 1 to inspect.", "STONE" if mat in [4,5] else "SOIL")


func _entry(kind: String, title: String, body: String, action: String, icon: String = "") -> Dictionary:
	return {"kind": kind, "title": title, "body": body, "action": action, "icon": icon}
