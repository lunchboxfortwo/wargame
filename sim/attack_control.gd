extends RefCounted

const Actor := preload("actor.gd")

const EFFECTS := {"Burning": -20, "Stun": 0, "Healing": 35, "Repairing": 10}


static func damage(attack: Dictionary, tags: Array, protected := false) -> int:
	var amount: int = attack.get("base", 0)
	var bonus: Dictionary = attack.get("bonus", {})
	for tag in tags:
		amount += int(bonus.get(tag, 0))
	if protected:
		amount = roundi(amount * 0.65)
	return maxi(0, amount)


static func apply_effect(actor: Actor, effect: String, duration: int) -> void:
	if EFFECTS.has(effect) and duration > 0:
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


static func step(world, actor: Actor) -> void:
	actor.cooldown = maxi(0, actor.cooldown - 1)
	var attack: Dictionary = actor.definition.get("attack", {})
	var reach: float = attack.get("range", 0.0)
	var wall: Actor = world.wall_at(actor.cell)
	if actor.rampart and wall and wall.definition.get("tower", false):
		reach *= 1.15

	var target: Actor = world.actors.get(actor.target)
	if not target or target.hp <= 0:
		actor.target = 0
		if actor.order != "attack" and not attack.is_empty() and actor.kind != "peasant":
			var acquire := reach + 0.55 if actor.order == "hold" else maxf(6.5, reach + 0.6)
			target = world.nearest_enemy(actor, acquire)
			actor.target = target.id if target else 0

	if target and actor.order == "hold" and actor.position.distance_to(target.position) > reach + target.radius():
		actor.target = 0
		target = null

	if target and not attack.is_empty():
		var offset := target.position - actor.position
		var distance := offset.length()
		if distance > reach + target.radius():
			actor.attack_state = "chase"
			world.travel(actor, target.position, reach + target.radius() - 0.1)
			return
		actor.facing = offset.normalized() if distance > 0.01 else actor.facing
		actor.attack_state = "attack" if actor.cooldown == 0 else "recover"
		if actor.cooldown == 0:
			actor.cooldown = attack.cooldown
			world.strike(actor, target, attack)
		return

	actor.attack_state = "idle"
	if actor.order == "move" or actor.order == "attack_move":
		world.travel(actor, actor.destination)
		if actor.position.distance_to(actor.destination) < 0.12:
			actor.order = "idle"
	elif actor.order == "attack":
		actor.order = "idle"
