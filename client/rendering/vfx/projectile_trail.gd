extends MeshInstance3D
## A short world-space ribbon that ages out after the projectile is freed.

const MAX_SAMPLES := 13
const SAMPLE_DISTANCE := 0.018
const LIFETIME := 0.22

var projectile: Node3D
var tint: Color
var width: float
var _ribbon := ImmediateMesh.new()
var _points: Array[Vector3] = []
var _timestamps: Array[float] = []
var _time := 0.0


func _ready() -> void:
    top_level = true
    global_transform = Transform3D.IDENTITY
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    mesh = _ribbon
    var trail_material := StandardMaterial3D.new()
    trail_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    trail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    trail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
    trail_material.vertex_color_use_as_albedo = true
    material_override = trail_material


func _process(delta: float) -> void:
    _time += delta
    var following := is_instance_valid(projectile) and projectile.is_inside_tree()
    if following:
        var point := projectile.global_position
        if _points.is_empty() or _points.back().distance_squared_to(point) >= SAMPLE_DISTANCE * SAMPLE_DISTANCE:
            _points.append(point)
            _timestamps.append(_time)
    while not _timestamps.is_empty() and (_time - _timestamps.front() > LIFETIME or _timestamps.size() > MAX_SAMPLES):
        _timestamps.pop_front()
        _points.pop_front()

    _ribbon.clear_surfaces()
    if _points.is_empty() and not following:
        queue_free()
        return
    if _points.size() < 2:
        return

    var camera := get_viewport().get_camera_3d()
    var last := _points.size() - 1
    _ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
    for i in _points.size():
        var tangent := _points[mini(last, i + 1)] - _points[maxi(0, i - 1)]
        if tangent.is_zero_approx():
            tangent = _points[i] - _points[maxi(0, i - 1)]
        var point := _points[i]
        var view := Vector3.UP
        if is_instance_valid(camera):
            view = camera.global_basis.z
            if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
                view = camera.global_position - point
        var across := tangent.cross(view.normalized())
        if across.is_zero_approx():
            across = tangent.cross(Vector3.RIGHT if absf(tangent.normalized().x) < 0.8 else Vector3.UP)
        var freshness := clampf(1.0 - (_time - _timestamps[i]) / LIFETIME, 0.0, 1.0)
        var offset := across.normalized() * width * (0.22 + freshness * 0.78)
        var color := Color(tint, tint.a * freshness * freshness)
        _ribbon.surface_set_color(color)
        _ribbon.surface_add_vertex(point - offset)
        _ribbon.surface_set_color(color)
        _ribbon.surface_add_vertex(point + offset)
    _ribbon.surface_end()
