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

	_check_economy(game)
	_check_siege(game)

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


func _check_economy(game) -> void:
	var world = game.world
	for task in [["gold_ore", "Gold"], ["metal_ore", "Metal"], ["wheat_farm", "Food"], ["fish_shoal", "Food"]]:
		var source
		if task[0] == "wheat_farm":
			source = world.spawn("wheat_farm", 0, Vector2(-36, 15))
			source.supply = 100
		else:
			source = world.add_source(task[0], Vector2(-36, 15), task[1], 100)
		var fishing: bool = task[0] == "fish_shoal"
		var worker = world.spawn("fishing_boat" if fishing else "peasant", 0, source.position - Vector2.DOWN)
		world.order_units(0, [worker.id], "gather", source.position, source.id)
		game.battle.sync(0.0)
		var model: Node3D = game.views[worker.id].model
		var yaw := model.rotation.y
		var pitch := 0.0
		var sweep := 0.0
		var rock := 0.0
		var contact := false
		for frame in 27:
			_frames(game, 1)
			pitch = maxf(pitch, model.rotation.x)
			sweep = maxf(sweep, absf(angle_difference(yaw, model.rotation.y)))
			rock = maxf(rock, absf(model.rotation.z))
			contact = contact or game.views[worker.id].motion.work_impact
		_check(contact, "%s gathering never contacted the resource." % task[0])
		if fishing:
			_check(rock > 0.22, "Fishing hull did not rock.")
		elif task[0] == "wheat_farm":
			_check(sweep > 0.75 and pitch > 0.32, "Wheat harvest did not sweep and bow.")
		else:
			_check(pitch > 0.70, "%s mining did not slam downward." % task[0])
		worker.order = "stop"
		_frames(game, 23)
		_check(model.position.length() < 0.001, "%s gathering did not settle." % task[0])


func _check_siege(game) -> void:
	var world = game.world
	world.add_faction(2, {}, "teutons")
	world.add_faction(3, {}, "ottomans")
	var wall = world.spawn("house", 1, Vector2(-10, 2))
	for kind in ["battering_ram", "ironclad_ram", "catapult", "great_turkish_bombard"]:
		var faction := 2 if kind == "ironclad_ram" else (3 if kind == "great_turkish_bombard" else 0)
		var engine = world.spawn(kind, faction, Vector2(-16, 2), Vector2.RIGHT)
		game.battle.sync(0.0)
		var model: Node3D = game.views[engine.id].model
		var rumble := 0.0
		var dust := false
		for frame in 30:
			engine.position.x += engine.definition.speed / 30.0
			_frames(game, 1)
			rumble = maxf(rumble, absf(model.rotation.x) + absf(model.rotation.z))
			dust = dust or game.views[engine.id].motion.footstep
		_check(rumble > 0.14 and dust, "%s did not rumble and kick up dust while rolling." % kind)
		_frames(game, 23)
		if kind == "great_turkish_bombard":
			engine.deploy_state = "deploying"
			engine.deploy_end = world.tick + int(engine.definition.deploy_ticks)
			world.tick += 10
			_frames(game, 1)
			_check(model.rotation.x > 0.24 and model.position.y > 0.08, "Bombard did not brace on deploy.")
			world.tick = engine.deploy_end
			engine.deploy_state = "deployed"
			_frames(game, 1)
			_check(model.rotation.x < -0.16 and model.position.y < -0.09, "Bombard did not settle into its brace.")
		world.strike(engine, wall, engine.definition.attack)
		if kind.ends_with("ram"):
			_frames(game, 4)
			_check(model.position.x < -0.32, "%s did not pull back." % kind)
			_frames(game, 2)
			_check(model.position.x > 0.63, "%s did not slam forward." % kind)
		else:
			_frames(game, 4 if kind == "catapult" else 3)
			_check(model.position.x < -0.34 and model.rotation.x < -0.45, "%s did not rock back on launch." % kind)


func _frames(game, count: int) -> void:
	for frame in count:
		game.battle.sync(1.0 / 30.0)


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
