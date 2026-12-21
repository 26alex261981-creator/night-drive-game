extends RefCounted
class_name RouteLoader

const EARTH_RADIUS := 6378137.0
const MAX_ROUTE_SAMPLE_SPACING := 5.0

static func _mercator(lon_deg: float, lat_deg: float) -> Vector2:
	var lon := deg_to_rad(lon_deg)
	var lat := deg_to_rad(clampf(lat_deg, -85.0, 85.0))
	return Vector2(EARTH_RADIUS * lon, EARTH_RADIUS * log(tan(PI * 0.25 + lat * 0.5)))

static func load_route(path: String) -> PackedVector3Array:
	var route_data := load_route_data(path)
	return route_data.get("points", PackedVector3Array())


static func load_route_data(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot open route GeoJSON: " + path)
		return {"points": PackedVector3Array(), "origin": Vector2.ZERO}

	var route_read_started_msec := Time.get_ticks_msec()
	var route_text := file.get_as_text()
	print("STARTUP: ROUTE FILE READ: %.2f s (%d bytes)" % [float(Time.get_ticks_msec() - route_read_started_msec) / 1000.0, route_text.to_utf8_buffer().size()])
	route_read_started_msec = Time.get_ticks_msec()
	var parsed = JSON.parse_string(route_text)
	print("STARTUP: ROUTE JSON PARSE: %.2f s" % (float(Time.get_ticks_msec() - route_read_started_msec) / 1000.0))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Invalid route GeoJSON.")
		return {"points": PackedVector3Array(), "origin": Vector2.ZERO}

	var coordinates: Array = []
	for feature in parsed.get("features", []):
		var properties: Dictionary = feature.get("properties", {})
		if properties.get("kind", "") == "route_centerline":
			coordinates = feature.get("geometry", {}).get("coordinates", [])
			break

	if coordinates.size() < 2:
		push_error("Canonical route centerline was not found.")
		return {"points": PackedVector3Array(), "origin": Vector2.ZERO}

	var route_geometry_started_msec := Time.get_ticks_msec()
	var geographic_origin := Vector2(float(coordinates[0][0]), float(coordinates[0][1]))
	var origin: Vector2 = _mercator(geographic_origin.x, geographic_origin.y)
	# Web Mercator coordinates are enlarged by sec(latitude); convert them to ground metres.
	var ground_scale := cos(deg_to_rad(clampf(float(coordinates[0][1]), -85.0, 85.0)))
	var source_points := PackedVector3Array()
	for coordinate in coordinates:
		var projected := _mercator(float(coordinate[0]), float(coordinate[1]))
		source_points.append(Vector3((projected.x - origin.x) * ground_scale, 0.0, -(projected.y - origin.y) * ground_scale))

	# OSRM's source geometry is intentionally retained, but its vertex spacing
	# can reach ~147 m. Resample each real segment to keep road mesh and AI
	# steering smooth without inventing a different route or changing its shape.
	var result := PackedVector3Array()
	result.append(source_points[0])
	for i in range(source_points.size() - 1):
		var a := source_points[i]
		var b := source_points[i + 1]
		var segment_length := a.distance_to(b)
		var steps := maxi(1, ceili(segment_length / MAX_ROUTE_SAMPLE_SPACING))
		for step in range(1, steps + 1):
			result.append(a.lerp(b, float(step) / float(steps)))

	print("STARTUP: ROUTE PROJECTION/RESAMPLING: %.2f s (%d source -> %d runtime points)" % [float(Time.get_ticks_msec() - route_geometry_started_msec) / 1000.0, source_points.size(), result.size()])
	return {"points": result, "origin": geographic_origin}
