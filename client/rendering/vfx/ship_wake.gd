extends MeshInstance3D
## Anchored at the stern socket and kept parallel to the water surface.

const WAKE_SHADER = preload("wake.gdshader")

var ship: Node3D
var anchor: Node3D
var width := 1.7
var length := 3.2
var _previous := Vector3.ZERO
var _speed := 0.0
var _phase := 0.0
var _foam: ShaderMaterial


func _ready() -> void:
    top_level = true
    cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var plane := PlaneMesh.new()
    plane.size = Vector2(width, length)
    plane.center_offset = Vector3(0.0, 0.0, -length * 0.49)
    mesh = plane
    _foam = ShaderMaterial.new()
    _foam.shader = WAKE_SHADER
    material_override = _foam
    _previous = anchor.global_position
    global_position = _previous


func _process(delta: float) -> void:
    if not is_instance_valid(ship) or not is_instance_valid(anchor):
        queue_free()
        return
    var point := anchor.global_position
    var heading := ship.global_basis.z
    heading.y = 0.0
    if heading.is_zero_approx():
        heading = Vector3.FORWARD
    global_transform = Transform3D(Basis.looking_at(heading, Vector3.UP, true), point)
    var travel := point - _previous
    _previous = point
    travel.y = 0.0
    var target := clampf(travel.length() / maxf(delta, 0.001) / 3.1, 0.0, 1.0)
    _speed = lerpf(_speed, target, 1.0 - exp(-delta * 8.0))
    _phase = fposmod(_phase + delta * (0.27 + _speed * 1.55), 100.0)
    _foam.set_shader_parameter("speed", _speed)
    _foam.set_shader_parameter("phase", _phase)
