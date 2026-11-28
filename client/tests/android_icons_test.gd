extends SceneTree

const ICONS := {
	"icon": ["wargame-icon-192.png", [192, 144, 96, 72, 48, 192]],
	"icon_foreground": ["wargame-icon-fg.png", [432, 324, 216, 162, 108, 432]],
	"icon_background": ["wargame-icon-bg.png", [432, 324, 216, 162, 108, 432]],
}
const DENSITIES := ["-xxxhdpi-v4", "-xxhdpi-v4", "-xhdpi-v4", "-hdpi-v4", "-mdpi-v4", ""]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var apk := ZIPReader.new()
	if args.size() != 1 or apk.open(args[0]) != OK:
		push_error("Pass the exported Android APK after --.")
		quit(1)
		return
	var error := _check(apk)
	apk.close()
	if not error.is_empty():
		push_error(error)
		quit(1)
		return
	print("Verified Wargame's packaged launcher icons and splash.")
	quit()


func _check(apk: ZIPReader) -> String:
	for name: String in ICONS:
		var path: String = "res://assets/" + ICONS[name][0]
		var dimensions: Array = ICONS[name][1]
		# The Android exporter reads the imported texture before resizing it.
		var texture := load(path) as Texture2D
		if texture == null:
			return "Could not load the source icon: " + path
		var source := texture.get_image()
		if source.get_size() != Vector2i(dimensions[0], dimensions[0]):
			return "Unexpected source icon dimensions: " + path
		if name == "icon_foreground":
			if not _fits_safe_circle(source):
				return "The adaptive foreground exceeds the Android icon safe circle."
			if apk.read_file("res/drawable/splash_icon.webp") != source.save_webp_to_buffer():
				return "The Android system splash does not match the adaptive foreground."
		for index in DENSITIES.size():
			var exported := "res/mipmap%s/%s.webp" % [DENSITIES[index], name]
			var expected := source.duplicate() as Image
			var side: int = dimensions[index]
			if expected.get_width() != side:
				expected.resize(side, side, Image.INTERPOLATE_LANCZOS)
			# Godot's Android exporter encodes launcher PNGs as lossless WebP.
			if apk.read_file(exported) != expected.save_webp_to_buffer():
				return "The APK icon does not match its source: " + exported
	for file in ["wargame-icon.png", "wargame-splash.png"]:
		var original := FileAccess.get_file_as_bytes("res://assets/" + file)
		if original.is_empty() or apk.read_file("assets/assets/" + file) != original:
			return "The APK is missing the original image: " + file
	return ""


func _fits_safe_circle(image: Image) -> bool:
	# Android reserves a centered 66 dp circle inside the 108 dp layer.
	var center := Vector2(image.get_size()) / 2.0 - Vector2(0.5, 0.5)
	var radius := image.get_width() * 33.0 / 108.0
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).a > 0.0 and center.distance_squared_to(Vector2(x, y)) > radius * radius:
				return false
	return true
