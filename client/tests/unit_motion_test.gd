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
	var worker = game.world.spawn("peasant", 0, Vector2(-34, 10.4))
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
	blade.facing = Vector2.RIGHT
	game.world.strike(blade, opponent, blade.definition.attack)
	_frames(game, 4)
	var blade_model: Node3D = game.views[blade.id].model
	var opponent_model: Node3D = game.views[opponent.id].model
	_check(blade_model.position.x < -0.12, "Melee strike skipped the windup.")
	_check(game.views[opponent.id].flash and opponent_model.rotation.x < -0.10,
		"Damage did not trigger the hit-flinch and flash.")
	_frames(game, 2)
	_check(blade_model.position.x > 0.60 and blade_model.scale.y < 0.9,
		"Melee strike did not lunge and squash.")
	_frames(game, 23)
	_check(blade_model.position.length() < 0.001, "Melee pose did not settle.")
	_check(not game.views[opponent.id].flash, "Hit flash lingered after recovery.")

	for kind in ["archer", "crossbowman"]:
		var shooter = game.world.spawn(kind, 0, Vector2(-20, -1), Vector2.RIGHT)
		game.battle.sync(0.0)
		shooter.target = opponent.id
		shooter.attack_state = "recover"
		shooter.cooldown = 1.0
		_frames(game, 2)
		var bow: Node3D = game.views[shooter.id].model
		_check(bow.position.x < -0.08, "%s did not draw before firing." % kind)
		game.world.strike(shooter, opponent, shooter.definition.attack)
		shooter.cooldown = 20.0
		_frames(game, 2)
		_check(bow.position.x < -0.16, "%s did not cock back on launch." % kind)
		_frames(game, 3)
		_check(bow.position.x > 0.20, "%s did not snap forward on release." % kind)

	worker.carry = 4
	for resource in ["Wood", "Gold", "Metal", "Food"]:
		worker.resource = resource
		game.battle.sync(0.0)
		var cargo: Node3D = game.views[worker.id].cargo
		_check(cargo.visible and cargo.get_child_count() > 0, "%s cargo was missing." % resource)
	worker.carry = 0
	game.battle.sync(0.0)
	_check(not game.views[worker.id].has("cargo"), "Cargo persisted after deposit.")

	var site = game.world.spawn("house", 0, Vector2(-32, 10.4))
	worker.order = "build"
	worker.build_sites.append(site.id)
	game.battle.sync(0.0)
	var building: Node3D = game.views[site.id].model
	var sunk := building.position.y
	_frames(game, 8)
	_check(absf(worker_model.rotation.x) > 0.12 and building.position.y > sunk,
		"Builder did not swing or raise the structure.")
	worker.build_sites.clear()
	worker.order = "idle"
	_frames(game, 35)
	_check(is_zero_approx(building.position.y), "Construction did not finish.")
	site.hp -= 30
	worker.order = "repair"
	worker.target = site.id
	_frames(game, 8)
	_check(absf(worker_model.rotation.x) > 0.12, "Repair worker did not swing.")

	await process_frame
	var fallen: Node3D = game.views[opponent.id].root
	game.world.actors.erase(opponent.id)
	game.battle.sync(0.0)
	_check(not game.views.has(opponent.id) and fallen.name == "UnitTopple" and not fallen.is_queued_for_deletion(),
		"Dead unit did not detach for a topple.")
	await create_timer(0.31).timeout
	_check(is_instance_valid(fallen) and absf(opponent_model.rotation.z) > 0.10,
		"Death topple did not rotate the model.")
	await create_timer(0.40).timeout
	_check(not is_instance_valid(fallen), "Death topple lingered after its animation.")
	if failures == 0:
		print("Unit view checks passed (movement, combat, work, cargo, damage and death).")
	quit(1 if failures else 0)


func _frames(game, count: int) -> void:
	for frame in count:
		game.battle.sync(1.0 / 30.0)


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
