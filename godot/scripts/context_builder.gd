extends RefCounted
class_name NakhodkaContextBuilder

const CONTEXT_PATH := "res://data/nakhodka-roads.geojson"
const BUILDINGS_PATH := "res://data/nakhodka-buildings.geojson"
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
	var building_count := _build_buildings(origin_lon, origin_lat, terrain, parent)
	return {"ok": true, "segments": built, "buildings": building_count, "root": root}

static func _build_buildings(origin_lon: float, origin_lat: float, terrain: TerrainBuilder, parent: Node) -> int:
	var file := FileAccess.open(BUILDINGS_PATH, FileAccess.READ)
	if file == null:
		push_warning("Offline building layer is not bundled: " + BUILDINGS_PATH)
		return 0
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Offline building GeoJSON is invalid.")
		return 0

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var built := 0
	for feature in parsed.get("features", []):
		var geometry: Dictionary = feature.get("geometry", {})
		if geometry.get("type", "") != "Polygon":
			continue
		var rings: Array = geometry.get("coordinates", [])
		if rings.is_empty() or rings[0].size() < 4:
			continue
		var points := PackedVector3Array()
		var polygon := PackedVector2Array()
		for coordinate in rings[0]:
			if not coordinate is Array or coordinate.size() < 2:
				continue
			var local := _geo_to_local(float(coordinate[0]), float(coordinate[1]), origin_lon, origin_lat)
			local.y = terrain.height_for_local_position(local)
			points.append(local)
			polygon.append(Vector2(local.x, local.z))
		if points.size() < 4:
			continue
		if points[0].distance_to(points[points.size() - 1]) < 0.05:
			points.remove_at(points.size() - 1)
			polygon.remove_at(polygon.size() - 1)
		if points.size() < 3:
			continue
		var triangles := Geometry2D.triangulate_polygon(polygon)
		if triangles.is_empty():
			continue
		var properties: Dictionary = feature.get("properties", {})
		var height := clampf(float(properties.get("height_m", 6.0)), 3.0, 45.0)
		var kind := str(properties.get("building", "yes"))
		var roof_color := Color(0.66, 0.62, 0.54)
		var wall_color := Color(0.48, 0.46, 0.40)
		if kind in ["industrial", "warehouse", "factory"]:
			roof_color = Color(0.43, 0.48, 0.50)
			wall_color = Color(0.32, 0.37, 0.39)
		elif kind in ["commercial", "retail", "office"]:
			roof_color = Color(0.61, 0.64, 0.62)
			wall_color = Color(0.44, 0.47, 0.45)

		var signed_area := 0.0
		for i in range(polygon.size()):
			var next := (i + 1) % polygon.size()
			signed_area += polygon[i].x * polygon[next].y - polygon[next].x * polygon[i].y
		var reverse_top := signed_area > 0.0
		for i in range(0, triangles.size(), 3):
			var ia := triangles[i]
			var ib := triangles[i + 1]
			var ic := triangles[i + 2]
			if reverse_top:
				_add_colored_triangle(surface, points[ia] + Vector3.UP * height,
					points[ic] + Vector3.UP * height, points[ib] + Vector3.UP * height, roof_color)
			else:
				_add_colored_triangle(surface, points[ia] + Vector3.UP * height,
					points[ib] + Vector3.UP * height, points[ic] + Vector3.UP * height, roof_color)
		for i in range(points.size()):
			var next := (i + 1) % points.size()
			var a_bottom := points[i] + Vector3.UP * 0.04
			var b_bottom := points[next] + Vector3.UP * 0.04
			var a_top := points[i] + Vector3.UP * height
			var b_top := points[next] + Vector3.UP * height
			_add_colored_triangle(surface, a_bottom, b_bottom, b_top, wall_color)
			_add_colored_triangle(surface, a_bottom, b_top, a_top, wall_color)
		built += 1

	if built > 0:
		surface.generate_normals()
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "OfflineOSMBuildings"
		mesh_instance.mesh = surface.commit()
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.roughness = 0.96
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh_instance.material_override = material
		parent.add_child(mesh_instance)
	return built

static func _add_colored_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	surface.set_color(color)
	surface.add_vertex(a)
	surface.set_color(color)
	surface.add_vertex(b)
	surface.set_color(color)
	surface.add_vertex(c)

static func _geo_to_local(lon: float, lat: float, origin_lon: float, origin_lat: float) -> Vector3:
	var x := EARTH_RADIUS * deg_to_rad(lon - origin_lon)
	var lat_rad := deg_to_rad(clampf(lat, -85.0, 85.0))
	var origin_lat_rad := deg_to_rad(clampf(origin_lat, -85.0, 85.0))
	var mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + lat_rad * 0.5))
	var origin_mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + origin_lat_rad * 0.5))
	return Vector3(x, 0.0, -(mercator_y - origin_mercator_y))
