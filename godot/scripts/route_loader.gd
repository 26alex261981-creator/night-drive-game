extends RefCounted
class_name RouteLoader

const EARTH_RADIUS := 6378137.0

static func _mercator(lon_deg: float, lat_deg: float) -> Vector2:
	var lon := deg_to_rad(lon_deg)
	var lat := deg_to_rad(clampf(lat_deg, -85.0, 85.0))
	return Vector2(EARTH_RADIUS * lon, EARTH_RADIUS * log(tan(PI * 0.25 + lat * 0.5)))

static func load_route(path: String) -> PackedVector3Array:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot open route GeoJSON: " + path)
		return PackedVector3Array()

	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Invalid route GeoJSON.")
		return PackedVector3Array()

	var coordinates: Array = []
	for feature in parsed.get("features", []):
		var properties: Dictionary = feature.get("properties", {})
		if properties.get("kind", "") == "route_centerline":
			coordinates = feature.get("geometry", {}).get("coordinates", [])
			break

	if coordinates.size() < 2:
		push_error("Canonical route centerline was not found.")
		return PackedVector3Array()

	var origin: Vector2 = _mercator(float(coordinates[0][0]), float(coordinates[0][1]))
	var result := PackedVector3Array()
	for coordinate in coordinates:
		var projected := _mercator(float(coordinate[0]), float(coordinate[1]))
		result.append(Vector3(projected.x - origin.x, 0.0, -(projected.y - origin.y)))

	return result
