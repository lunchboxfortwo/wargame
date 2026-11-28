extends RefCounted

const Actor := preload("actor.gd")
const LOAD := 10


static func step(world, worker: Actor) -> void:
	if worker.carry >= LOAD or worker.order == "deliver":
		_deliver(world, worker)
		return

	var source: Actor = world.actors.get(worker.source)
	if not source or source.supply <= 0 and source.kind != "wheat_farm":
		source = world.nearest_source(worker)
		worker.source = source.id if source else 0
		if not source:
			worker.order = "deliver" if worker.carry else "idle"
			return
	var reach := source.radius() + (1.12 if source.kind == "wheat_farm" else 0.75)
	if worker.position.distance_to(source.position) > reach:
		world.travel(worker, source.position, reach - 0.05)
		return
	if source.supply <= 0:
		return
	worker.gather_progress += float(worker.definition.get("gather_rate", 1.0))
	if worker.gather_progress < 5.0:
		return
	worker.gather_progress -= 5.0
	var amount := mini(2, mini(source.supply, LOAD - worker.carry))
	worker.resource = source.resource
	worker.carry += amount
	source.supply -= amount


static func _deliver(world, worker: Actor) -> void:
	var storage: Actor = world.actors.get(worker.drop_off)
	if not storage:
		storage = world.nearest_storage(worker)
		worker.drop_off = storage.id if storage else 0
	if not storage:
		return
	if worker.position.distance_to(storage.position) > storage.radius() + 1.2:
		world.travel(worker, storage.position, storage.radius() + 1.1)
		return
	var deposited: int = world.deposit(worker.faction, worker.resource, worker.carry)
	if deposited:
		world.events.append({"type": "deposit", "at": storage.position, "amount": deposited,
			"resource": worker.resource, "faction": worker.faction})
		worker.carry -= deposited
	if worker.carry == 0:
		worker.order = "gather"
		worker.drop_off = 0
