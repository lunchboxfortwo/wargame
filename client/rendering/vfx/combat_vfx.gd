class_name WargameCombatVfx
extends Node3D
## Add this node to the active world. Invoke these effects from presentation events.
## Positions and directions passed to bursts and slashes are in world coordinates.
## The model manifest lists optional MuzzleFX, DamageFX, WakeFX and ProjectileFX nodes.

const TRAIL = preload("projectile_trail.gd")
const SHIP_WAKE = preload("ship_wake.gd")
const PARTICLE_SHADER = preload("soft_particle.gdshader")
const SLASH_SHADER = preload("slash.gdshader")
const DAMAGE_NODE := "WargameDamageFX"
const WAKE_NODE := "WargameWakeFX"

var _puff_mesh: QuadMesh
var _flame_mesh: QuadMesh
var _chip_mesh: BoxMesh


func track_projectile(projectile: Node3D, tint := Color(1.0, 0.84, 0.49), width := 0.044) -> Node3D:
    var trail := TRAIL.new()
    trail.projectile = projectile
    trail.tint = tint
    trail.width = width
    add_child(trail)
    return trail


func bombard_fire(at: Vector3, forward: Vector3) -> void:
    var flash := _particles(_soft_mesh(true), 8, 0.19, forward, 35.0, Vector2(3.6, 8.0),
        Vector2(0.31, 0.69), [Color(1, 0.96, 0.55), Color(1, 0.48, 0.10, 0.9), Color(1, 0.17, 0.04, 0)],
        Vector3(0.0, 0.4, 0.0), 0.045)
    flash.explosiveness = 1.0
    _play_burst(flash, at)

    var smoke := _particles(_soft_mesh(false), 15, 1.05, forward + Vector3.UP * 0.29, 37.0,
        Vector2(0.65, 2.5), Vector2(0.31, 0.59),
        [Color(0.28, 0.24, 0.20, 0.78), Color(0.56, 0.52, 0.45, 0.46), Color(0.63, 0.59, 0.54, 0)],
        Vector3(0.0, 1.05, 0.0), 0.09)
    smoke.scale_amount_curve = _curve(0.64, 1.18, 1.94)
    smoke.explosiveness = 0.92
    _play_burst(smoke, at)


func light_beacon(anchor: Node3D) -> void:
    var flame := _particles(_soft_mesh(true), 12, 0.60, Vector3.UP, 16.0,
        Vector2(0.36, 0.86), Vector2(0.23, 0.53),
        [Color(1, 0.91, 0.42), Color(1, 0.39, 0.06, 0.9), Color(0.97, 0.18, 0.02, 0)],
        Vector3.UP * 1.1, 0.12)
    anchor.add_child(flame)
    flame.emitting = true


func fire_arrow_burst(at: Vector3, direction: Vector3) -> void:
    var embers := _particles(_soft_mesh(true), 8, 0.42, direction, 42.0, Vector2(0.9, 2.8),
        Vector2(0.15, 0.28), [Color(1, 0.87, 0.36), Color(1, 0.36, 0.06, 0.94), Color(1, 0.17, 0.02, 0)],
        Vector3.UP * 0.8, 0.12)
    embers.explosiveness = 1.0
    _play_burst(embers, at)


func wall_impact(at: Vector3, outward_normal: Vector3) -> void:
    var direction := outward_normal + Vector3.UP * 0.6
    var debris := _particles(_stone_mesh(), 16, 0.75, direction, 56.0, Vector2(1.1, 3.8),
        Vector2(0.57, 1.28),
        [Color(0.77, 0.69, 0.53), Color(0.57, 0.51, 0.43), Color(0.49, 0.43, 0.37, 0)],
        Vector3(0.0, -8.4, 0.0), 0.13)
    debris.angular_velocity_min = -330.0
    debris.angular_velocity_max = 330.0
    debris.angle_min = -155.0
    debris.angle_max = 155.0
    debris.explosiveness = 1.0
    _play_burst(debris, at)

    var dust := _particles(_soft_mesh(false), 11, 0.73, direction, 64.0, Vector2(0.43, 1.45),
        Vector2(0.23, 0.49),
        [Color(0.64, 0.53, 0.40, 0.8), Color(0.74, 0.64, 0.52, 0.42), Color(0.75, 0.64, 0.54, 0)],
        Vector3(0.0, 0.42, 0.0), 0.25)
    dust.scale_amount_curve = _curve(0.46, 1.12, 1.65)
    dust.explosiveness = 0.96
    _play_burst(dust, at)


func impact_sparks(at: Vector3, direction: Vector3, siege: bool) -> void:
    var sparks := _particles(_soft_mesh(true), 16 if siege else 9, 0.38,
        direction + Vector3.UP * 0.75, 64.0, Vector2(1.4, 4.1), Vector2(0.20, 0.48),
        [Color(1.0, 0.95, 0.56), Color(1.0, 0.46, 0.12), Color(1.0, 0.24, 0.04, 0.0)],
        Vector3(0.0, -2.0, 0.0), 0.11)
    sparks.explosiveness = 1.0
    _play_burst(sparks, at)
    if siege:
        wall_impact(at, direction)


func _slash(at: Vector3, forward: Vector3, tint: Color, size: Vector2) -> void:
    var surface := PlaneMesh.new()
    surface.size = size
    var slash := MeshInstance3D.new()
    slash.mesh = surface
    slash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var shader := ShaderMaterial.new()
    shader.shader = SLASH_SHADER
    shader.set_shader_parameter("tint", tint)
    slash.material_override = shader
    add_child(slash)
    var heading := Vector3(forward.x, 0.0, forward.z).normalized()
    if heading.is_zero_approx():
        heading = Vector3.BACK
    slash.global_transform = Transform3D(Basis.looking_at(heading, Vector3.UP, true), at)
    slash.rotate_object_local(Vector3.RIGHT, deg_to_rad(-19.0))
    var tween := slash.create_tween()
    tween.tween_method(func(value: float) -> void: shader.set_shader_parameter("progress", value), 0.0, 1.0, 0.24)
    tween.tween_callback(slash.queue_free)


func update_building_damage(anchor: Node3D, current_hp: float, max_hp: float) -> void:
    var burning := max_hp > 0.0 and current_hp > 0.0 and current_hp < max_hp * 0.30
    var existing := anchor.get_node_or_null(DAMAGE_NODE)
    if not is_instance_valid(existing):
        if not burning:
            return
        existing = Node3D.new()
        existing.name = DAMAGE_NODE
        anchor.add_child(existing)

        var flames := _particles(_soft_mesh(true), 12, 0.73, Vector3.UP, 19.0, Vector2(0.22, 0.76),
            Vector2(0.45, 0.79),
            [Color(1, 0.56, 0.10, 0.85), Color(1, 0.30, 0.043, 0.80), Color(0.91, 0.11, 0.02, 0)],
            Vector3(0.0, 1.35, 0.0), 0.30)
        flames.scale_amount_curve = _curve(0.77, 1.28, 0.26)
        existing.add_child(flames)

        var embers := _particles(_soft_mesh(true), 9, 1.17, Vector3.UP, 29.0, Vector2(0.45, 1.12),
            Vector2(0.05, 0.12),
            [Color(1, 0.86, 0.32), Color(1, 0.43, 0.06, 0.86), Color(0.96, 0.21, 0.02, 0)],
            Vector3(0.0, 0.59, 0.0), 0.20)
        existing.add_child(embers)

        var smoke := _particles(_soft_mesh(false), 11, 1.85, Vector3.UP, 20.0,
            Vector2(0.52, 1.2), Vector2(0.44, 0.75),
            [Color(0.29, 0.23, 0.18, 0.68), Color(0.37, 0.34, 0.31, 0.45), Color(0.46, 0.42, 0.39, 0)],
            Vector3(0.0, 0.6, 0.0), 0.19)
        smoke.position.y = 0.35
        smoke.scale_amount_curve = _curve(0.70, 1.28, 1.9)
        existing.add_child(smoke)
    for child in existing.get_children():
        var emitter := child as CPUParticles3D
        emitter.emitting = burning


func attach_ship_wake(ship: Node3D, stern: Node3D, width := 1.7, length := 3.2) -> Node3D:
    var existing := stern.get_node_or_null(WAKE_NODE) as Node3D
    if is_instance_valid(existing):
        return existing
    var wake := SHIP_WAKE.new()
    wake.name = WAKE_NODE
    wake.ship = ship
    wake.anchor = stern
    wake.width = width
    wake.length = length
    stern.add_child(wake)
    return wake


func _soft_mesh(flame: bool) -> QuadMesh:
    var cached := _flame_mesh if flame else _puff_mesh
    if is_instance_valid(cached):
        return cached
    var quad := QuadMesh.new()
    quad.size = Vector2(0.78, 1.16) if flame else Vector2.ONE
    var shader := ShaderMaterial.new()
    shader.shader = PARTICLE_SHADER
    shader.set_shader_parameter("flame", flame)
    quad.material = shader
    if flame:
        _flame_mesh = quad
    else:
        _puff_mesh = quad
    return quad


func _stone_mesh() -> BoxMesh:
    if not is_instance_valid(_chip_mesh):
        _chip_mesh = BoxMesh.new()
        _chip_mesh.size = Vector3(0.14, 0.11, 0.12)
        var stone := StandardMaterial3D.new()
        stone.vertex_color_use_as_albedo = true
        stone.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        stone.roughness = 0.95
        _chip_mesh.material = stone
    return _chip_mesh


func _particles(shape: Mesh, count: int, duration: float, direction: Vector3, spread: float,
        velocity: Vector2, scale: Vector2, colors: Array[Color], gravity: Vector3,
        radius: float) -> CPUParticles3D:
    var emitter := CPUParticles3D.new()
    emitter.emitting = false
    emitter.mesh = shape
    emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    emitter.amount = count
    emitter.lifetime = duration
    emitter.fixed_fps = 30
    emitter.direction = direction.normalized() if not direction.is_zero_approx() else Vector3.UP
    emitter.spread = spread
    emitter.gravity = gravity
    emitter.initial_velocity_min = velocity.x
    emitter.initial_velocity_max = velocity.y
    emitter.scale_amount_min = scale.x
    emitter.scale_amount_max = scale.y
    emitter.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
    emitter.emission_sphere_radius = radius
    var gradient := Gradient.new()
    gradient.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
    gradient.colors = PackedColorArray(colors)
    emitter.color_ramp = gradient
    return emitter


func _curve(start: float, middle: float, end: float) -> Curve:
    var curve := Curve.new()
    curve.max_value = 2.0
    curve.add_point(Vector2(0.0, start))
    curve.add_point(Vector2(0.42, middle))
    curve.add_point(Vector2(1.0, end))
    return curve


func _play_burst(emitter: CPUParticles3D, at: Vector3) -> void:
    emitter.one_shot = true
    add_child(emitter)
    emitter.global_position = at
    emitter.finished.connect(emitter.queue_free)
    emitter.emitting = true


func prop(parent: Node3D, shape: Mesh, at: Vector3) -> MeshInstance3D:
    var marker := MeshInstance3D.new()
    marker.mesh = shape
    marker.position = at
    marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    parent.add_child(marker)
    return marker


func weapon_arc(at: Vector3, forward: Vector3, kind: String, impact: Vector3) -> void:
    match kind:
        "battering_ram", "ironclad_ram":
            var ring := TorusMesh.new()
            ring.inner_radius = 0.76
            ring.outer_radius = 1.05
            ring.rings = 16
            ring.ring_segments = 6
            var center := at + forward * 1.1
            center.y -= 0.62
            _streak(ring, center, 0.0, Color("#f4bf82"), Vector3(2.1, 0.30, 2.1))
            work_burst(impact, -forward, "Wood")
            _chip_burst(impact, -forward, Color("#a99d8a"), 5)
            dust(center, 1.65)
        "spearman", "light_cavalry", "heavy_knight":
            var lance := CylinderMesh.new()
            lance.radial_segments = 5
            lance.top_radius = 0.0
            lance.bottom_radius = 0.17
            lance.height = 2.9
            var flash := _streak(lance, at + forward * 1.24, atan2(forward.x, forward.z),
                Color("#d8f8ff"), Vector3(0.18, 1.45, 0.18))
            flash.rotate_object_local(Vector3.RIGHT, PI * 0.5)
        "teutonic_knight":
            _slash(at + forward * 0.44, forward, Color("#ffd466"), Vector2(4.2, 3.45))
        "samurai":
            _slash(at + forward * 0.32, forward, Color("#66ffff"), Vector2(3.65, 3.25))
        _:
            _slash(at + forward * 0.33, forward, Color("#b9dcff"), Vector2(3.65, 3.05))


func _streak(shape: Mesh, at: Vector3, yaw: float, tint: Color, growth: Vector3) -> MeshInstance3D:
    var marker := prop(self, shape, to_local(at))
    marker.rotation.y = yaw
    var material := _material(tint)
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    marker.material_override = material
    var tween := marker.create_tween().set_parallel()
    tween.tween_property(marker, "scale", growth, 0.23)
    tween.tween_property(material, "albedo_color:a", 0.0, 0.23)
    tween.chain().tween_callback(marker.queue_free)
    return marker


func dust(at: Vector3, size := 1.0) -> void:
    if DisplayServer.get_name() == "headless":
        return
    var puff := _particles(_soft_mesh(false), 4, 0.43, Vector3.UP, 72.0,
        Vector2(0.45, 1.5), Vector2(0.26, 0.52) * size,
        [Color("#ccab8399"), Color("#c5a28166"), Color("#d5b69500")], Vector3.UP * 0.14, 0.18 * size)
    puff.explosiveness = 1.0
    puff.scale_amount_curve = _curve(0.5, 1.25, 1.8)
    _play_burst(puff, at)


func work_burst(at: Vector3, direction: Vector3, resource: String) -> void:
    if DisplayServer.get_name() == "headless":
        return
    var tint: Color = {
        "Wood": Color("#edb167"), "Gold": Color("#ffd857"), "Metal": Color("#abdeff"),
        "Food": Color("#e3cd62"), "": Color("#ffda96"),
    }.get(resource, Color.WHEAT)
    if resource in ["Gold", "Metal"]:
        _chip_burst(at, direction, Color("#918b86"), 4)
    var chips := resource in ["Wood", "Food"]
    var burst := _particles(_stone_mesh() if chips else _soft_mesh(true), 8, 0.42,
        direction + Vector3.UP * 1.1, 80.0 if resource == "Food" else 55.0, Vector2(2.0, 4.3),
        Vector2(0.85, 1.65) if chips else Vector2(0.24, 0.49),
        [tint.lightened(0.46), tint, Color(tint, 0.0)], Vector3.DOWN * 7.4, 0.14)
    burst.explosiveness = 1.0
    burst.angular_velocity_min = -220.0
    burst.angular_velocity_max = 220.0
    _play_burst(burst, at)
    if resource in ["Wood", ""]:
        dust(at, 0.72)


func _chip_burst(at: Vector3, direction: Vector3, tint: Color, count: int) -> void:
    if DisplayServer.get_name() == "headless":
        return
    var chips := _particles(_stone_mesh(), count, 0.52, direction + Vector3.UP, 56.0,
        Vector2(1.8, 3.7), Vector2(0.64, 1.21),
        [tint.lightened(0.38), tint, Color(tint, 0.0)], Vector3.DOWN * 7.4, 0.15)
    chips.explosiveness = 1.0
    chips.angular_velocity_min = -200.0
    chips.angular_velocity_max = 200.0
    _play_burst(chips, at)


func fishing_splash(at: Vector3, direction: Vector3) -> void:
    if DisplayServer.get_name() == "headless":
        return
    var spray := _particles(_soft_mesh(false), 8, 0.40, direction + Vector3.UP * 1.4,
        38.0, Vector2(2.0, 3.9), Vector2(0.14, 0.32),
        [Color("#e4ffff"), Color("#72d6ffcc"), Color("#72d6ff00")], Vector3.DOWN * 8.0, 0.26)
    spray.explosiveness = 1.0
    _play_burst(spray, at)


func wobble(model: Node3D) -> void:
    var running: Tween = model.get_meta("chop_wobble", null) if model.has_meta("chop_wobble") else null
    if running and running.is_running():
        running.kill()
    var sway := model.create_tween()
    model.set_meta("chop_wobble", sway)
    sway.tween_property(model, "rotation:z", 0.105, 0.06)
    sway.tween_property(model, "rotation:z", -0.06, 0.09)
    sway.tween_property(model, "rotation:z", 0.0, 0.14)


func fall(root: Node3D, model: Node3D, unit: bool, height: float) -> void:
    root.reparent(self)
    root.name = "UnitTopple" if unit else "BuildingCollapse"
    dust(root.global_position, 1.4 if unit else 2.7)
    if not unit:
        wall_impact(root.global_position + Vector3.UP * height * 0.45, Vector3.ZERO)
    var fading: Dictionary = {}
    if DisplayServer.get_name() != "headless":
        for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
            mesh.material_overlay = null
            mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            if not mesh.mesh:
                continue
            for surface in mesh.mesh.get_surface_count():
                var source := mesh.get_active_material(surface) as BaseMaterial3D
                if not source:
                    continue
                if not fading.has(source):
                    var fade := source.duplicate() as BaseMaterial3D
                    fade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
                    fading[source] = fade
                mesh.set_surface_override_material(surface, fading[source])
    var tween := root.create_tween().set_parallel()
    tween.tween_property(model, "rotation:z", 1.48 if unit else 0.18, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
    tween.tween_property(model, "position:y", 0.05 if unit else -height, 0.47).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
    for source: BaseMaterial3D in fading:
        tween.tween_property(fading[source], "albedo_color:a", 0.0, 0.20).set_delay(0.35)
    tween.tween_interval(0.55)
    tween.chain()
    tween.tween_callback(root.queue_free)


func build_frame(parent: Node3D, radius: float, height: float) -> Node3D:
    var frame := Node3D.new()
    parent.add_child(frame)
    var span := radius * 0.92
    var rise := maxf(0.48, height * 0.66)
    var wood := _material(Color("#c59259"))
    var post := _box(Vector3(0.14, rise, 0.14), wood)
    var rail := _box(Vector3(span * 2.0, 0.12, 0.14), wood)
    for x in [-span, span]:
        for z in [-span, span]:
            prop(frame, post, Vector3(x, rise * 0.5, z))
        prop(frame, rail, Vector3(x, rise, 0)).rotation.y = PI * 0.5
        prop(frame, rail, Vector3(0, rise, x))
    return frame


func cargo_bundle(parent: Node3D, resource: String, height: float) -> Node3D:
    var bundle := Node3D.new()
    bundle.name = "Cargo"
    bundle.position = Vector3(0, height * 0.73, -0.34)
    parent.add_child(bundle)
    var leather := _material(Color("#835231"))
    match resource:
        "Wood":
            var log := CylinderMesh.new()
            log.radial_segments = 6
            log.top_radius = 0.115
            log.bottom_radius = 0.115
            log.height = 0.86
            log.material = leather
            var cut := CylinderMesh.new()
            cut.radial_segments = 6
            cut.top_radius = 0.092
            cut.bottom_radius = 0.092
            cut.height = 0.025
            cut.material = _material(Color("#efc17d"))
            for point in [Vector2(-0.14, -0.04), Vector2(0.10, -0.04), Vector2(-0.02, 0.17)]:
                prop(bundle, log, Vector3(0, point.x, point.y)).rotation.z = PI * 0.5
                for end in [-0.43, 0.43]:
                    prop(bundle, cut, Vector3(end, point.x, point.y)).rotation.z = PI * 0.5
        "Gold":
            var sack := SphereMesh.new()
            sack.radius = 0.31
            sack.height = 0.62
            sack.radial_segments = 7
            sack.rings = 3
            sack.material = leather
            prop(bundle, sack, Vector3.ZERO)
            var nugget := _box(Vector3(0.17, 0.15, 0.19), _material(Color("#ffcc42")))
            for x in [-0.13, 0.04, 0.19]:
                prop(bundle, nugget, Vector3(x, 0.22, -0.11)).rotation.z = x * 3.2
        "Metal":
            var bar := _box(Vector3(0.62, 0.15, 0.17), _material(Color("#abcde3")))
            for n in 3:
                prop(bundle, bar, Vector3(0, n * 0.13 - 0.12, -0.12)).rotation.z = n * 0.08
        "Food":
            var stalk := _box(Vector3(0.035, 0.68, 0.045), _material(Color("#dec06b")))
            var ear := _box(Vector3(0.10, 0.21, 0.105), _material(Color("#ffdd73")))
            for n in 6:
                var x := (n - 2.5) * 0.092
                prop(bundle, stalk, Vector3(x * 0.53, 0, -0.13)).rotation.z = -x
                prop(bundle, ear, Vector3(x, 0.36 - absf(x) * 0.38, -0.13)).rotation.z = -x
            prop(bundle, _box(Vector3(0.38, 0.09, 0.16), leather), Vector3(0, 0.02, -0.14))
    return bundle


func _material(tint: Color) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = tint
    material.roughness = 0.86
    return material


func _box(size: Vector3, material: Material) -> BoxMesh:
    var shape := BoxMesh.new()
    shape.size = size
    shape.material = material
    return shape
