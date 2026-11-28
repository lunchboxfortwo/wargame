extends SceneTree

const Map := preload("res://maps/archipelago_river.tscn")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var map = Map.instantiate()
	root.add_child(map)
	var game = map.skirmish
	game.set_process(false)
	for kind in ["peasant", "spearman", "light_cavalry", "battering_ram", "war_galley"]:
		var actor = game.world.spawn(kind, 0, Vector2(-31, -2))
		game.battle.sync(0.0)
		var model: Node3D = game.views[actor.id].model
		var rise := 0.0
		var sway := 0.0
		for frame in 45:
			actor.position.x += actor.definition.speed / 30.0
			game.battle.sync(1.0 / 30.0)
			rise = maxf(rise, absf(model.position.y))
			sway = maxf(sway, absf(model.rotation.z) + absf(model.rotation.x))
		_check(rise > 0.03 and sway > 0.04, "%s did not stride, sway or pitch while moving." % kind)
		_frames(game, 23)
		_check(model.position.length() < 0.001 and absf(model.rotation.z) + absf(model.rotation.x) < 0.001,
			"%s did not settle into its idle pose." % kind)

	var source = game.world.add_source("oak_tree", Vector2(-34, 11), "Wood", 100)
	var worker = game.world.spawn("peasant", 0, Vector2(-34, 10))
	game.world.order_units(0, [worker.id], "gather", source.position, source.id)
	game.battle.sync(0.05)
	_frames(game, 9)
	var worker_model: Node3D = game.views[worker.id].model
	_check(absf(worker_model.rotation.x) > 0.04, "Stationary worker did not animate while harvesting.")
	worker.order = "stop"
	_frames(game, 23)
	_check(absf(worker_model.rotation.x) < 0.001, "Harvest pose lingered after stopping.")

	var blade = game.world.spawn("swordsman", 0, Vector2(-15, -1))
	var opponent = game.world.spawn("spearman", 1, Vector2(-14, -1))
	game.battle.sync(0.0)
	game.world.strike(blade, opponent, blade.definition.attack)
	_frames(game, 2)
	var blade_model: Node3D = game.views[blade.id].model
	_check(blade_model.position.length() > 0.1 and absf(blade_model.rotation.x) > 0.1, "Melee strike pose did not play.")
	_frames(game, 23)
	_check(blade_model.position.length() < 0.001, "Melee pose did not settle.")
	if failures == 0:
		print("Unit view checks passed (stride, gallop, rolling, sailing, harvest, melee and idle).")
	quit(1 if failures else 0)


func _frames(game, count: int) -> void:
	for frame in count:
		game.battle.sync(1.0 / 30.0)


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
