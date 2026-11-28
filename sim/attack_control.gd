extends RefCounted

const Actor := preload("actor.gd")

const EFFECTS := {"Burning": -20, "Stun": 0, "Slow": 0, "Healing": 35, "Repairing": 10}


static func damage(attack: Dictionary, tags: Array, protected := false) -> int:
	var amount: int = attack.get("base", 0)
	var bonus: Dictionary = attack.get("bonus", {})
	var exclusive: Array = attack.get("exclusive_tags", [])
	var exclusive_bonus := 0
	for tag in tags:
		if tag in exclusive:
			exclusive_bonus = maxi(exclusive_bonus, int(bonus.get(tag, 0)))
		else:
			amount += int(bonus.get(tag, 0))
	amount += exclusive_bonus
	if protected:
		amount = roundi(amount * 0.65)
	return maxi(0, amount)


static func apply_effect(actor: Actor, effect: String, duration: int) -> void:
	if EFFECTS.has(effect) and duration > 0 and effect not in actor.definition.get("immune", []):
		var existing: Vector2i = actor.effects.get(effect, Vector2i.ZERO)
		actor.effects[effect] = Vector2i(maxi(duration, existing.x), existing.y)


static func tick_effects(actor: Actor) -> void:
	for effect in actor.effects.keys():
		var remaining: Vector2i = actor.effects[effect]
		remaining += Vector2i(-1, 1)
		if remaining.y == 10:
			actor.hp = clampi(actor.hp + EFFECTS[effect], 0, actor.max_hp)
			remaining.y = 0
		if remaining.x > 0:
			actor.effects[effect] = remaining
		else:
			actor.effects.erase(effect)


static func step(world, actor: Actor, stationary := false) -> void:
	actor.cooldown = maxf(-0.999, actor.cooldown - 1.0)
	var attack: Dictionary = actor.definition.get("attack", {})
	var reach: float = world.attack_range(actor)
	if actor.definition.has("deploy_ticks") and actor.deploy_state != "deployed":
		if actor.order == "attack":
			var objective: Actor = world.actors.get(actor.target)
			if objective and objective.hp > 0:
				world.travel(actor, objective.position, reach + objective.radius() - 0.1)
		elif actor.order == "attack_move":
			world.travel(actor, actor.destination)
		return

	var target: Actor = world.actors.get(actor.target)
	if not target or target.hp <= 0 or target.carrier != 0:
		actor.target = 0
		if actor.order != "attack" and not attack.is_empty() and actor.kind != "peasant":
			var acquire := reach + 0.55 if actor.order == "hold" else maxf(6.5, reach + 0.6)
			target = world.nearest_enemy(actor, acquire)
			actor.target = target.id if target else 0

	if target and (stationary or actor.order == "hold") and actor.position.distance_to(target.position) > reach + target.radius():
		actor.target = 0
		target = null

	if target and not attack.is_empty():
		var offset := target.position - actor.position
		var distance := offset.length()
		if distance > reach + target.radius():
			actor.attack_state = "chase"
			if not stationary:
				world.travel(actor, target.position, reach + target.radius() - 0.1)
			return
		actor.facing = offset.normalized() if distance > 0.01 else actor.facing
		actor.attack_state = "attack" if actor.cooldown <= 0.0 else "recover"
		if actor.cooldown <= 0.0:
			actor.cooldown += float(attack.cooldown)
			world.strike(actor, target, attack)
		return

	actor.attack_state = "idle"
	if stationary:
		return
	if actor.order == "move" or actor.order == "attack_move":
		world.travel(actor, actor.destination)
		if actor.position.distance_to(actor.destination) < 0.12:
			actor.order = "idle"
	elif actor.order == "attack":
		actor.order = "idle"
