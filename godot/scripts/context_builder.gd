extends RefCounted
class_name NakhodkaContextBuilder

const CONTEXT_PATH := "res://data/nakhodka-roads.geojson"
const EARTH_RADIUS := 6378137.0
const ROAD_WIDTHS := {
	"primary": 5.4,
	"secondary": 4.6,
	"tertiary": 3.8,
	"residential": 3.2,
	"living_street": 3.0,
	"unclassified": 2.8,
	"service": 2.2,
	"track": 1.8,
	"path": 1.25,
	"footway": 1.15,
	"steps": 1.0
}

static func build_context(origin_lon: float, origin_lat: float, terrain: TerrainBuilder, parent: Node) -> Dictionary:
	var file := FileAccess.open(CONTEXT_PATH, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Не найден локальный слой дорог: " + CONTEXT_PATH}
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Повреждён GeoJSON локального окружения"}

	var root := Node3D.new()
	root.name = "MappedRoadContext"
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.16, 0.17, 0.16)
	asphalt.roughness = 1.0
	var path_material := StandardMaterial3D.new()
	path_material.albedo_color = Color(0.24, 0.22, 0.17)
	path_material.roughness = 1.0

	var built := 0
	for feature in parsed.get("features", []):
		var properties: Dictionary = feature.get("properties", {})
		var highway := str(properties.get("highway", ""))
		if not ROAD_WIDTHS.has(highway):
			continue
		var geometry: Dictionary = feature.get("geometry", {})
		if geometry.get("type", "") != "LineString":
			continue
		var coordinates: Array = geometry.get("coordinates", [])
		if coordinates.size() < 2:
			continue

		var points := PackedVector3Array()
		for coordinate in coordinates:
			if not coordinate is Array or coordinate.size() < 2:
				continue
			var local := _geo_to_local(float(coordinate[0]), float(coordinate[1]), origin_lon, origin_lat)
			local.y = terrain.height_for_local_position(local) + 0.045
			points.append(local)
		if points.size() < 2:
			continue

		var width := float(ROAD_WIDTHS[highway])
		var material: Material = path_material if highway in ["track", "path", "footway", "steps"] else asphalt
		var mesh := RoadBuilder.build_road(points, width, 0.0, material)
		mesh.name = "OSM_%s_%03d" % [highway, built]
		root.add_child(mesh)
		built += 1

	parent.add_child(root)
	return {"ok": true, "segments": built, "root": root}

static func _geo_to_local(lon: float, lat: float, origin_lon: float, origin_lat: float) -> Vector3:
	var x := EARTH_RADIUS * deg_to_rad(lon - origin_lon)
	var lat_rad := deg_to_rad(clampf(lat, -85.0, 85.0))
	var origin_lat_rad := deg_to_rad(clampf(origin_lat, -85.0, 85.0))
	var mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + lat_rad * 0.5))
	var origin_mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + origin_lat_rad * 0.5))
	return Vector3(x, 0.0, -(mercator_y - origin_mercator_y))
