extends Control

const FONT := preload("res://assets/fonts/DMSans.ttf")
const RESOURCE_COLORS := {
	"Food": Color("#ffcf81"), "Wood": Color("#c0ef9c"),
	"Metal": Color("#c2e9fa"), "Gold": Color("#ffdc82"),
}

var game
var marquee := Rect2()
var _popups: Array[Dictionary] = []


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func deposit(at: Vector3, amount: int, resource: String) -> void:
	_popups.append({"at": at, "amount": amount, "resource": resource, "age": 0.0})


func _process(delta: float) -> void:
	for index in range(_popups.size() - 1, -1, -1):
		_popups[index].age += delta
		if _popups[index].age > 1.35:
			_popups.remove_at(index)
	queue_redraw()


func _draw() -> void:
	if marquee.has_area():
		draw_rect(marquee, Color("#f2d98b38"))
		draw_rect(marquee, Color("#ffe39c"), false, 1.3)
	for id in game.views:
		var actor = game.world.actors.get(id)
		if not actor or actor.faction < 0 or actor.hp == actor.max_hp and not id in game.selected:
			continue
		var at: Vector2 = game.screen_center(id, true)
		var width := 45.0 if actor.is_unit() else 55.0
		var bar := Rect2(at - Vector2(width * 0.5, 2.5), Vector2(width, 5))
		draw_rect(bar.grow(1.5), Color("#141b21e8"))
		draw_rect(bar, Color("#38434b"))
		bar.size.x *= float(actor.hp) / actor.max_hp
		draw_rect(bar, game.map.models.colors[actor.faction].lightened(0.18))
	for popup in _popups:
		var screen: Vector2 = game.camera.unproject_position(popup.at) - Vector2(0.0, popup.age * 27.0)
		var alpha := 1.0 - smoothstep(0.85, 1.35, popup.age)
		var caption := "+%d %s" % [popup.amount, popup.resource]
		var tint: Color = RESOURCE_COLORS[popup.resource]
		screen.x -= FONT.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x * 0.5
		draw_string_outline(FONT, screen, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0.06, 0.09, 0.1, alpha))
		draw_string(FONT, screen, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(tint, alpha))
