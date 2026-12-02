extends RefCounted

const PATH := "user://wargame_prefs.cfg"
const DEFAULT_SERVER := "http://127.0.0.1:8080"


static func load_values(path := PATH, default_server := DEFAULT_SERVER) -> Dictionary:
	var config := ConfigFile.new()
	config.load(path)
	return {
		"nickname": config.get_value("online", "nickname", "Player"),
		"server": config.get_value("online", "server", default_server),
		"muted": config.get_value("audio", "muted", false),
		"music_enabled": config.get_value("audio", "music_enabled", true),
	}


static func save_online(nickname: String, server: String, path := PATH) -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("online", "nickname", nickname)
	config.set_value("online", "server", server)
	return config.save(path)


static func save_muted(muted: bool, path := PATH) -> Error:
	return _save_audio("muted", muted, path)


static func save_music_enabled(enabled: bool, path := PATH) -> Error:
	return _save_audio("music_enabled", enabled, path)


static func _save_audio(key: String, value: bool, path: String) -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("audio", key, value)
	return config.save(path)
