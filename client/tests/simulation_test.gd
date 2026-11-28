extends SceneTree

const World := preload("res://sim/world.gd")
const Catalog := preload("res://data/roster.gd")
const Combat := preload("res://sim/attack_control.gd")

var _failures := 0


func _initialize() -> void:
	_economy()
	_resource_orders()
	_move_and_attack()
	_walls()
	_gates()
	_destroyed_rampart()
	_damage()
	_projectiles()
	_training()
	if _failures == 0:
		print("Simulation checks passed (economy, walls, gates, counters, projectiles, training).")
	quit(1 if _failures else 0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failures += 1


func _world() -> World:
	var world := World.new()
	world.add_faction(0, {"Food": 180, "Wood": 150, "Metal": 100, "Gold": 100})
	world.add_faction(1)
	return world


func _ticks(world: World, count: int) -> void:
	for _i in count:
		world.step()


func _economy() -> void:
	var world := _world()
	world.advance(0.29)
	_check(world.tick == 2, "Fixed tick ran before the third tenth of a second.")
	world.advance(0.01)
	_check(world.tick == 3, "Fixed tick lost a boundary to floating-point rounding.")
	world.spawn("keep", 0, Vector2.ZERO)
	var worker := world.spawn("peasant", 0, Vector2(4, 0))
	var tree := world.add_source("oak_tree", Vector2(7, 0), "Wood", 10)
	var reserve := world.add_source("pine_tree", Vector2(9, 0), "Wood", 10)
	world.order_units(0, [worker.id], "gather", tree.position, tree.id)
	_ticks(world, 200)
	_check(world.stock(0).Wood == 170 and not world.actors.has(reserve.id), "Peasant failed to gather, deposit, and find the next source.")
	var deposits := world.events.filter(func(event: Dictionary) -> bool: return event.type == "deposit")
	_check(deposits.size() == 2 and worker.carry == 0, "Each full load should yield one deposit event.")
	var farm := world.spawn("wheat_farm", 0, Vector2(7, 5))
	_ticks(world, 30)
	_check(farm.supply == 3, "Farm did not grow three Food in thirty ticks.")
	_check(world.deposit(0, "Wood", 1000) == 330, "Base storage did not cap Wood at 500.")
	var storage := world.spawn("storage", 0, Vector2(0, 5))
	_check(world.storage_cap(0) == 750 and world.deposit(0, "Wood", 1000) == 250, "Storage did not extend the cap.")
	storage.hp = 0
	world.step()
	_check(world.storage_cap(0) == 500 and world.stock(0).Wood == 500, "Destroyed storage left balances above cap.")
	var market := world.spawn("market", 0, Vector2(-5, 5))
	_check(world.exchange(market.id, 0, "Metal", true) and world.stock(0).Metal == 110 and world.stock(0).Gold == 87,
		"Market buy did not apply the posted rate.")
	_check(world.exchange(market.id, 0, "Wood", false) and world.stock(0).Wood == 490 and world.stock(0).Gold == 91,
		"Market sell did not apply the posted rate.")


func _resource_orders() -> void:
	for entry in [["metal_ore", "Metal"], ["gold_ore", "Gold"], ["wheat_farm", "Food"]]:
		var world := _world()
		world.spawn("keep", 0, Vector2.ZERO)
		var worker := world.spawn("peasant", 0, Vector2(4, 0))
		var source := world.spawn("wheat_farm", 0, Vector2(7, 0)) if entry[0] == "wheat_farm" else (
			world.add_source(entry[0], Vector2(7, 0), entry[1], 50))
		var before: int = world.stock(0)[entry[1]]
		world.order_units(0, [worker.id], "gather", source.position, source.id)
		_ticks(world, 180)
		_check(world.stock(0)[entry[1]] > before, "%s did not return resources to the Keep." % entry[0])


func _move_and_attack() -> void:
	var world := _world()
	var attacker := world.spawn("spearman", 0, Vector2.ZERO)
	var enemy := world.spawn("spearman", 1, Vector2(10, 0))
	enemy.order = "hold"
	world.order_units(0, [attacker.id], "attack", enemy.position, enemy.id)
	_ticks(world, 40)
	_check(attacker.position.x > 5.0 and enemy.hp < enemy.max_hp,
		"Attack order did not move the selected unit into range and deal damage.")


func _walls() -> void:
	var world := _world()
	world.spawn("keep", 0, Vector2.ZERO)
	var start := Vector2i(4, 4)
	var end := Vector2i(7, 6)
	var plan := world.preview(0, "wooden_wall_segment", start, end)
	_check(plan.valid and plan.tiles.size() == 6 and plan.cost.Wood == 18, "Drag line did not price its Manhattan-connected tiles.")
	_check(plan.tiles.any(func(tile: Dictionary) -> bool: return tile.kind.ends_with("_corner")), "Turning drag line did not choose a corner.")
	world.add_source("gold_ore", Vector2(plan.tiles[2].cell), "Gold", 50)
	plan = world.preview(0, "wooden_wall_segment", start, end)
	_check(not plan.valid and plan.tiles[0].valid and not plan.tiles[2].valid, "Mixed drag line did not preserve tile validity.")
	_check(not world.build(0, "wooden_wall_segment", start, end) and world.stock(0).Wood == 150,
		"Rejected drag line placed tiles or charged resources.")
	var near := Vector2i(5, -5)
	var far := Vector2i(50, 0)
	_check(not world.preview(0, "house", far, far).valid, "A house could be placed too far from the base.")
	world.spawn("peasant", 1, Vector2(12, -5))
	_check(not world.preview(0, "house", near, near).valid, "A house could be placed too close to an opponent.")
	_check(world.build(0, "house", Vector2i(-5, 0), Vector2i(-5, 0)) and world.population(0).y == 20,
		"Valid house construction failed to add ten population.")


func _gates() -> void:
	var world := World.new(func(cell: Vector2i, naval: bool, _placement: bool) -> bool:
		return cell.y == 0 and not naval)
	for faction in [0, 1, 2]:
		world.add_faction(faction)
	world.ally(0, 2)
	var gate := world.spawn("stone_wall_gate", 0, Vector2.ZERO)
	var friend := world.spawn("peasant", 2, Vector2(-5, 0))
	world.order_units(2, [friend.id], "move", Vector2(4, 0))
	var opened := false
	for _i in 40:
		world.step()
		opened = opened or gate.gate_open
	_check(opened and friend.position.x > 3 and not gate.gate_open, "Gate failed to open for an ally, pass them, and close afterward.")
	var enemy := world.spawn("peasant", 1, Vector2(1, 0))
	var sentry := world.spawn("peasant", 0, Vector2(-2, 0))
	world.order_units(1, [enemy.id], "move", Vector2(-5, 0))
	world.order_units(0, [sentry.id], "move", Vector2(5, 0))
	_ticks(world, 20)
	_check(not gate.gate_open and enemy.position.x > 0 and sentry.position.x < 0, "Enemy pressure failed to block the gate.")
	enemy.hp = 0
	_ticks(world, 34)
	_check(sentry.position.x > 4, "Ally path did not reopen after enemy pressure ended.")

	var ramp := _world()
	ramp.spawn("stone_wall_stairs", 0, Vector2(0, 0))
	ramp.spawn("stone_wall_segment", 0, Vector2(1, 0))
	ramp.spawn("stone_wall_tower", 0, Vector2(2, 0))
	var archer := ramp.spawn("archer", 0, Vector2(-2, 0))
	ramp.order_units(0, [archer.id], "move", Vector2(2, 0))
	_ticks(ramp, 32)
	_check(archer.rampart and archer.cell == Vector2i(2, 0), "Archer could not climb stairs onto the continuous rampart.")
	var target := ramp.spawn("peasant", 1, Vector2(11, 0))
	ramp.order_units(0, [archer.id], "hold")
	_ticks(ramp, 12)
	_check(target.hp < target.max_hp and archer.cell == Vector2i(2, 0), "Tower archer did not benefit from the range buff while holding.")
	ramp.order_units(0, [archer.id], "move", Vector2(-2, 0))
	_ticks(ramp, 28)
	_check(not archer.rampart and archer.position.x < -1.7, "Archer could not leave the rampart through the stairs.")


func _destroyed_rampart() -> void:
	var world := _world()
	world.spawn("stone_wall_stairs", 0, Vector2.ZERO)
	var wall := world.spawn("stone_wall_segment", 0, Vector2(1, 0))
	var tower := world.spawn("stone_wall_tower", 0, Vector2(2, 0))
	var archer := world.spawn("archer", 0, Vector2(-2, 0))
	world.order_units(0, [archer.id], "move", tower.position)
	_ticks(world, 32)
	_check(archer.rampart and archer.cell == tower.cell, "Archer did not reach the tower before the siege.")
	world.order_units(0, [archer.id], "hold")

	# One catapult hit destroys the tower and the segment linking it to the stairs.
	wall.hp = 40
	tower.hp = 40
	var catapult := world.spawn("catapult", 1, Vector2(2, -4))
	world.order_units(1, [catapult.id], "attack", tower.position, tower.id)
	_ticks(world, 10)
	_check(not world.actors.has(tower.id) and not world.actors.has(wall.id), "Siege did not destroy the archer's tower and its wall segment.")
	_check(not archer.rampart, "Archer kept rampart protection after the tower collapsed.")

	var destination := Vector2(2, 4)
	world.order_units(0, [archer.id], "move", destination)
	_ticks(world, 24)
	_check(archer.position.distance_to(destination) < 0.12, "Archer could not walk away from the destroyed tower.")


func _damage() -> void:
	_check(Catalog.TAGS.size() == 17, "Combat registry must contain seventeen tags.")
	for tag in Catalog.TAGS:
		var attack := {"base": 14, "bonus": {tag: -5}}
		_check(Combat.damage(attack, [tag]) == 9, "Counter penalty failed for " + tag)
	var spear: Dictionary = Catalog.UNITS.spearman.attack
	_check(Combat.damage(spear, ["HeavyCavalry", "Building"]) == 30, "Multiple tag modifiers did not add.")
	_check(Combat.damage(spear, ["HeavyCavalry", "Building"], true) == 20, "WallProtector did not reduce damage.")
	_check(Combat.damage({"base": 5, "bonus": {"Fence": -20}}, ["Fence"]) == 0, "Damage should never be negative.")
	var world := _world()
	var unit := world.spawn("swordsman", 0, Vector2.ZERO)
	unit.hp = 100
	Combat.apply_effect(unit, "Burning", 10)
	Combat.apply_effect(unit, "Healing", 10)
	Combat.apply_effect(unit, "Repairing", 10)
	Combat.apply_effect(unit, "Stun", 10)
	world.order_units(0, [unit.id], "move", Vector2(10, 0))
	_ticks(world, 10)
	_check(unit.hp == 125 and unit.effects.is_empty(), "Timed status effects did not tick and expire.")
	_check(is_equal_approx(unit.position.x, 1.5), "Stun did not halve movement during its effective period.")


func _projectiles() -> void:
	var world := _world()
	var catapult := world.spawn("catapult", 0, Vector2.ZERO)
	var wall := world.spawn("stone_wall_segment", 1, Vector2(6, 0))
	var victim := world.spawn("peasant", 1, Vector2(6, 1))
	var friend := world.spawn("peasant", 0, Vector2(6, -1))
	var attack: Dictionary = catapult.definition.attack
	catapult.order = "stop"
	world.strike(catapult, wall, attack)
	_ticks(world, 10)
	_check(wall.hp == 2457 and victim.hp == 82 and friend.hp == 100, "Ballistic splash did not apply counters and friendly-fire rules.")
	world.strike(catapult, wall, attack)
	_check(world.projectiles.size() == 1 and world.projectiles[0].active, "Inactive projectile slot was not reused.")
	var archer := world.spawn("archer", 0, Vector2.ZERO)
	archer.order = "stop"
	world.strike(archer, victim, archer.definition.attack)
	_ticks(world, 4)
	_check(victim.hp == 74, "Direct projectile did not reach its intended target.")


func _training() -> void:
	var world := _world()
	var keep := world.spawn("keep", 0, Vector2.ZERO)
	var barracks := world.spawn("barracks", 0, Vector2(7, 0))
	var initial: int = world.stock(0).Food
	_check(world.train(keep.id, 0, "peasant") and not world.train(keep.id, 1, "peasant"), "Training did not enforce ownership.")
	_check(world.train(barracks.id, 0, "spearman") and world.train(barracks.id, 0, "swordsman"),
		"Barracks rejected valid training orders.")
	_ticks(world, 49)
	_check(world.population(0) == Vector3i(0, 10, 3), "Queue did not reserve population until each unit finished.")
	world.step()
	_check(world.stock(0).Food == initial - 15 and world.population(0) == Vector3i(1, 10, 2),
		"Peasant was not spawned at the scheduled tick.")
	_ticks(world, 90)
	_check(barracks.queue.is_empty() and world.population(0) == Vector3i(3, 10, 0), "Barracks queue did not produce squads in sequence.")
