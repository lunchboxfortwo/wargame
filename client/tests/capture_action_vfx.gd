extends SceneTree

const Map := preload("res://maps/archipelago_river.tscn")
const Actor := preload("res://sim/actor.gd")
# Run with --fixed-fps 60 so scene tweens and particles follow the staging timeline.
const STEP := 1.0 / 60.0

var _map
var _game
var _world
var _output: String


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or RenderingServer.get_current_rendering_method() != "mobile":
		push_error("Use the Mobile renderer at 720x1280 and pass the output directory after --.")
		quit(1)
		return
	_output = args[0]
	if DirAccess.make_dir_recursive_absolute(_output) != OK:
		quit(1)
		return
	_map = Map.instantiate()
	root.add_child(_map)
	_game = _map.skirmish
	_game.set_process(false)
	_game.hud.hide()
	_game.overlay.hide()
	_world = _game.world
	_world.add_faction(3, {}, "ottomans")
	await process_frame
	await _combat()
	if not await _save("portrait-combat.png"):
		quit(1)
		return
	await _workers()
	var saved := await _save("portrait-workers.png")
	_map.queue_free()
	await process_frame
	quit(0 if saved else 1)


func _combat() -> void:
	var center := Vector2(-26, 2)
	_game.camera.frame(center, 18.0, true)
	var sword := _spawn("swordsman", 0, center + Vector2(0.8, -2.0))
	var spear := _spawn("spearman", 1, center + Vector2(-1.15, -2.1), Vector2.RIGHT)
	var horse := _spawn("heavy_knight", 0, center + Vector2(-2.3, 1.4))
	var target := _spawn("swordsman", 1, center + Vector2(-4.2, 1.6), Vector2.RIGHT)
	var ram := _spawn("battering_ram", 0, center + Vector2(3.4, 2.15))
	var house := _spawn("house", 1, center + Vector2(0.9, 2.6))
	var bow := _spawn("archer", 0, center + Vector2(6.5, -1.0))
	var crossbow := _spawn("crossbowman", 0, center + Vector2(5.8, 0.8))
	var catapult := _spawn("catapult", 0, center + Vector2(7, 3.25))
	var bombard := _spawn("great_turkish_bombard", 3, center + Vector2(-6.4, -1.0), Vector2.RIGHT)
	bombard.deploy_state = "deployed"
	_game.battle.sync(0.0)
	_world.strike(sword, spear, sword.definition.attack)
	_world.strike(spear, sword, spear.definition.attack)
	_world.strike(horse, target, horse.definition.attack)
	_world.strike(ram, house, ram.definition.attack)
	for frame in 15:
		if frame == 1:
			_world.strike(bow, target, bow.definition.attack)
			_world.strike(crossbow, house, crossbow.definition.attack)
		if frame == 9:
			_world.strike(catapult, house, catapult.definition.attack)
			_world.strike(bombard, spear, bombard.definition.attack)
		for shot in _world.projectiles:
			shot.elapsed += STEP / _world.TICK_SECONDS
		_game.battle.sync(STEP)
		await process_frame


func _workers() -> void:
	# Keep the base and stage the work beside it in an open part of the frame.
	for actor: Actor in _world.actors.values():
		if actor.kind != "keep" and _game.views.has(actor.id):
			_game.views[actor.id].root.hide()
	_game.selected.clear()
	var center := Vector2(-53, -5)
	_game.camera.frame(center, 18.0, true)
	var tree: Actor = _world.add_source("oak_tree", center + Vector2(1.5, -3.35), "Wood", 100)
	var ore: Actor = _world.add_source("gold_ore", center + Vector2(0.9, 3.1), "Gold", 100)
	var chop := _spawn("peasant", 0, tree.position + Vector2(-0.55, 1.0), Vector2.UP)
	chop.order = "gather"
	chop.source = tree.id
	var miner := _spawn("peasant", 0, ore.position + Vector2(-0.95, -0.62))
	miner.order = "gather"
	miner.source = ore.id
	var site := _spawn("house", 0, center + Vector2(-3.7, 1.7))
	var builder := _spawn("peasant", 0, site.position + Vector2(0.95, 1.80))
	builder.order = "build"
	builder.build_sites.append(site.id)
	var farm := _spawn("wheat_farm", 0, center + Vector2(-6.9, -3.65))
	farm.supply = 100
	var farmer := _spawn("peasant", 0, farm.position + Vector2(-0.65, 1.9), Vector2.UP)
	farmer.order = "gather"
	farmer.source = farm.id
	var carriers: Array[Actor] = []
	for i in 4:
		var carrier := _spawn("peasant", 0, center + Vector2(5.0 - i * 1.60, 0.55 - i * 0.67), Vector2(-0.8, -0.6))
		carrier.carry = 10
		carrier.resource = ["Wood", "Gold", "Metal", "Food"][i]
		carrier.order = "deliver"
		carriers.append(carrier)
	_game.battle.sync(0.0)
	for frame in 25:
		for carrier in carriers:
			carrier.position += carrier.facing * STEP * 1.4
		_game.battle.sync(STEP)
		await process_frame


func _spawn(kind: String, faction: int, at: Vector2, facing := Vector2.LEFT) -> Actor:
	return _world.spawn(kind, faction, at, facing)


func _save(name: String) -> bool:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image.get_size() != Vector2i(720, 1280):
		push_error("Unexpected capture size: %s" % image.get_size())
		return false
	var path := _output.path_join(name)
	if image.save_png(path) != OK:
		push_error("Could not save " + path)
		return false
	print("Saved ", path)
	return true
