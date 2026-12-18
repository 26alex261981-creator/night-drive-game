extends SceneTree

const ROUTE_PATH := "res://tracks/nakhodka/route_simplified.geojson"
const ANCHORS_PATH := "res://tracks/nakhodka/anchors.txt"

func _initialize() -> void:
	var route_file := FileAccess.open(ROUTE_PATH, FileAccess.READ)
	if route_file == null:
		_fail("Validated real-road route is missing: " + ROUTE_PATH)
		return
	var parsed = JSON.parse_string(route_file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("Canonical route GeoJSON is invalid.")
		return
	var features: Array = parsed.get("features", [])
	if features.is_empty():
		_fail("Canonical route GeoJSON contains no features.")
		return
	var feature: Dictionary = features[0]
	var properties: Dictionary = feature.get("properties", {})
	var coordinates: Array = feature.get("geometry", {}).get("coordinates", [])
	if properties.get("kind", "") != "route_centerline" or coordinates.size() < 2:
		_fail("Canonical route centerline is missing or too short.")
		return
	var source := str(properties.get("source", ""))
	if source not in ["Valhalla (chunked)", "OSRM match (chunked)", "OpenStreetMap core API road graph", "Overpass OSM ways"]:
		_fail("Route source is not an approved real-road provider: " + source)
		return
	# Recalculate spacing from the exact coordinates the game will load;
	# do not trust copied source-geometry metadata after simplification.
	var step_sum := 0.0
	var max_step := 0.0
	for i in range(1, coordinates.size()):
		var step := _distance_m(coordinates[i - 1], coordinates[i])
		step_sum += step
		max_step = maxf(max_step, step)
	var mean_step := step_sum / float(coordinates.size() - 1)
	var max_anchor_offset := float(properties.get("max_anchor_offset_m", INF))
	var distance := float(properties.get("distance_m", 0.0))
	var anchor_count := int(properties.get("anchor_count", 0))
	if anchor_count != 41:
		_fail("Expected 41 anchor checks, got %d." % anchor_count)
		return
	if mean_step > 50.0 or max_step > 150.0:
		_fail("Route geometry density rejected (limits: mean <=50 m, max <=150 m): mean %.2f m, max %.2f m." % [mean_step, max_step])
		return
	if max_anchor_offset > 15.0:
		_fail("Route anchor snap offset exceeds 15 m: %.2f m." % max_anchor_offset)
		return
	if distance < 4000.0 or distance > 6500.0:
		_fail("Unexpected route length: %.1f m." % distance)
		return
	var anchors_file := FileAccess.open(ANCHORS_PATH, FileAccess.READ)
	if anchors_file == null:
		_fail("Original 41-point anchor file is missing.")
		return
	var anchor_lines := anchors_file.get_as_text().split("\n", false)
	var valid_anchor_lines := 0
	for line in anchor_lines:
		var trimmed := line.strip_edges()
		if not trimmed.is_empty() and not trimmed.begins_with("#"):
			valid_anchor_lines += 1
	if valid_anchor_lines != 41:
		_fail("Anchor source count changed: expected 41, got %d." % valid_anchor_lines)
		return
	print("Verified route OK: source=%s, vertices=%d, distance=%.1f m, mean step=%.2f m, max step=%.2f m, max anchor offset=%.2f m." % [
		source, coordinates.size(), distance, mean_step, max_step, max_anchor_offset
	])
	quit(0)

func _distance_m(a: Array, b: Array) -> float:
	var lat_a := deg_to_rad(float(a[1]))
	var lat_b := deg_to_rad(float(b[1]))
	var delta_lat := deg_to_rad(float(b[1]) - float(a[1]))
	var delta_lon := deg_to_rad(float(b[0]) - float(a[0]))
	var h := pow(sin(delta_lat * 0.5), 2.0) + cos(lat_a) * cos(lat_b) * pow(sin(delta_lon * 0.5), 2.0)
	return 6371000.0 * 2.0 * asin(sqrt(clampf(h, 0.0, 1.0)))

func _fail(message: String) -> void:
	push_error("ROUTE VALIDATION FAILED: " + message)
	quit(1)
