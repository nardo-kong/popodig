extends RefCounted

# Only consider a small, reversible proposal near a stranded worker.
# The ordinary planner validates it again before issuing any orders.
func suggest(game, plan, trapped: Array) -> Array:
	var w=game.world_grid
	var paths=game.path_service
	var fog=game.world_view.get_node("FogOfWar")
	var piles=game.colony_simulation.get_item_system().get_piles()
	var checked=[]
	for start in trapped:
		var stock=0
		var field=paths.build_distance_field(start)
		for pile in piles:
			if pile.item_type=="SOIL" and field[w.cell_to_index(pile.cell)]>=0:
				stock+=pile.available_count()
		if stock<1:continue
		var bases=[]
		for dx in [0,-1,1,-2,2,-3,3]:
			for dy in [0,1,-1]:
				var p=start+Vector2i(dx,dy)
				if not w.is_in_bounds(p) or field[w.cell_to_index(p)]<0:continue
				if not w.is_solid(p+Vector2i.DOWN) or not _clear(game,fog,p):continue
				bases.append(p)
		for count in range(1,mini(3,stock)+1):
			for base in bases:
				var cells=[base]
				for i in range(1,count):
					var upper=base+Vector2i.UP*i
					if not _clear(game,fog,upper):break
					cells.append(upper)
				var choices=[]
				if cells.size()==count:choices.append(cells)
				if count>1 and cells.size()>=count-1:
					for other in bases:
						if other!=base:choices.append(cells.slice(0,count-1)+[other])
				for choice in choices:
					if checked.has(choice):continue
					if checked.size()>=36:return []
					checked.append(choice)
					var steps=[]
					for p in choice:steps.append(plan.line("SOIL",[p]))
					plan.describe(steps)
					if plan.error.is_empty() and plan.warning.is_empty():return steps
	return []

func _clear(game,fog,p):
	var w=game.world_grid
	if not w.is_traversable(p) or fog.distance_to_frontier(p)>1 or w.get_water_units(p)>0:return false
	if game.seal_system.has_request(p) or game.seal_system.blocks_backfill(p):return false
	if w.is_protected(p) or w.transit.has(p) or w.has_platform(p):return false
	if game.colony_simulation.get_stability_system().posts.has(p):return false
	var items=game.colony_simulation.get_item_system()
	for id in items.get_pile_ids_at(p):
		if items.get_pile(id).item_type!="SOIL":return false
	return true
