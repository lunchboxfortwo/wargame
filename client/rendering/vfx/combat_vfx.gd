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
    var sparks := _particles(_soft_mesh(true), 16 if siege else 5, 0.38,
        direction + Vector3.UP * 0.75, 64.0, Vector2(1.4, 4.1), Vector2(0.12, 0.35),
        [Color(1.0, 0.95, 0.56), Color(1.0, 0.46, 0.12), Color(1.0, 0.24, 0.04, 0.0)],
        Vector3(0.0, -2.0, 0.0), 0.11)
    sparks.explosiveness = 1.0
    _play_burst(sparks, at)
    if siege:
        wall_impact(at, direction)


func samurai_slash(at: Vector3, forward: Vector3, tint := Color(0.44, 0.92, 0.84)) -> void:
    var surface := PlaneMesh.new()
    surface.size = Vector2(2.85, 2.60)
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
