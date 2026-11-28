extends RefCounted

const PATH := "user://wargame_prefs.cfg"
const DEFAULT_SERVER := "http://127.0.0.1:8080"


static func load_values(path := PATH) -> Dictionary:
	var config := ConfigFile.new()
	config.load(path)
	return {
		"nickname": config.get_value("online", "nickname", "Player"),
		"server": config.get_value("online", "server", DEFAULT_SERVER),
		"muted": config.get_value("audio", "muted", false),
	}


static func save_online(nickname: String, server: String, path := PATH) -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("online", "nickname", nickname)
	config.set_value("online", "server", server)
	return config.save(path)


static func save_muted(muted: bool, path := PATH) -> Error:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value("audio", "muted", muted)
	return config.save(path)
