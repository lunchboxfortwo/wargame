extends SceneTree

const World := preload("res://sim/world.gd")
const Catalog := preload("res://data/roster.gd")
const Civs := preload("res://data/civilizations.gd")
const Combat := preload("res://sim/attack_control.gd")
const SUPPLIES := {"Food": 500, "Wood": 500, "Metal": 500, "Gold": 500}

var failures := 0


func _initialize() -> void:
	_teutons()
	_vikings()
	_ottomans()
	_japanese()
	_farm_access()
	if failures == 0:
		print("Civilization checks passed (passives, unique combat, transport, tier gates and pricing).")
	quit(1 if failures else 0)


func _world(civ: String) -> World:
	var world := World.new(func(cell: Vector2i, naval: bool, _placement: bool) -> bool:
		return (cell.y >= 2) == naval)
	world.add_faction(0, SUPPLIES, civ)
	world.add_faction(1, {}, "teutons")
	world.spawn("keep", 0, Vector2(-12, -10))
	return world


func _ticks(world: World, count: int) -> void:
	for i in count:
		world.step()
		world.events.clear()


func _advance_tier(world: World) -> void:
	var state: Dictionary = world.factions[0]
	var upgrade: Dictionary = Civs.UPGRADES[state.tier]
	var prior: int = state.tier
	var before := world.stock(0).duplicate()
	_check(world.upgrade(0) and not world.upgrade(0), "Duplicate upgrade was allowed or first failed.")
	for resource in upgrade.cost:
		_check(before[resource] - world.stock(0)[resource] == upgrade.cost[resource], "Wrong upgrade cost.")
	_ticks(world, upgrade.ticks - 1)
	_check(state.tier == prior, "Upgrade finished early.")
	_ticks(world, 1)
	_check(state.tier == prior + 1, "Upgrade did not finish.")


func _teutons() -> void:
	var world := _world("teutons")
	var infantry := world.spawn("spearman", 0, Vector2(-4, -10))
	var keep = world.grid.occupied[Vector2i(-12, -10)]
	_check(infantry.hp == 180 and not world.train(keep.id, 0, "teutonic_knight"), "Teuton tier I lock.")
	_check(not world.available(0, "stone_wall_gate") and not world.build(0, "stone_wall_gate", Vector2i(-3, -5),
		Vector2i(-3, -5)), "Stone gate bypassed Tier II.")
	_check(world.definition(0, "wheat_farm").cost.Wood == 39, "Feudal Granaries price.")
	_check(world.definition(0, "light_cavalry").is_empty(), "Teutons allowed light cavalry.")
	for kind in ["stone_wall_segment", "stone_wall_gate", "stone_wall_tower"]:
		_check(world.definition(0, kind).hp == 3000, "Masonry HP: " + kind)
	_advance_tier(world)
	_check(infantry.hp == 207 and world.definition(0, "heavy_knight").hp == 403, "Iron Plate HP.")
	var stable := world.spawn("stable", 0, Vector2(-18, -4))
	_check(not world.train(stable.id, 0, "light_cavalry"), "Stable allowed excluded Teuton cavalry.")
	var tower := world.spawn("stone_wall_tower", 0, Vector2(-2, -10))
	var archer := world.spawn("archer", 0, tower.position)
	archer.rampart = true
	_check(is_equal_approx(world.attack_range(archer), 8.0 * 1.15 * 1.1), "Masonry defender range.")
	var workshop := world.spawn("siege_workshop", 0, Vector2(-17, -9))
	_check(world.train(workshop.id, 0, "ironclad_ram"), "Ironclad Ram should train in Tier II.")
	var ram := world.definition(0, "ironclad_ram")
	_check(ram.hp == 1500 and ram.cost.Gold == 25 and Combat.damage(ram.attack, ["Building", "Wall"]) == 70
		and ram.resistance.arrow < world.definition(0, "battering_ram").resistance.arrow, "Ironclad Ram stats.")
	_advance_tier(world)
	_check(world.train(keep.id, 0, "teutonic_knight"), "Keep should train Teutonic Knight in Tier III.")
	var knight := world.spawn("teutonic_knight", 0, Vector2(0, -10))
	var front := world.spawn("spearman", 1, Vector2(1, -10))
	var flank := world.spawn("spearman", 1, Vector2(1, -9))
	front.order = "stop"
	flank.order = "stop"
	world.strike(knight, front, knight.definition.attack)
	_check(front.hp == 146 and flank.hp == 146 and knight.max_hp == 600 and knight.definition.speed == 2.1, "Teutonic Knight cleave.")
	Combat.apply_effect(knight, "Stun", 50)
	Combat.apply_effect(knight, "Slow", 50)
	world.strike(front, knight, {"base": 100})
	world.strike(front, knight, {"base": 100, "projectile": 30.0})
	_ticks(world, 2)
	_check(knight.hp == 460 and knight.effects.is_empty(), "Teutonic Knight resists melee/arrows and stun/slow.")
	_check(Civs.config("teutons").keep == "teuton_keep", "Teuton keep mapping.")


func _vikings() -> void:
	var world := _world("vikings")
	_check(world.definition(0, "shipyard").cost == {"Wood": 71, "Metal": 30}, "Viking Shipyard price.")
	_check(world.definition(0, "stone_wall_segment").hp == 2000 and not world.available(0, "stone_wall_tower"), "Viking stone tech.")
	_check(world.definition(0, "catapult").is_empty() and world.definition(0, "heavy_knight").is_empty(),
		"Viking heavy cavalry/artillery exclusions.")
	_check(is_equal_approx(world.definition(0, "spearman").speed, 3.85) and world.definition(0, "war_galley").ticks == 160,
		"Viking infantry speed and ship training.")
	var shipyard := world.spawn("shipyard", 0, Vector2(-2, 7))
	_check(not world.train(shipyard.id, 0, "viking_longboat"), "Longboat bypassed Tier II gate.")
	_advance_tier(world)
	_check(world.train(shipyard.id, 0, "viking_longboat"), "Longboat was refused at Tier II.")
	var tile := Vector2i(-8, -2)
	_check(not world.build(0, "stone_wall_tower", tile, tile), "Viking stone tower was built.")
	var ship := world.spawn("viking_longboat", 0, Vector2(0, 2))
	_check(ship.hp == 460 and ship.definition.speed == 4.2 and ship.definition.capacity == 6
		and ship.definition.ticks == 112 and ship.definition.attack.cooldown == 9
		and ship.definition.attackWhileMoving and ship.definition.unboard_ticks == 5
		and ship.definition.attack.bonus.Worker == 12, "Longboat signature stats.")
	var infantry := []
	for i in 7:
		infantry.append(world.spawn("huskarl", 0, Vector2(0, 1)).id)
	world.board(0, ship.id, infantry)
	_ticks(world, 1)
	_check(ship.passengers.size() == 6 and world.actors[infantry[-1]].carrier == 0, "Longboat population capacity.")
	world.order_units(0, [ship.id], "move", Vector2(0, 10))
	_ticks(world, 24)
	_check(not world.unload(0, ship.id), "Unloaded into open water.")
	world.order_units(0, [ship.id], "move", Vector2(6, 2))
	_ticks(world, 34)
	_check(world.unload(0, ship.id), "Unloading from a valid coast was refused.")
	_ticks(world, 4)
	_check(ship.passengers.size() == 6, "Viking unload finished early.")
	_ticks(world, 26)
	_check(ship.passengers.is_empty(), "Viking unload did not finish.")
	for id in infantry:
		var unit = world.actors[id]
		_check(unit.carrier == 0 and world.grid.traversable(unit.cell) and not world.grid.occupied.has(unit.cell),
			"Unloaded troop landed on unsuitable ground.")
	var huskarl = world.actors[infantry[0]]
	_check(huskarl.hp == 260 and huskarl.definition.resistance.arrow == 0.65
		and Combat.damage(huskarl.definition.attack, ["LightShooter"]) == 36
		and Combat.damage(huskarl.definition.attack, ["Building", "Economic"]) == 36, "Huskarl stats and targets.")
	for kind in ["peasant", "wheat_farm", "house", "war_galley"]:
		var victim := world.spawn(kind, 1, Vector2(23, -25))
		victim.hp = 1
		world.stock(0).Food = 1
		world.stock(0).Gold = 1
		world.strike(huskarl, victim, {"base": 100})
		world.strike(huskarl, victim, {"base": 100})
		_check(world.stock(0).Food == 6 and world.stock(0).Gold == 6, "Plunder was missed or doubled: " + kind)
	var target := world.spawn("fishing_boat", 1, Vector2(10, 4))
	world.order_units(0, [ship.id], "move", Vector2(2, 2))
	var before := ship.position
	_ticks(world, 1)
	_check(not ship.position.is_equal_approx(before) and world.projectiles.any(
		func(shot: Dictionary) -> bool: return shot.source == ship.id and shot.target == target.id),
		"Longboat did not shoot on a move order.")
	_check(Civs.config("vikings").keep == "viking_keep", "Viking keep mapping.")


func _ottomans() -> void:
	var world := _world("ottomans")
	_check(world.definition(0, "siege_workshop").cost.Wood == 128 and world.definition(0, "catapult").ticks == 170,
		"Imperial Foundry price and training time.")
	_advance_tier(world)
	var yard := world.spawn("siege_workshop", 0, Vector2(-5, -12))
	var range_building := world.spawn("shooting_range", 0, Vector2(-17, -8))
	_check(world.train(range_building.id, 0, "janissary") and not world.train(yard.id, 0, "great_turkish_bombard"),
		"Ottoman Tier II unique training.")
	var janissary := world.definition(0, "janissary")
	_check(janissary.hp == 190 and janissary.attack.cooldown == 22
		and Combat.damage(janissary.attack, ["HeavyWarrior"]) == 34, "Janissary combat stats.")
	var market := world.spawn("market", 0, Vector2(-8, -10))
	var buy_total := 0
	var sell_total := 0
	for i in 4:
		var quote := world.market_prices(0, "Wood")
		buy_total += quote.x
		sell_total += quote.y
		_check(world.exchange(market.id, 0, "Wood", false) and world.exchange(market.id, 0, "Wood", true),
			"Market refused a valid exchange.")
	_check(buy_total - sell_total == 6, "Silk Road spread across four trades should be 75% of standard.")
	_advance_tier(world)
	_check(world.definition(0, "catapult").hp == 345 and is_equal_approx(world.definition(0, "catapult").attack.range, 13.2),
		"Siege Engineers tier bonuses.")
	_check(world.train(yard.id, 0, "great_turkish_bombard"), "Workshop refused Tier III Bombard.")
	var bombard := world.spawn("great_turkish_bombard", 0, Vector2(0, -10))
	var wall := world.spawn("stone_wall_segment", 1, Vector2(12, -10))
	_check(bombard.max_hp == 518 and bombard.definition.ticks == 238
		and bombard.definition.deploy_ticks == 20 and is_equal_approx(bombard.definition.attack.range, 14)
		and Combat.damage(bombard.definition.attack, wall.tags) == 145
		and Combat.damage(bombard.definition.attack, ["Building"]) == 120, "Bombard stats and breach math.")
	world.order_units(0, [bombard.id], "attack", wall.position, wall.id)
	_ticks(world, 10)
	_check(world.projectiles.is_empty(), "Packed Bombard fired.")
	world.toggle_deploy(0, [bombard.id])
	_ticks(world, 19)
	_check(world.projectiles.is_empty(), "Bombard fired before deploy completed.")
	_ticks(world, 10)
	_check(wall.hp == 2855, "Bombard shot did not deal 145 to masonry.")
	var start := bombard.position
	world.order_units(0, [bombard.id], "move", Vector2(-7, -10))
	_ticks(world, 10)
	_check(start == bombard.position, "Deployed Bombard moved.")
	world.toggle_deploy(0, [bombard.id])
	_ticks(world, 19)
	_check(start == bombard.position, "Bombard moved before packing finished.")
	_ticks(world, 5)
	_check(start != bombard.position, "Bombard did not move after packing.")
	_check(Civs.config("ottomans").keep == "ottoman_keep", "Ottoman keep mapping.")


func _japanese() -> void:
	var world := _world("japanese")
	_check(not world.available(0, "heavy_knight") and not world.available(0, "great_turkish_bombard"),
		"Japanese exclusions.")
	_check(is_equal_approx(world.definition(0, "spearman").attack.cooldown, Catalog.UNITS.spearman.attack.cooldown * 0.8),
		"Bushido Steel Tier I cooldown.")
	_check(world.definition(0, "storage").cost.Wood == 105 and world.definition(0, "shipyard").cost.Wood == 71
		and world.definition(0, "fishing_boat").gather_rate == 1.25, "Coastal Harvest discount and gather rate.")
	_check(is_equal_approx(world.definition(0, "wooden_wall_tower").attack.cooldown, 13 * 0.85),
		"Watchtower Precision cooldown.")
	var fishing := world.spawn("fishing_boat", 0, Vector2(1, 4))
	var shoal := world.add_source("fish_shoal", fishing.position, "Food", 50)
	world.order_units(0, [fishing.id], "gather", shoal.position, shoal.id)
	_ticks(world, 4)
	_check(fishing.carry == 2, "Fishing Boat did not gather 25% faster.")
	var house := world.spawn("house", 0, Vector2(0, -9))
	var worker := world.spawn("peasant", 0, Vector2(2, -9))
	house.hp = 50
	world.order_units(0, [worker.id], "repair", house.position, house.id)
	_ticks(world, 200)
	_check(house.hp == house.max_hp and world.stock(0).Wood == 482, "Japanese repair price (55% of restored HP's cost).")
	_advance_tier(world)
	var samurai := world.definition(0, "samurai")
	_check(samurai.attack.cooldown == 7.5 and Combat.damage(samurai.attack, ["HeavyWarrior", "Unique"]) == 39
		and Combat.damage(samurai.attack, ["SiegeWeapon"]) == 39, "Samurai attack cycle and exclusive bonuses.")
	var yumi := world.definition(0, "yumi_archer")
	_check(is_equal_approx(yumi.attack.range, Catalog.UNITS.archer.attack.range * 1.15)
		and yumi.attack.bonus.HeavyShooter == 4, "Yumi Archer range and counter.")
	_check(Civs.config("japanese").keep == "japanese_keep", "Japanese keep mapping.")


func _farm_access() -> void:
	var world := _world("japanese")
	world.stock(0).Food = 0
	var farm := world.spawn("wheat_farm", 0, Vector2(-12, -4))
	var worker := world.spawn("peasant", 0, Vector2(-6, -4))
	world.order_units(0, [worker.id], "gather", farm.position, farm.id)
	_ticks(world, 180)
	_check(world.stock(0).Food > 0, "Peasant could not gather from outside the farm footprint.")


func _check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)
