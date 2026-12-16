extends SceneTree

func _initialize() -> void:
	var file := FileAccess.open("res://data/route-centerline.geojson", FileAccess.READ)
	if file == null:
		push_error("Canonical route file is missing.")
		quit(1)
		return

	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Canonical route GeoJSON is invalid.")
		quit(1)
		return

	var centerline_count := 0
	var control_point_count := 0
	for feature in parsed.get("features", []):
		var kind: String = str(feature.get("properties", {}).get("kind", ""))
		if kind == "route_centerline":
			centerline_count = feature.get("geometry", {}).get("coordinates", []).size()
		elif kind == "yandex_control_point":
			control_point_count += 1

	if centerline_count != 261 or control_point_count != 41:
		push_error("Route validation failed: centerline=%d, control points=%d" % [centerline_count, control_point_count])
		quit(1)
		return

	print("Route validation OK: %d centerline vertices, %d Yandex control points." % [centerline_count, control_point_count])
	quit(0)
