extends Node3D

const Audio := preload("res://audio/sfx.gd")
const Motion := preload("unit_motion.gd")
const Actor := preload("res://sim/actor.gd")
const Catalog := preload("res://data/roster.gd")
const Vfx := preload("vfx/combat_vfx.gd")

var game
var map
var actors := {}
var _projectiles := {}
var _tiles: Array[MeshInstance3D] = []
var _ghost: Node3D
var _ghost_kind := ""
var _vfx := Vfx.new()
var _ring_mesh: ArrayMesh
var _ring_materials: Array[StandardMaterial3D] = []
var _preview_materials: Array[ShaderMaterial] = []
var _preview_mesh := PlaneMesh.new()
var _bolt := BoxMesh.new()
var _arrow_tip := CylinderMesh.new()
var _fletching := BoxMesh.new()
var _flash_material := StandardMaterial3D.new()
var _construction := {}
var _stone := SphereMesh.new()
var _tower_arrow := BoxMesh.new()
var _cannonball := SphereMesh.new()


func _ready() -> void:
	add_child(_vfx)
	_ring_mesh = _make_ring()
	for tint in map.models.colors:
		_ring_materials.append(_flat(tint.lightened(0.24), false))
	for tint in [Color("#f35c51"), Color("#64e6a0")]:
		var material := ShaderMaterial.new()
		material.shader = preload("wall_preview.gdshader")
		material.set_shader_parameter("tint", tint)
		material.set_shader_parameter("blocked", _preview_materials.is_empty())
		_preview_materials.append(material)
	_preview_mesh.size = Vector2.ONE * 0.96
	_bolt.size = Vector3(0.058, 0.058, 0.66)
	_bolt.material = _flat(Color("#ffdf9c"), false)
	_arrow_tip.top_radius = 0.0
	_arrow_tip.bottom_radius = 0.095
	_arrow_tip.height = 0.20
	_arrow_tip.radial_segments = 4
	_arrow_tip.material = _flat(Color("#ffffff"), false)
	_fletching.size = Vector3(0.23, 0.03, 0.20)
	_fletching.material = _flat(Color("#ff8754"), false)
	_flash_material = _flat(Color.WHITE, false)
	_stone.radius = 0.16
	_stone.height = 0.32
	_stone.material = _flat(Color("#f49c67"), false)
	_tower_arrow.size = Vector3(0.065, 0.065, 0.48)
	_tower_arrow.material = _flat(Color("#fff2c9"), false)
	_cannonball.radius = 0.16
	_cannonball.height = 0.32
	_cannonball.material = _flat(Color("#3e352e"), false)


func sync(delta: float) -> void:
	var world = game.world
	for id in actors.keys():
		if not world.actors.has(id):
			var removed: Dictionary = actors[id]
			if removed.faction >= 0:
				removed.ring.hide()
				_vfx.fall(removed.root, removed.model, removed.has("motion"), removed.height)
			else:
				removed.root.queue_free()
			actors.erase(id)
			_construction.erase(id)
		elif world.actors[id].carrier != 0:
			actors[id].root.queue_free()
			actors.erase(id)
	_sync_construction(world, delta)
	for id in world.actors:
		var actor: Actor = world.actors[id]
		if actor.carrier != 0 or actor.kind == "fish_shoal":
			continue
		if not actors.has(id):
			_add_actor(actor)
		var view: Dictionary = actors[id]
		var root: Node3D = view.root
		var at := _actor_position(actor)
		if actor.is_unit():
			var previous := Vector2(root.position.x, root.position.z)
			var factor := 1.0 - exp(-delta * 18.0)
			root.position = root.position.lerp(at, factor)
			var model: Node3D = view.model
			view.heading = lerp_angle(view.heading, actor.facing.angle_to(Vector2.DOWN), factor)
			var travel := previous.distance_to(Vector2(root.position.x, root.position.z))
			var deployed := 0.0
			if actor.definition.has("deploy_ticks"):
				var duration: float = actor.definition.deploy_ticks
				var ticks_left: float = actor.deploy_end - world.tick - world.accumulator / world.TICK_SECONDS
				var remaining := clampf(ticks_left / duration, 0.0, 1.0)
				deployed = {"packed": 0.0, "deploying": 1.0 - remaining,
					"deployed": 1.0, "packing": remaining}[actor.deploy_state]
				if view.deployed < 0.82 and deployed >= 0.82:
					_vfx.dust(root.position - model.basis.z.normalized() * 0.65, 1.55)
				view.deployed = deployed
			var work := _work_target(actor, view, travel, delta)
			if work:
				var aim := actor.position.direction_to(work.position)
				if not aim.is_zero_approx():
					view.heading = lerp_angle(view.heading, aim.angle_to(Vector2.DOWN), factor)
			model.rotation.y = view.heading
			var motion: Motion = view.motion
			if actor.hp < view.last_hp:
				motion.flinch()
			motion.engaged = actor.target in world.actors and actor.attack_state in ["attack", "recover"]
			motion.draw = 0.0
			if motion.engaged and actor.kind in ["archer", "crossbowman", "yumi_archer"]:
				var until_launch: float = (actor.cooldown - world.accumulator / world.TICK_SECONDS) * world.TICK_SECONDS
				motion.draw = 1.0 - smoothstep(0.0, 0.24, until_launch)
			motion.pose(model, travel, actor.definition.speed, _work_kind(actor, work), deployed, delta)
			if motion.flash != view.flash:
				_set_hit_flash(model, motion.flash)
				view.flash = motion.flash
			if motion.footstep and not actor.rampart:
				var heavy := "SiegeWeapon" in actor.tags
				_vfx.dust(root.position - model.basis.z.normalized() * (0.50 if heavy else 0.22),
					1.40 if heavy else 1.0)
			if motion.striking:
				var contact: Dictionary = view.contact
				_vfx.weapon_arc(contact.origin, contact.forward, actor.kind, contact.at)
				_vfx.impact_sparks(contact.at, -contact.forward, false)
			if motion.work_impact and work:
				_work_impact(actor, work)
			if actor.kind == "peasant":
				_sync_cargo(actor, view)
		if actor.faction < 0:
			continue
		view.ring.visible = id in game.selected
		if view.has("gate_left"):
			var open: float = 1.34 if actor.gate_open else 0.0
			var factor := 1.0 - exp(-delta * 13.0)
			view.gate_left.rotation.y = lerpf(view.gate_left.rotation.y, open, factor)
			view.gate_right.rotation.y = lerpf(view.gate_right.rotation.y, -open, factor)
		if view.has("turret"):
			view.turret.rotation.y = actor.facing.angle_to(Vector2.DOWN) - view.model.rotation.y
		if not actor.is_unit() and (actor.hp != view.last_hp or actor.hp < actor.max_hp * 0.3):
			_vfx.update_building_damage(view.damage, actor.hp, actor.max_hp)
		view.last_hp = actor.hp
	_sync_projectiles(world)
	for event in world.events:
		_show_event(event)
	world.events.clear()


func _add_actor(actor: Actor) -> void:
	var root := Node3D.new()
	root.position = _actor_position(actor)
	var model_id := actor.kind
	if model_id == "keep":
		model_id = game.world.factions[actor.faction].civ.get("keep", "teuton_keep")
	var model: Node3D = map.make_actor_model(model_id, actor.faction)
	root.add_child(model)
	var size: Vector3 = map.models.dimensions(model_id)
	if actor.kind.ends_with("_gate"):
		# Gate leaves fit the same one-tile grid span as straight pieces.
		model.scale.x = 1.04 / size.x
		size.x = 1.04
	elif actor.kind == "stone_wall_segment" and not game.world.factions[actor.faction].playable:
		var span := 1.43 if absf(actor.facing.x) > 0.1 and absf(actor.facing.y) > 0.1 else 1.04
		model.scale.x = span / size.x
		size.x = span
	model.rotation.y = actor.facing.angle_to(Vector2.DOWN)
	add_child(root)
	var view := {"root": root, "model": model, "height": size.y, "radius": maxf(size.x, size.z) * 0.5,
		"last_hp": actor.hp, "faction": actor.faction, "heading": model.rotation.y}
	actors[actor.id] = view
	if actor.is_unit():
		view.motion = Motion.new(actor.tags, model.scale, actor.id * 0.37, actor.kind)
		view.deployed = 0.0
		view.flash = false
		view.build_target = 0
	if actor.faction < 0:
		return
	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.material_override = _ring_materials[actor.faction]
	var ring_radius := maxf(0.65, view.radius * (0.85 if actor.is_unit() else 1.04))
	ring.scale = Vector3(ring_radius, 1.0, ring_radius)
	ring.position.y = 0.08
	ring.visible = false
	root.add_child(ring)
	view.ring = ring
	if actor.kind.ends_with("_gate"):
		view.gate_left = model.find_child("GateLeafLeft", true, false)
		view.gate_right = model.find_child("GateLeafRight", true, false)
	if actor.is_naval():
		var wake := model.find_child("WakeFX", true, false) as Node3D
		if wake:
			_vfx.attach_ship_wake(model, wake)
	elif not actor.is_unit():
		var damage := model.find_child("DamageFX", true, false) as Node3D
		if not damage:
			damage = Node3D.new()
			damage.position.y = size.y * 0.79
			root.add_child(damage)
		elif actor.is_wall():
			damage.position.y = maxf(damage.position.y, size.y * 1.04)
		view.damage = damage
		if "Tower" in actor.tags:
			var bombard := actor.kind == "ottoman_tower"
			view.weapon = model.find_child("MuzzleFX" if bombard else "ProjectileFX", true, false)
			if bombard:
				view.turret = model.find_child("Turret", true, false)
			if actor.kind == "viking_tower":
				_vfx.light_beacon(model.find_child("BeaconFX", true, false))


func _actor_position(actor: Actor) -> Vector3:
	var result: Vector3 = map.ground_position(actor.position, actor.is_naval() or actor.kind == "shipyard")
	if actor.rampart:
		var wall: Actor = game.world.wall_at(actor.cell)
		if wall:
			if wall.kind.ends_with("_stairs"):
				var offset := actor.position - Vector2(wall.cell)
				result.y += clampf(0.70 - offset.dot(wall.facing), 0.2, 1.2)
			else:
				var dimensions: Vector3 = map.models.dimensions(wall.kind)
				result.y += dimensions.y * 0.77
	return result


func show_plan(plan: Dictionary) -> void:
	var tiles: Array = plan.get("tiles", [])
	for index in maxi(tiles.size(), _tiles.size()):
		if index >= _tiles.size():
			var marker := MeshInstance3D.new()
			marker.mesh = _preview_mesh
			marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_tiles.append(marker)
			add_child(marker)
		var tile := _tiles[index]
		tile.visible = index < tiles.size()
		if tile.visible:
			var data: Dictionary = tiles[index]
			var kind: String = data.kind
			var radius: int = game.world.definition(game._controlled_faction(), kind).get("radius", 0)
			tile.scale = Vector3(1 + radius * 2, 1, 1 + radius * 2)
			tile.position = map.ground_position(Vector2(data.cell), kind == "shipyard") + Vector3.UP * 0.19
			tile.material_override = _preview_materials[int(data.valid)]


	var kind: String = tiles[0].kind if tiles.size() == 1 and not Catalog.WALLS.has(tiles[0].kind) else ""
	if kind != _ghost_kind:
		if _ghost:
			_ghost.queue_free()
			_ghost = null
		_ghost_kind = kind
		if not kind.is_empty():
			_ghost = map.make_actor_model(kind, game._controlled_faction())
			if DisplayServer.get_name() != "headless":
				for mesh: MeshInstance3D in _ghost.find_children("*", "MeshInstance3D", true, false):
					mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					for surface in mesh.mesh.get_surface_count():
						var source := mesh.get_active_material(surface) as BaseMaterial3D
						if source:
							var ghost := source.duplicate() as BaseMaterial3D
							ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
							ghost.albedo_color.a = 0.55
							ghost.emission_enabled = true
							ghost.emission = Color("#48c7cb")
							ghost.emission_energy_multiplier = 0.25
							mesh.set_surface_override_material(surface, ghost)
			add_child(_ghost)
	if _ghost:
		_ghost.position = map.ground_position(Vector2(tiles[0].cell), kind == "shipyard")
		_ghost.rotation.y = Vector2(tiles[0].get("facing", Vector2.DOWN)).angle_to(Vector2.DOWN)


func pulse(point: Vector2, attack: bool) -> void:
	var marker := MeshInstance3D.new()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sector in 4:
		var heading := float(sector) * TAU / 4.0
		for segment in [
			Vector2(-0.32, 0.86), Vector2(0, 0.54), Vector2(0, 0.70),
			Vector2(-0.32, 0.86), Vector2(0, 0.70), Vector2(-0.32, 1.01),
			Vector2(0.32, 0.86), Vector2(0, 0.70), Vector2(0, 0.54),
			Vector2(0.32, 0.86), Vector2(0.32, 1.01), Vector2(0, 0.70),
		]:
			var edge: Vector2 = segment.rotated(heading)
			surface.add_vertex(Vector3(edge.x, 0.0, edge.y))
	marker.mesh = surface.commit()
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tint := Color("#ff8558") if attack else Color("#fff0ac")
	var material := _flat(tint, true)
	marker.material_override = material
	marker.position = map.ground_position(point) + Vector3.UP * 0.20
	add_child(marker)
	var animation := marker.create_tween().set_parallel()
	animation.tween_property(marker, "scale", Vector3.ONE * 1.8, 0.48).from(Vector3.ONE * 0.65)
	animation.tween_property(material, "albedo_color:a", 0.0, 0.48)
	animation.chain().tween_callback(marker.queue_free)


func _show_event(event: Dictionary) -> void:
	match event.type:
		"deposit":
			if event.faction == 0:
				game.overlay.deposit(map.ground_position(event.at) + Vector3.UP * 4.25, event.amount, event.resource)
		"tier":
			if event.faction == 0:
				Audio.play("tier")
		"launch":
			if not actors.has(event.source):
				return
			var view: Dictionary = actors[event.source]
			var effect: String = {
				"great_turkish_bombard": "bombard",
				"ottoman_tower": "bombard",
				"viking_longboat": "longboat",
			}.get(event.kind, "bow")
			Audio.play(effect)
			if event.kind == "ottoman_tower":
				_vfx.bombard_fire(view.weapon.global_position, view.turret.global_basis.z)
				return
			if event.kind == "viking_tower":
				var shooter: Actor = game.world.actors[event.source]
				var forward := Vector3(shooter.facing.x, 0.0, shooter.facing.y)
				_vfx.fire_arrow_burst(view.weapon.global_position + forward, forward)
				return
			if view.has("motion"):
				if event.siege:
					view.motion.strike(true)
				else:
					view.motion.release()
			if not event.siege:
				return
			if event.kind == "catapult":
				var chassis: Node3D = view.root
				_vfx.dust(chassis.global_position - view.model.global_basis.z.normalized() * 0.65, 1.75)
				return
			var socket := "MuzzleFX" if event.kind == "great_turkish_bombard" else "ProjectileFX"
			var origin := view.model.find_child(socket, true, false) as Node3D
			var source: Node3D = view.root
			var muzzle: Vector3 = origin.global_position if origin else source.global_position + Vector3.UP
			_vfx.bombard_fire(muzzle + Vector3.UP * 0.24, view.model.global_basis.z)
		"impact":
			var at: Vector3 = map.ground_position(event.at) + Vector3.UP * 0.9
			var direction := Vector3(event.direction.x, 0.0, event.direction.y)
			_vfx.impact_sparks(at + direction * 0.40, direction, event.siege)
			if event.kind == "viking_tower":
				_vfx.fire_arrow_burst(at, Vector3.UP)
		"melee":
			Audio.play("melee")
			var view: Dictionary = actors.get(event.source, {})
			var at: Vector3 = map.ground_position(event.at) + Vector3.UP * 0.95
			var forward := Vector3(event.direction.x, 0.0, event.direction.y).normalized()
			if view.has("motion"):
				var root: Node3D = view.root
				var origin := root.position + Vector3.UP * maxf(0.85, view.height * 0.54)
				view.contact = {"at": at, "forward": forward, "origin": origin}
				view.motion.strike(false)
			else:
				_vfx.impact_sparks(at, -forward, false)



func _sync_projectiles(world) -> void:
	var active := {}
	for shot in world.projectiles:
		if not shot.active:
			continue
		var id: int = shot.id
		active[id] = true
		var source: Actor = world.actors.get(shot.source)
		var start: Vector3 = map.ground_position(shot.start, source != null and source.is_naval()) + Vector3.UP * 1.25
		var end: Vector3 = map.ground_position(shot.end) + Vector3.UP * 0.85
		var progress := clampf((shot.elapsed - 1.0 + world.accumulator / world.TICK_SECONDS) / shot.duration, 0.0, 1.0)
		var arc: float = shot.attack.get("arc", 0.0)
		var view: Dictionary = actors.get(shot.source, {})
		if not _projectiles.has(id):
			var marker := MeshInstance3D.new()
			marker.mesh = _stone if arc > 0.0 else _bolt
			if shot.attack.get("damage_type") == "gunpowder":
				marker.mesh = _cannonball
			var tint := Color("#ffba63") if arc > 0.0 else Color("#fff3ac")
			var width := 0.135 if arc > 0.0 else 0.12
			if view.has("weapon"):
				start = view.weapon.global_position
				if shot.kind == "ottoman_tower":
					marker.mesh = _cannonball
				else:
					start += Vector3(shot.end.x - shot.start.x, 0.0, shot.end.y - shot.start.y).normalized()
					marker.mesh = _tower_arrow
					if shot.kind == "teuton_tower":
						marker.scale.z = 0.65
					tint = Color("#ff6d23") if shot.kind == "viking_tower" else Color("#ffe6a7")
					width = 0.13 if shot.kind == "viking_tower" else 0.055
				marker.set_meta("weapon_origin", start)
			marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			marker.position = start.lerp(end, progress)
			add_child(marker)
			if marker.mesh == _bolt:
				if shot.kind == "crossbowman":
					marker.scale.z = 0.74
				var tip := _vfx.prop(marker, _arrow_tip, Vector3(0, 0, 0.36))
				tip.rotation.x = PI * 0.5
				for angle in [0.0, PI * 0.5]:
					_vfx.prop(marker, _fletching, Vector3(0, 0, -0.28)).rotation.z = angle
			_projectiles[id] = marker
			_vfx.track_projectile(marker, tint, width)
		var marker: MeshInstance3D = _projectiles[id]
		start = marker.get_meta("weapon_origin", start)
		marker.position = start.lerp(end, progress) + Vector3.UP * (4.0 * arc * progress * (1.0 - progress))
		if marker.mesh in [_tower_arrow, _bolt]:
			var tangent := end - start + Vector3.UP * (4.0 * arc * (1.0 - 2.0 * progress))
			if Vector2(tangent.x, tangent.z).length_squared() > 0.01:
				marker.look_at(marker.position + tangent, Vector3.UP, true)
	for id in _projectiles.keys():
		if not active.has(id):
			_projectiles[id].queue_free()
			_projectiles.erase(id)


func _make_ring() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 48:
		var a := Vector3(cos(TAU * i / 48.0), 0.0, sin(TAU * i / 48.0))
		var b := Vector3(cos(TAU * (i + 1) / 48.0), 0.0, sin(TAU * (i + 1) / 48.0))
		for vertex in [a, b, a * 0.89, b, b * 0.89, a * 0.89]:
			tool.add_vertex(vertex)
	return tool.commit()


func _flat(color: Color, translucent: bool) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	if translucent:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _sync_construction(world, delta: float) -> void:
	# A build order already owns completed structures in the simulation.
	var queued := {}
	for worker: Actor in world.actors.values():
		if worker.order != "build":
			continue
		for id in worker.build_sites:
			queued[id] = true
			if world.actors.has(id) and not _construction.has(id):
				_construction[id] = {"progress": 0.0, "started": false}
	for id in _construction.keys():
		if not world.actors.has(id):
			_construction.erase(id)
			continue
		var entry: Dictionary = _construction[id]
		var site: Actor = world.actors[id]
		entry.started = entry.started or not queued.has(id)
		entry.progress = minf(1.0, entry.progress + delta * (1.0 if entry.started else 0.0))
		if not actors.has(id):
			_add_actor(site)
		var view: Dictionary = actors[id]
		if not entry.has("frame") and entry.progress < 1.0:
			entry.frame = _vfx.build_frame(view.root, view.radius, view.height)
		view.model.position.y = -view.height * 0.83 * (1.0 - smoothstep(0.0, 1.0, entry.progress))
		if entry.has("frame"):
			entry.frame.scale.y = lerpf(0.45, 1.0, entry.progress)
		if entry.progress >= 1.0:
			if entry.has("frame"):
				entry.frame.queue_free()
			_construction.erase(id)


func _work_target(actor: Actor, view: Dictionary, travel: float, delta: float) -> Actor:
	if actor.kind != "peasant" and actor.kind != "fishing_boat":
		return null
	var world = game.world
	var target: Actor
	var reach := 1.2
	match actor.order:
		"gather":
			target = world.actors.get(actor.source)
			if not target or target.supply <= 0 or actor.carry >= 10:
				return null
			reach = 1.12 if target.kind == "wheat_farm" else 0.75
		"repair":
			target = world.actors.get(actor.target)
			if not target or target.hp >= target.max_hp:
				return null
		"build", "idle":
			if actor.order == "build" and not actor.build_sites.is_empty():
				view.build_target = actor.build_sites.front()
			target = world.actors.get(view.build_target)
			reach = 1.25
		_:
			view.build_target = 0
			return null
	if actor.order in ["build", "idle"] and target:
		if not _construction.has(target.id):
			view.build_target = 0
			return null
		if actor.position.distance_to(target.position) <= target.radius() + reach:
			_construction[target.id].started = true
			return target
	if target and actor.position.distance_to(target.position) <= target.radius() + reach \
			and travel <= float(actor.definition.speed) * delta * 0.20:
		return target
	return null


func _work_kind(worker: Actor, target: Actor) -> String:
	if not target:
		return ""
	if worker.order != "gather":
		return "hammer"
	if target.kind == "fish_shoal":
		return "fish"
	if target.kind == "wheat_farm":
		return "harvest"
	return "mine" if target.resource in ["Gold", "Metal"] else "chop"


func _work_impact(worker: Actor, target: Actor) -> void:
	var direction := target.position.direction_to(worker.position)
	var forward := Vector3(direction.x, 0.0, direction.y)
	if target.kind == "fish_shoal":
		var hull: Node3D = actors[worker.id].root
		_vfx.fishing_splash(hull.global_position - forward * 0.85, -forward)
		return
	var at := _actor_position(target) + forward * (target.radius() + 0.24) + Vector3.UP * 0.75
	var resource := target.resource if worker.order == "gather" else ""
	_vfx.work_burst(at, forward, resource)
	if resource == "Wood" and actors.has(target.id):
		_vfx.wobble(actors[target.id].model)


func _sync_cargo(actor: Actor, view: Dictionary) -> void:
	if actor.carry <= 0:
		if view.has("cargo"):
			view.cargo.queue_free()
			view.erase("cargo")
		return
	if view.get("cargo_resource") == actor.resource and view.has("cargo"):
		return
	if view.has("cargo"):
		view.cargo.queue_free()
	view.cargo_resource = actor.resource
	view.cargo = _vfx.cargo_bundle(view.model, actor.resource, view.height)


func _set_hit_flash(model: Node3D, active: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_overlay = _flash_material if active else null
