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
	var mean_step := float(properties.get("mean_step_m", INF))
	var max_step := float(properties.get("max_step_m", INF))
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

func _fail(message: String) -> void:
	push_error("ROUTE VALIDATION FAILED: " + message)
	quit(1)
