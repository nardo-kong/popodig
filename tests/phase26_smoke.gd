extends SceneTree

func _initialize():
	check_dispatch()
	check_roofs()
	var failures := 0
	var passed := 0
	for suite in ["unit/test_stability_system", "integration/test_stability_colony_flow"]:
		for result in load("res://tests/"+suite+".gd").new().run():
			if not result.passed:
				print("FAIL ",result)
				failures += 1
			else: passed += 1
	print("STABILITY ",passed," passed, ",failures," failed")
	quit(failures)

func fixture():
	var w=WorldGrid.new(32,12,4)
	for y in 12:
		for x in 32:
			w.initialize_cell(Vector2i(x,y),CellData.TerrainMaterial.SOFT_SOIL,y==5 and x>=2 and x<=19)
	w.metadata.start_cell=Vector2i(2,5)
	var cfg={"initial_mouse_count":2,"stability":{"span_moderate":24}}
	var path=GridPathService.new()
	path.configure(w,cfg)
	var dig=DigSystem.new()
	dig.configure(w,path,cfg)
	var sim=ColonySimulation.new()
	sim.configure(w,path,dig,cfg)
	return sim

func check_dispatch():
	for reverse in [false,true]:
		var sim=fixture()
		var a=sim.get_mice()[int(reverse)]
		var b=sim.get_mice()[1-int(reverse)]
		a.current_cell=Vector2i(19,5)
		b.current_cell=Vector2i(2,5)
		assert(sim._dig_system.designate_path([Vector2i(20,5),Vector2i(21,5)]).ok)
		sim.fixed_tick(.05)
		assert(a._current_dig_job!=null and b._current_dig_job==null)
		for i in 200:
			sim.fixed_tick(.05)
			assert(b._current_dig_job==null)
			if sim._world.is_traversable(Vector2i(21,5)): break
		assert(sim._world.is_traversable(Vector2i(21,5)))
	var s=fixture()
	var far=s.get_mice()[0]
	var close=s.get_mice()[1]
	assert(s._dig_system.designate_path([Vector2i(20,5)]).ok)
	far.accept_dig(s._dig_system.claim_next(far.mouse_id,far.current_cell))
	close.current_cell=Vector2i(19,5)
	s.fixed_tick(.05)
	assert(far._current_dig_job==null and close._current_dig_job!=null)
	s.fixed_tick(.05)
	assert(close._current_dig_job.completed_work>0)
	print("DISPATCH PASS")

func check_roofs():
	for dy in [0,-1,1]:
		var sim=fixture()
		var w=sim._world
		var st=sim.get_stability_system()
		st.configure(w,null,null,null)
		var cut=Vector2i(10,5+dy)
		if dy!=0:
			assert(st.preview([cut]).level==3 and w.is_solid(cut))
			w.set_excavated(cut,true)
		st.fixed_tick(.05)
		assert(st.spans[Vector2i(7,5)].cells.size()==18)
		assert(st.get_warning_level(Vector2i(7,5))==3)
		for i in 170:st.fixed_tick(.05)
		assert(w.is_rubble(Vector2i(10,6 if dy==1 else 5)))
		assert(w.is_traversable(Vector2i(5,5)) and w.is_traversable(Vector2i(17,5)))
	for material in ["GENERAL_MATERIAL","STONE","METAL"]:
		var sim=fixture()
		var st=sim.get_stability_system()
		var p=Vector2i(7,5)
		sim.add_item_pile(material,Vector2i(2,5),1)
		assert(st.request_reinforce(p,material).ok)
		for i in 200:sim.fixed_tick(.05)
		assert(st.posts.has(p+Vector2i.UP) and sim.get_item_system().get_total_count(material)==0)
		var data=st.to_save_data()
		assert(st.apply_save_data(data).ok and st.posts[p+Vector2i.UP].material==material)
		sim._world.set_excavated(p+Vector2i.DOWN,true)
		assert(st.posts.is_empty() and not sim._world.is_reinforced(p+Vector2i.UP))
	print("ROOF AND POSTS PASS")
