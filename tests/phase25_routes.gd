extends SceneTree
func _initialize():call_deferred("run")
func run():
	var a=Vector2i(3,10)
	for n in [1,2,3,6]:
		var w=WorldGrid.new(16,16)
		w.metadata.start_cell=a
		for x in 16:
			for y in 16:w.initialize_cell(Vector2i(x,y),1,y<=10 and (x<4 or y<=10-n))
		var p=GridPathService.new()
		p.configure(w,{"pathfinding":{"grounded_movement":true}})
		var b=Vector2i(5,10-n)
		assert(p.find_path(a,b).is_empty()==(n>2))
		assert(p.speed_factor(a,a+Vector2i.UP,false)==(1.0 if n==1 else 0.72))
		if n>2:
			for i in n+1:assert(w.set_transit(a+Vector2i.UP*i,"LADDER"))
			assert(not p.find_path(a,b).is_empty())
			var copy=WorldGrid.new(16,16)
			assert(copy.apply_save_data(w.to_save_data()).ok and copy.transit==w.transit)
		assert(p.speed_factor(a,a+Vector2i.RIGHT,true)<1.0)
	for n in [1,2,3]:
		var w=WorldGrid.new(16,16)
		w.metadata.start_cell=a
		for x in 16:
			for y in 16:w.initialize_cell(Vector2i(x,y),1,y<=10 and y>10-n)
		var p=GridPathService.new()
		p.configure(w,{"pathfinding":{"grounded_movement":true}})
		var dig=DigSystem.new()
		dig.configure(w,p)
		var target=a+Vector2i.UP*n
		assert(dig.inspect_designation(target).ok==(n<=2))
		if n<=2:
			assert(dig.designate_path([target]).ok)
			var job=dig.claim_next("test",a)
			assert(job!=null and job.work_cell==a)
			assert(dig.advance_job("test",job.job_id,100).completed)
	print("REACH PASS")
	var s=load("res://scenes/app/game_app.tscn").instantiate()
	root.add_child(s)
	await process_frame
	s.set_process(false)
	var h=s.world_grid.metadata.start_cell
	var plan=s.planner.plan
	var foot=h+Vector2i(1,2)
	var wall=h+Vector2i(-6,0)
	s.planner.toggle()
	plan.draft=[plan.line("DIG",[wall]),plan.line("LADDER",[foot,foot+Vector2i.UP]),plan.line("0",[foot+Vector2i.RIGHT,foot+Vector2i(1,-1)])]
	plan.describe(plan.draft)
	print("PLAN ",plan.error," ",plan.costs)
	assert(not s.world_grid.is_traversable(wall) and s._paused and s.dig_system.get_designated_count()==0 and plan.costs.GENERAL_MATERIAL==3)
	s.planner.confirm()
	print("POST ",s._paused,plan.queue,plan.error,plan.blocked,s.world_grid.is_traversable(wall),s.dig_system.get_designated_count())
	assert(not s._paused and s.dig_system.get_designated_count()==1)
	var saved=plan.save_queue()
	plan.queue=[]
	plan.load_queue(saved)
	for i in 700:
		s.colony_simulation.fixed_tick(.05)
		if i%5==0:plan.dispatch()
	print("QUEUE ",plan.queue," ",plan.blocked," BUILT ",s.world_grid.transit)
	assert(plan.queue.is_empty() and s.world_grid.transit.size()==2)
	assert(s.colony_simulation.get_zone_system().get_zone_at(foot+Vector2i.RIGHT)!=null)
	print("PLAN PASS")
	var lift=h+Vector2i(-2,2)
	s.colony_simulation.add_item_pile("METAL",h+Vector2i(-1,2),1)
	s.planner.select("LIFT")
	var click=InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_LEFT
	click.position=s.world_view.get_global_transform_with_canvas()*(Vector2(lift)*16+Vector2(8,8))
	for level in [0,1]:
		s.colony_simulation.get_capabilities().level=level
		click.pressed=true
		assert(s.planner.handle(click))
		click.pressed=false
		assert(s.planner.handle(click))
		assert(s.seal_system.has_request(lift)==(level==1))
		if level==0:assert("加固工具" in s.planner.report.text)
	for i in 350:s.colony_simulation.fixed_tick(.05)
	assert(s.world_grid.transit.get(lift)=="LIFT")
	assert(s.path_service.speed_factor(lift,lift+Vector2i.UP,true)>1)
	var deep=h+Vector2i(-3,6)
	# Close any natural side exits in the demo before simulating a fall.
	for y in range(3,7):
		for x in [-4,-3,-2]:
			s.world_grid.set_excavated(h+Vector2i(x,y),x==-3,true)
	s.world_grid.set_excavated(deep+Vector2i.DOWN,false,true)
	assert(s.path_service.find_path(foot,deep).is_empty())
	var trapped=s.colony_simulation.add_mouse("rescue",deep)
	assert(trapped!=null)
	s.colony_simulation.fixed_tick(.05)
	assert(s.dig_system.rescue_origins.has(deep))
	assert(s.dig_system.inspect_designation(deep+Vector2i.LEFT).ok)
	s.planner.select("LADDER")
	var top=h+Vector2i(-3,2)
	click.position=s.world_view.get_global_transform_with_canvas()*(Vector2(top)*16+Vector2(8,8))
	click.pressed=true
	assert(s.planner.handle(click))
	var drag=InputEventMouseMotion.new()
	drag.position=s.world_view.get_global_transform_with_canvas()*(Vector2(top+Vector2i(1,1))*16+Vector2(8,8))
	assert(s.planner.handle(drag))
	assert(s.planner.stroke==[top,top+Vector2i.DOWN])
	click.pressed=false
	assert(s.planner.handle(click))
	assert(s.seal_system.has_request(top) and s.seal_system.has_request(top+Vector2i.DOWN))
	for i in 550:s.colony_simulation.fixed_tick(.05)
	print("RESCUE ",s.world_grid.transit," ",s.dig_system.rescue_origins)
	assert(not s.dig_system.rescue_origins.has(deep))
	assert(not s.path_service.find_path(foot,deep).is_empty())
	print("LIFT AND RESCUE PASS")
	quit()
