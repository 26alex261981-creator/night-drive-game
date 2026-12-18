extends SceneTree

const ROUTE_PATH := "res://tracks/nakhodka/route_simplified.geojson"
const ANCHORS_PATH := "res://tracks/nakhodka/anchors.txt"
const EARTH_RADIUS_M := 6371000.0

func _initialize() -> void:
	var file := FileAccess.open(ROUTE_PATH, FileAccess.READ)
	if file == null:
		_fail("Bundled real-road route is missing.")
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("Canonical route GeoJSON is invalid.")
		return
	var features: Array = parsed.get("features", [])
	if features.is_empty():
		_fail("Canonical route contains no feature.")
		return
	var feature: Dictionary = features[0]
	var properties: Dictionary = feature.get("properties", {})
	var coordinates: Array = feature.get("geometry", {}).get("coordinates", [])
	if properties.get("kind", "") != "route_centerline" or coordinates.size() < 2:
		_fail("Canonical route centerline is missing or too short.")
		return
	var source := str(properties.get("source", ""))
	if source != "OpenStreetMap road graph (bundled snapshot)":
		_fail("Unexpected route source: " + source)
		return

	var total := 0.0
	var max_step := 0.0
	var min_step := INF
	for i in range(1, coordinates.size()):
		var step := _distance_m(coordinates[i - 1], coordinates[i])
		total += step
		max_step = maxf(max_step, step)
		min_step = minf(min_step, step)
	var mean_step := total / float(coordinates.size() - 1)
	if min_step < 0.01:
		_fail("Route has duplicate/near-duplicate source vertices.")
		return
	if mean_step > 50.0 or max_step > 150.0:
		_fail("Route density rejected: mean %.2f m, max %.2f m." % [mean_step, max_step])
		return

	var anchors_file := FileAccess.open(ANCHORS_PATH, FileAccess.READ)
	if anchors_file == null:
		_fail("Original anchor file is missing.")
		return
	var anchors: Array[Vector2] = []
	for row in anchors_file.get_as_text().split("\n", false):
		var trimmed := row.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("#"):
			continue
		var values := trimmed.split(",")
		if values.size() != 2:
			_fail("Malformed anchor row: " + trimmed)
			return
		anchors.append(Vector2(float(values[1]), float(values[0])))
	if anchors.size() != 41 or int(properties.get("anchor_count", 0)) != 41:
		_fail("Expected 41 original anchors, got %d." % anchors.size())
		return

	var origin := Vector2(float(coordinates[0][0]), float(coordinates[0][1]))
	var max_offset := 0.0
	for anchor in anchors:
		var p := _local_xy(anchor, origin)
		var nearest := INF
		for i in range(coordinates.size() - 1):
			var a := _local_xy(Vector2(float(coordinates[i][0]), float(coordinates[i][1])), origin)
			var b := _local_xy(Vector2(float(coordinates[i + 1][0]), float(coordinates[i + 1][1])), origin)
			nearest = minf(nearest, _point_segment_distance(p, a, b))
		max_offset = maxf(max_offset, nearest)
	if max_offset > 15.0:
		_fail("Anchor deviation exceeds 15 m: %.3f m." % max_offset)
		return

	if absf(float(properties.get("distance_m", -1.0)) - total) > 1.0:
		_fail("Distance metadata does not match route coordinates.")
		return
	if absf(float(properties.get("mean_step_m", -1.0)) - mean_step) > 0.05:
		_fail("Mean-step metadata does not match route coordinates.")
		return
	if absf(float(properties.get("max_step_m", -1.0)) - max_step) > 0.05:
		_fail("Maximum-step metadata does not match route coordinates.")
		return
	if coordinates.size() != int(properties.get("vertex_count", -1)):
		_fail("Vertex-count metadata does not match route coordinates.")
		return
	print("Verified offline Nakhodka route: %d vertices, %.1f m, mean %.2f m, max %.2f m, min %.2f m, anchor deviation %.3f m." % [coordinates.size(), total, mean_step, max_step, min_step, max_offset])
	quit(0)

func _local_xy(point: Vector2, origin: Vector2) -> Vector2:
	return Vector2(deg_to_rad(point.x-origin.x)*EARTH_RADIUS_M*cos(deg_to_rad(origin.y)),
		deg_to_rad(point.y-origin.y)*EARTH_RADIUS_M)

func _point_segment_distance(point: Vector2, a: Vector2, b: Vector2) -> float:
	var segment := b-a
	var denominator := segment.length_squared()
	var t := 0.0 if denominator <= 0.000001 else clampf((point-a).dot(segment)/denominator,0.0,1.0)
	return point.distance_to(a+segment*t)

func _distance_m(a: Array, b: Array) -> float:
	var lat_a := deg_to_rad(float(a[1]))
	var lat_b := deg_to_rad(float(b[1]))
	var delta_lat := deg_to_rad(float(b[1])-float(a[1]))
	var delta_lon := deg_to_rad(float(b[0])-float(a[0]))
	var h := pow(sin(delta_lat*0.5),2.0)+cos(lat_a)*cos(lat_b)*pow(sin(delta_lon*0.5),2.0)
	return EARTH_RADIUS_M*2.0*asin(sqrt(clampf(h,0.0,1.0)))

func _fail(message: String) -> void:
	push_error("ROUTE VALIDATION FAILED: "+message)
	quit(1)
