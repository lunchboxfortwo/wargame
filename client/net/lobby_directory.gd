extends RefCounted


static func server_url(value: String) -> String:
	var url := value.strip_edges()
	if not url.contains("://"):
		url = "http://" + url
	if not url.begins_with("http://") and not url.begins_with("https://"):
		return ""
	var authority := url.get_slice("://", 1).get_slice("/", 0)
	if authority.is_empty() or url.contains("?") or url.contains("#") or url.contains("@") or url.contains(" "):
		return ""
	return url.rstrip("/")


static func health(parent: Node, base: String) -> Dictionary:
	return await _request(parent, base + "/health")


static func list_rooms(parent: Node, base: String, code := "") -> Dictionary:
	var suffix := "" if code.is_empty() else "?code=" + code.to_upper().uri_encode()
	return await _request(parent, base + "/api/lobbies" + suffix)


static func create_room(parent: Node, base: String, settings: Dictionary) -> Dictionary:
	return await _request(parent, base + "/api/lobbies", HTTPClient.METHOD_POST, JSON.stringify(settings))


static func _request(parent: Node, url: String, method := HTTPClient.METHOD_GET, body := "") -> Dictionary:
	var request := HTTPRequest.new()
	request.timeout = 5.0
	request.body_size_limit = 256 * 1024
	parent.add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json"]) if not body.is_empty() else PackedStringArray()
	if request.request(url, headers, method, body) != OK:
		request.queue_free()
		return {"error": "invalid_url"}
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "server_unreachable"}
	var parsed: Variant = JSON.parse_string(response[3].get_string_from_utf8())
	return parsed if parsed is Dictionary else {"error": "invalid_response"}
