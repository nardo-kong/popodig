extends SceneTree
const Save=preload("res://src/infrastructure/persistence/save_service.gd")
var s
var life
var shots=false
func _initialize():call_deferred("run")
func tick(n):
	for i in n:
		s.colony_simulation.fixed_tick(.05)
		s.household.advance(.05)
func shot(id):
	if not shots:return
	await create_timer(.45).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(Save.verification_directory+"/"+id+".png")
func run():
	Save.verification_directory="/tmp/home27-"+str(OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(Save.verification_directory)
	shots="--photos" in OS.get_cmdline_user_args()
	print("OUTPUT ",Save.verification_directory)
	var scene=load("res://scenes/app/game_app.tscn")
	s=scene.instantiate()
	root.add_child(s)
	s._paused=true
	await process_frame
	life=s.household.life
	var h=life.home
	s.world_view.get_node("FogOfWar")._recompute()
	tick(205)
	for p in life.sim.get_stability_system().get_danger_cells():
		assert((p-h).length()>=12)
	assert(not s.path_service.find_path(h+Vector2i(-4,2),h+Vector2i(-1,6)).is_empty())
	for x in range(-7,8):
		assert(not life.world.is_rubble(h+Vector2i(x,6)))
	life.refresh()
	print("START ",life.stock," beds ",life.beds.size()," roots ",life.roots.size()," icons ",s.household.icons.size())
	assert(life.sim.get_mice().size()==1 and life.beds.size()==1 and life.stock==3 and s.household.icons.size()==18)
	for f in life.roots:
		if f.metadata.has("crop") or f.anchor==h+Vector2i(-1,4):
			assert(not s.root_feature_system.available_positions(f.id).is_empty())
			assert(s._tool_tip(f.anchor).kind=="root")
	await shot("start")
	var target=h+Vector2i(-3,3)
	assert(s.dig_system.designate_path([target,target+Vector2i.RIGHT]).ok)
	tick(350)
	print("FIRST TREASURE ",life.data.objects)
	assert(not life.data.visitor and not life.invite())
	life.data.time=180
	life.refresh()
	assert(life.data.visitor and not life.invite())
	assert(life.data.objects.size()>0 and life.data.objects[0].placed)
	s.household.alone()
	assert(life.data.alone and not life.data.visitor)
	s.household.alone()
	var foot=h+Vector2i(2,2)
	var zones=life.sim.get_zone_system()
	assert(zones.confirm_units(Zone.Type.SLEEPING,[foot,foot+Vector2i.UP],[foot]).ok)
	tick(300)
	print("BEDS ",life.beds.size()," missing ",life.missing)
	s.household.toggle()
	await shot("journal")
	assert(life.invite())
	s.household.toggle()
	tick(75)
	await shot("friends")
	assert(life.sim.get_mice().size()==2)
	life.data.residents.mouse_2.name="阿灰"
	# A second keepsake is still on the way home when we quit.
	var from_cell=life.sim.get_mice()[1].current_cell
	life.found({"definition_id":"old_button","cell":from_cell})
	life.transport(life.data.objects.back())
	assert(life.data.objects.back().carrier!="")
	assert(s._save_to_slot("autosave"))
	s.queue_free()
	await process_frame
	s=scene.instantiate()
	root.add_child(s)
	s._paused=true
	await process_frame
	life=s.household.life
	assert(s._loaded_from_save and life.data.residents.mouse_2.name=="阿灰" and life.data.objects[0].placed)
	tick(90)
	assert(life.data.objects.back().placed and life.data.objects.size()==2)
	print("RELOAD PASS")
	var store=h+Vector2i(0,2)
	zones=life.sim.get_zone_system()
	assert(zones.confirm_units(Zone.Type.STORAGE,[store,store+Vector2i.UP],[store]).ok)
	tick(300)
	life.sim.get_capabilities().level=1
	assert(life.plant()=="已播種")
	tick(850)
	print("GARDEN ",life.data.garden_work)
	assert(life.data.garden_work<5)
	var crops=0
	for f in life.roots:
		if not f.metadata.has("crop"):continue
		f.metadata.food_reserve_units=0
		life.grow(60)
		assert(f.metadata.food_reserve_units==1)
		crops+=1
	assert(crops==2)
	# A removed living root may still have reserves in the feature registry.
	var source=h+Vector2i(-8,6)
	var site=source+Vector2i.RIGHT
	var roots=s.root_feature_system
	assert(zones.confirm_units(Zone.Type.FOOD_FORAGE,[site,site+Vector2i.UP],[site],roots).ok)
	s.world_view.get_node("FogOfWar")._recompute()
	print("FORAGE ",s._tool_tip(site))
	assert("7 秒" in s._tool_tip(site).body)
	var crop=life.registry.get_feature(life.world.get_feature_id(source))
	crop.metadata.food_reserve_units=0
	assert("55 秒" in s._tool_tip(site).action)
	crop.metadata.food_reserve_units=5
	life.world.set_water_units(site,1)
	assert("積水" in s._tool_tip(site).body)
	life.world.set_water_units(site,0)
	life.world.set_excavated(source,true)
	assert(s._tool_tip(source).kind!="root")
	assert("左邊" in s._tool_tip(site).body and "挖空" in s._tool_tip(site).body)
	assert(not s.seal_system.preview_build("SOIL",[source]).ok)
	print("HOME27 PASS")
	quit()
