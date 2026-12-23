extends RefCounted
class_name NakhodkaContextBuilder

const CONTEXT_PATH := "res://data/nakhodka-roads.geojson"
const BUILDINGS_PATH := "res://data/nakhodka-buildings.geojson"
const EARTH_RADIUS := 6378137.0
const ROAD_CONTEXT_CORRIDOR_RADIUS_M := 350.0
const ROAD_CONTEXT_GRID_CELL_M := 100.0
const ROAD_CONTEXT_SAMPLE_SPACING_M := 10.0
const ROAD_BUILDER := preload("res://scripts/road_builder.gd")
const TREE_GENERATOR := preload("res://scripts/tree_generator.gd")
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

static func build_context(origin_lon: float, origin_lat: float, terrain: TerrainBuilder, parent: Node, route_points: PackedVector3Array, asphalt_material: Material = null) -> Dictionary:
	var context_started := Time.get_ticks_msec()
	var stage_started := context_started
	print("OFFLINE CONTEXT: starting OSM road layer build")
	var file := FileAccess.open(CONTEXT_PATH, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Не найден локальный слой дорог: " + CONTEXT_PATH}
	var context_json_started := Time.get_ticks_msec()
	var context_text := file.get_as_text()
	print("STARTUP: CONTEXT GEOJSON READ: %.2f s (%d bytes)" % [float(Time.get_ticks_msec() - context_json_started) / 1000.0, context_text.to_utf8_buffer().size()])
	context_json_started = Time.get_ticks_msec()
	var parsed = JSON.parse_string(context_text)
	print("STARTUP: CONTEXT GEOJSON PARSE: %.2f s" % (float(Time.get_ticks_msec() - context_json_started) / 1000.0))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Повреждён GeoJSON локального окружения"}

	var root := Node3D.new()
	root.name = "MappedRoadContext"
	var asphalt: Material = asphalt_material
	if asphalt == null:
		var fallback_asphalt := StandardMaterial3D.new()
		fallback_asphalt.albedo_color = Color(0.16, 0.16, 0.15)
		fallback_asphalt.roughness = 1.0
		asphalt = fallback_asphalt
		print("STARTUP: CONTEXT CREATED FALLBACK ASPHALT MATERIAL (no shared material supplied)")
	var path_material := StandardMaterial3D.new()
	path_material.albedo_color = Color(0.24, 0.22, 0.17)
	path_material.roughness = 1.0

	var built := 0
	var skipped_outside_corridor := 0
	var route_proximity_grid := _build_route_proximity_grid(route_points)
	# Cache the origin-side Mercator projection constants once. The old helper
	# recalculated origin latitude trigonometry/logarithms for every OSM vertex.
	var road_origin_lat := deg_to_rad(clampf(origin_lat, -85.0, 85.0))
	var road_ground_scale := cos(road_origin_lat)
	var road_origin_mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + road_origin_lat * 0.5))
	var road_lon_scale := EARTH_RADIUS * road_ground_scale * PI / 180.0
	var road_feature_index := 0
	for feature in parsed.get("features", []):
		road_feature_index += 1
		if road_feature_index % 12 == 0:
			await parent.get_tree().process_frame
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
			var longitude := float(coordinate[0])
			var latitude := deg_to_rad(clampf(float(coordinate[1]), -85.0, 85.0))
			var mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + latitude * 0.5))
			# build_road() resamples the strip and overwrites every generated
			# vertex height with mesh_height_for_local_position(). The input Y
			# value is therefore unused; skip a redundant raw-DEM lookup here.
			var local := Vector3(
				(longitude - origin_lon) * road_lon_scale,
				0.0,
				-(mercator_y - road_origin_mercator_y) * road_ground_scale
			)
			points.append(local)
		if points.size() < 2:
			continue
		# Keep complete OSM road features that enter the 350 m visibility corridor,
		# including their real junction geometry, but skip distant city streets.
		if not _is_near_route_corridor(points, route_proximity_grid):
			skipped_outside_corridor += 1
			continue

		var width := float(ROAD_WIDTHS[highway])
		var material: Material = path_material if highway in ["track", "path", "footway", "steps"] else asphalt
		# Mapped OSM roads must use the same DEM surface sampler as the main
		# race road. Their source elevations are not reliable enough to build
		# free-standing strips: that was allowing secondary asphalt to float
		# above the terrain and sometimes over the canonical road collision.
		var road_builder := ROAD_BUILDER.new()
		var mesh: MeshInstance3D = await road_builder.call("build_road", points, width, 0.0, material, terrain, 0.035, 1.5, 8, -1.0, -1.0, 0.1, parent)
		mesh.name = "OSM_%s_%03d" % [highway, built]
		root.add_child(mesh)
		# Mapped roads are visual scenery only. Avoid hundreds of redundant
		# trimesh collision shapes: the DEM is the physical ground and the
		# canonical race road owns the playable asphalt collision surface.
		built += 1

	parent.add_child(root)
	print("OFFLINE CONTEXT: road corridor filter: kept=%d, skipped=%d, radius=%.0fm." % [built, skipped_outside_corridor, ROAD_CONTEXT_CORRIDOR_RADIUS_M])
	print("OFFLINE CONTEXT: mapped roads complete: %d segments in %.2fs" % [built, float(Time.get_ticks_msec() - stage_started) / 1000.0])
	stage_started = Time.get_ticks_msec()
	var buildings_file := FileAccess.open(BUILDINGS_PATH, FileAccess.READ)
	var buildings_parsed: Variant = null
	if buildings_file != null:
		buildings_parsed = JSON.parse_string(buildings_file.get_as_text())
		if typeof(buildings_parsed) != TYPE_DICTIONARY:
			push_warning("Offline building GeoJSON is invalid.")
			buildings_parsed = null
	else:
		push_warning("Offline building layer is not bundled: " + BUILDINGS_PATH)
	var building_count := await _build_buildings(origin_lon, origin_lat, terrain, parent, buildings_parsed)
	print("OFFLINE CONTEXT: buildings complete: %d in %.2fs" % [building_count, float(Time.get_ticks_msec() - stage_started) / 1000.0])
	stage_started = Time.get_ticks_msec()
	var building_clearance := _load_building_clearance_polygons(origin_lon, origin_lat, buildings_parsed)
	print("OFFLINE CONTEXT: building clearance index complete in %.2fs" % (float(Time.get_ticks_msec() - stage_started) / 1000.0))
	stage_started = Time.get_ticks_msec()
	var vegetation_count := await _build_roadside_vegetation(route_points, terrain, parent, building_clearance)
	print("OFFLINE CONTEXT: roadside trees complete: %d in %.2fs" % [vegetation_count, float(Time.get_ticks_msec() - stage_started) / 1000.0])
	stage_started = Time.get_ticks_msec()
	var ground_cover := await _build_ground_cover(route_points, terrain, parent, building_clearance)
	print("OFFLINE CONTEXT: ground cover complete in %.2fs; total context %.2fs" % [float(Time.get_ticks_msec() - stage_started) / 1000.0, float(Time.get_ticks_msec() - context_started) / 1000.0])
	return {"ok": true, "segments": built, "buildings": building_count, "vegetation": vegetation_count, "grass": ground_cover.grass, "shrubs": ground_cover.shrubs, "rocks": ground_cover.rocks, "leaf_litter": ground_cover.leaf_litter, "moss": ground_cover.moss, "ferns": ground_cover.ferns, "deadwood": ground_cover.deadwood, "stumps": ground_cover.stumps, "building_clearance": building_clearance, "root": root}


static func _build_route_proximity_grid(route_points: PackedVector3Array) -> Dictionary:
	var grid: Dictionary = {}
	for point in route_points:
		var key := Vector2i(
			floori(point.x / ROAD_CONTEXT_GRID_CELL_M),
			floori(point.z / ROAD_CONTEXT_GRID_CELL_M)
		)
		var cell_points: PackedVector3Array = grid.get(key, PackedVector3Array())
		cell_points.append(point)
		grid[key] = cell_points
	return grid


static func _point_near_route_grid(point: Vector3, grid: Dictionary) -> bool:
	var cell_x := floori(point.x / ROAD_CONTEXT_GRID_CELL_M)
	var cell_z := floori(point.z / ROAD_CONTEXT_GRID_CELL_M)
	var cell_radius := int(ceil(ROAD_CONTEXT_CORRIDOR_RADIUS_M / ROAD_CONTEXT_GRID_CELL_M))
	var radius_squared := ROAD_CONTEXT_CORRIDOR_RADIUS_M * ROAD_CONTEXT_CORRIDOR_RADIUS_M
	for offset_x in range(-cell_radius, cell_radius + 1):
		for offset_z in range(-cell_radius, cell_radius + 1):
			var route_cell: PackedVector3Array = grid.get(
				Vector2i(cell_x + offset_x, cell_z + offset_z),
				PackedVector3Array()
			)
			for route_point in route_cell:
				var dx := point.x - route_point.x
				var dz := point.z - route_point.z
				if dx * dx + dz * dz <= radius_squared:
					return true
	return false


static func _is_near_route_corridor(points: PackedVector3Array, grid: Dictionary) -> bool:
	if points.is_empty() or grid.is_empty():
		return false
	if _point_near_route_grid(points[0], grid):
		return true
	for segment_index in range(points.size() - 1):
		var a := points[segment_index]
		var b := points[segment_index + 1]
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		var samples := maxi(1, int(ceil(length / ROAD_CONTEXT_SAMPLE_SPACING_M)))
		for sample_index in range(1, samples + 1):
			var sample := a.lerp(b, float(sample_index) / float(samples))
			if _point_near_route_grid(sample, grid):
				return true
	return false

static func _build_buildings(origin_lon: float, origin_lat: float, terrain: TerrainBuilder, parent: Node, parsed: Variant) -> int:
	if typeof(parsed) != TYPE_DICTIONARY:
		return 0

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var built := 0
	var feature_index := 0
	for feature in parsed.get("features", []):
		feature_index += 1
		if feature_index % 8 == 0:
			await parent.get_tree().process_frame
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
		var pitched_roof := kind in ["house", "detached", "bungalow"]
		if pitched_roof:
			roof_color = Color(0.31, 0.19, 0.14)
			wall_color = Color(0.62, 0.55, 0.43)
		elif kind == "apartments":
			roof_color = Color(0.48, 0.49, 0.47)
			wall_color = Color(0.56, 0.55, 0.49)
		elif kind == "garages":
			roof_color = Color(0.36, 0.39, 0.39)
			wall_color = Color(0.38, 0.41, 0.40)
		elif kind == "construction":
			roof_color = Color(0.52, 0.43, 0.31)
			wall_color = Color(0.55, 0.43, 0.29)
		elif kind in ["industrial", "warehouse", "factory"]:
			roof_color = Color(0.43, 0.48, 0.50)
			wall_color = Color(0.32, 0.37, 0.39)
		elif kind in ["commercial", "retail", "office", "public"]:
			roof_color = Color(0.61, 0.64, 0.62)
			wall_color = Color(0.44, 0.47, 0.45)

		var signed_area := 0.0
		for i in range(polygon.size()):
			var next := (i + 1) % polygon.size()
			signed_area += polygon[i].x * polygon[next].y - polygon[next].x * polygon[i].y
		var reverse_top := signed_area > 0.0
		if pitched_roof and _is_convex_polygon(polygon):
			var roof_center := Vector3.ZERO
			for point in points:
				roof_center += point
			roof_center /= float(points.size())
			var roof_peak := roof_center + Vector3.UP * (height + 1.25)
			for i in range(points.size()):
				var next := (i + 1) % points.size()
				_add_colored_triangle(surface, points[i] + Vector3.UP * height,
					points[next] + Vector3.UP * height, roof_peak, roof_color)
		else:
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
			# Add subtle window frames and dark glazing to each sufficiently long
			# mapped facade edge; geometry remains tied to the OSM footprint.
			var edge := points[next] - points[i]
			edge.y = 0.0
			var edge_length := edge.length()
			if edge_length >= 3.2:
				var along := edge / edge_length
				var outward := Vector3(edge.z, 0.0, -edge.x).normalized()
				var floors := clampi(int(floor(height / 3.0)), 1, 4)
				var windows_per_floor := maxi(1, int(floor(edge_length / 3.0)))
				for floor_index in range(floors):
					for window_index in range(windows_per_floor):
						var spacing := edge_length / float(windows_per_floor)
						var center := points[i] + along * (spacing * (float(window_index) + 0.5))
						var window_center := center + outward * 0.035 + Vector3.UP * (1.15 + float(floor_index) * 2.65)
						var half_w := minf(0.48, spacing * 0.22)
						var half_h := 0.52
						_add_colored_quad(surface,
							window_center - along * (half_w + 0.07) - Vector3.UP * (half_h + 0.07),
							window_center + along * (half_w + 0.07) - Vector3.UP * (half_h + 0.07),
							window_center - along * (half_w + 0.07) + Vector3.UP * (half_h + 0.07),
							window_center + along * (half_w + 0.07) + Vector3.UP * (half_h + 0.07), Color(0.22, 0.23, 0.22))
						_add_colored_quad(surface,
							window_center - along * half_w - Vector3.UP * half_h,
							window_center + along * half_w - Vector3.UP * half_h,
							window_center - along * half_w + Vector3.UP * half_h,
							window_center + along * half_w + Vector3.UP * half_h, Color(0.13, 0.22, 0.27))
						# Recessed-looking mullion, sill and lintel give windows real depth.
						var frame_color := Color(0.72, 0.69, 0.61) if pitched_roof else Color(0.72, 0.74, 0.72)
						var sill_y := window_center.y - half_h - 0.07
						var lintel_y := window_center.y + half_h + 0.07
						_add_colored_quad(surface,
							window_center - along * (half_w + 0.07) - Vector3.UP * (half_h + 0.07),
							window_center - along * (half_w + 0.07) + Vector3.UP * (half_h + 0.07),
							window_center - along * half_w - Vector3.UP * half_h,
							window_center - along * half_w + Vector3.UP * half_h, frame_color)
						_add_colored_quad(surface,
							window_center + along * half_w - Vector3.UP * half_h,
							window_center + along * half_w + Vector3.UP * half_h,
							window_center + along * (half_w + 0.07) - Vector3.UP * (half_h + 0.07),
							window_center + along * (half_w + 0.07) + Vector3.UP * (half_h + 0.07), frame_color)
						_add_colored_quad(surface,
							window_center - along * (half_w + 0.07) + Vector3.UP * (half_h + 0.07),
							window_center + along * (half_w + 0.07) + Vector3.UP * (half_h + 0.07),
							window_center - along * half_w + Vector3.UP * half_h,
							window_center + along * half_w + Vector3.UP * half_h, frame_color)
						_add_colored_quad(surface,
							window_center - along * (half_w + 0.07) - Vector3.UP * (half_h + 0.07),
							window_center + along * (half_w + 0.07) - Vector3.UP * (half_h + 0.07),
							window_center - along * half_w - Vector3.UP * half_h,
							window_center + along * half_w - Vector3.UP * half_h, frame_color)
						# A central mullion splits wide glazing into recognisable panes.
						var mullion_center := window_center + outward * 0.082
						_add_colored_quad(surface,
							mullion_center - Vector3.UP * half_h - along * 0.025,
							mullion_center - Vector3.UP * half_h + along * 0.025,
							mullion_center + Vector3.UP * half_h - along * 0.025,
							mullion_center + Vector3.UP * half_h + along * 0.025, Color(0.31, 0.34, 0.34))
						# Projecting sill catches light and breaks up the flat facade plane.
						var sill_center := window_center - Vector3.UP * (half_h + 0.11) + outward * 0.10
						_add_colored_quad(surface,
							sill_center - along * (half_w + 0.10) - outward * 0.045,
							sill_center + along * (half_w + 0.10) - outward * 0.045,
							sill_center - along * (half_w + 0.10) + outward * 0.045,
							sill_center + along * (half_w + 0.10) + outward * 0.045, frame_color)
						# Apartment blocks get shallow balconies, slabs and railings on upper floors.
						if kind == "apartments" and floor_index > 0 and window_index % 2 == 0:
							var balcony_center: Vector3 = window_center + Vector3.UP * -0.78 + outward * 0.34
							var balcony_half := minf(0.78, spacing * 0.34)
							_add_colored_quad(surface,
								balcony_center - along * balcony_half - outward * 0.30,
								balcony_center + along * balcony_half - outward * 0.30,
								balcony_center - along * balcony_half + outward * 0.34,
								balcony_center + along * balcony_half + outward * 0.34, Color(0.48, 0.49, 0.46))
							var rail_base: Vector3 = balcony_center + Vector3.UP * 0.12 + outward * 0.30
							var rail_top: Vector3 = rail_base + Vector3.UP * 0.72
							_add_colored_quad(surface, rail_base - along * balcony_half, rail_base + along * balcony_half,
								rail_top - along * balcony_half, rail_top + along * balcony_half, Color(0.22, 0.25, 0.25))
							for rail_post in range(5):
								var post_center: Vector3 = rail_base - along * balcony_half + along * (float(rail_post) / 4.0 * balcony_half * 2.0)
								_add_colored_quad(surface, post_center - along * 0.018, post_center + along * 0.018,
									post_center + Vector3.UP * 0.72 - along * 0.018, post_center + Vector3.UP * 0.72 + along * 0.018, Color(0.28, 0.30, 0.30))
				# Ground-floor entrance with a visible lintel and dark recessed opening.
				if i == 0 and edge_length >= 2.2:
					var door_width := minf(1.05, edge_length * 0.24)
					var door_center := points[i] + along * (edge_length * 0.5) + outward * 0.045 + Vector3.UP * 1.08
					var door_frame_color: Color = Color(0.72, 0.69, 0.61) if pitched_roof else Color(0.72, 0.74, 0.72)
					_add_colored_quad(surface,
						door_center - along * (door_width * 0.5 + 0.06) - Vector3.UP * 1.08,
						door_center + along * (door_width * 0.5 + 0.06) - Vector3.UP * 1.08,
						door_center - along * (door_width * 0.5 + 0.06) + Vector3.UP * 1.08,
						door_center + along * (door_width * 0.5 + 0.06) + Vector3.UP * 1.08, door_frame_color)
					_add_colored_quad(surface,
						door_center - along * door_width * 0.5 - Vector3.UP * 1.08 + outward * 0.012,
						door_center + along * door_width * 0.5 - Vector3.UP * 1.08 + outward * 0.012,
						door_center - along * door_width * 0.5 + Vector3.UP * 1.08 + outward * 0.012,
						door_center + along * door_width * 0.5 + Vector3.UP * 1.08 + outward * 0.012, Color(0.12, 0.10, 0.085))
					_add_colored_quad(surface,
						door_center + along * (door_width * 0.5 - 0.10) + outward * 0.035 - Vector3.UP * 0.10,
						door_center + along * (door_width * 0.5 - 0.04) + outward * 0.035 - Vector3.UP * 0.10,
						door_center + along * (door_width * 0.5 - 0.10) + outward * 0.035 + Vector3.UP * 0.02,
						door_center + along * (door_width * 0.5 - 0.04) + outward * 0.035 + Vector3.UP * 0.02, Color(0.82, 0.67, 0.34))

		built += 1

	if built > 0:
		surface.generate_normals()
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = "OfflineOSMBuildings"
		mesh_instance.mesh = surface.commit()
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true		var facade_texture := _create_detail_texture(3501, Color(0.76, 0.73, 0.67), Color(1.0, 0.98, 0.92), false)
		material.albedo_texture = facade_texture
		material.normal_enabled = true
		material.normal_texture = _create_normal_map_from_texture(facade_texture, 0.85)
		material.normal_scale = 0.42
		material.uv1_triplanar = true
		material.uv1_scale = Vector3(0.62, 0.62, 0.62)
		material.roughness = 0.96
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh_instance.material_override = material
		parent.add_child(mesh_instance)
		# The building is real 3D geometry, not a texture: give its complete walls and roof a solid collision shell.
		var building_body := StaticBody3D.new()
		building_body.name = "OfflineOSMBuildings_Collision"
		building_body.collision_layer = 1
		building_body.collision_mask = 3
		building_body.add_to_group("Obstacle")
		var building_collision := CollisionShape3D.new()
		var building_shape := mesh_instance.mesh.create_trimesh_shape() as ConcavePolygonShape3D
		if building_shape != null:
			building_shape.backface_collision = true
		building_collision.shape = building_shape
		building_body.add_child(building_collision)
		parent.add_child(building_body)
	return built


static func _is_convex_polygon(polygon: PackedVector2Array) -> bool:
	if polygon.size() < 4:
		return true
	var sign_value := 0.0
	for i in range(polygon.size()):
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		var c := polygon[(i + 2) % polygon.size()]
		var cross := (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
		if absf(cross) < 0.0001:
			continue
		if sign_value == 0.0:
			sign_value = signf(cross)
		elif signf(cross) != sign_value:
			return false
	return true

static func _add_colored_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	surface.set_color(color)
	surface.add_vertex(a)
	surface.set_color(color)
	surface.add_vertex(b)
	surface.set_color(color)
	surface.add_vertex(c)

static func _geo_to_local(lon: float, lat: float, origin_lon: float, origin_lat: float) -> Vector3:
	var ground_scale := cos(deg_to_rad(clampf(origin_lat, -85.0, 85.0)))
	var x := EARTH_RADIUS * deg_to_rad(lon - origin_lon) * ground_scale
	var lat_rad := deg_to_rad(clampf(lat, -85.0, 85.0))
	var origin_lat_rad := deg_to_rad(clampf(origin_lat, -85.0, 85.0))
	var mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + lat_rad * 0.5))
	var origin_mercator_y := EARTH_RADIUS * log(tan(PI * 0.25 + origin_lat_rad * 0.5))
	return Vector3(x, 0.0, -(mercator_y - origin_mercator_y) * ground_scale)


static func _add_colored_quad(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	_add_colored_triangle(surface, a, b, c, color)
	_add_colored_triangle(surface, b, d, c, color)


static func _build_roadside_vegetation(route_points: PackedVector3Array, terrain: TerrainBuilder, parent: Node, building_clearance: Dictionary) -> int:
	return await TREE_GENERATOR.build_roadside_trees(route_points, terrain, parent, building_clearance)
	if route_points.size() < 2:
		return 0
	var total := 0.0
	for i in range(route_points.size() - 1):
		total += Vector2(route_points[i + 1].x - route_points[i].x, route_points[i + 1].z - route_points[i].z).length()
	if total < 100.0:
		return 0
	var route_distance_lookup := _build_route_distance_lookup(route_points)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261218
	var trunk_source := CylinderMesh.new()
	trunk_source.top_radius = 0.12
	trunk_source.bottom_radius = 0.22
	trunk_source.height = 2.8
	trunk_source.radial_segments = 16
	var trunk_mesh := _create_rooted_tree_trunk_mesh(trunk_source)
	var crown_source := SphereMesh.new()
	crown_source.radius = 1.0
	crown_source.height = 2.0
	crown_source.radial_segments = 24
	crown_source.rings = 16
	# Bake several overlapping lobes into one shared broadleaf crown mesh.
	var crown_mesh := _create_broadleaf_canopy_mesh(crown_source)
	# Three overlapping foliage tiers give conifers a layered, branch-like silhouette.
	var pine_mesh := _create_layered_conifer_mesh()

	var trunk_transforms: Array[Transform3D] = []
	var crown_transforms: Array[Transform3D] = []
	var pine_transforms: Array[Transform3D] = []

	var distance := 13.0
	var vegetation_yield_distance := distance
	var road_overlap_tree_candidates := 0
	while distance < total - 12.0:
		if distance - vegetation_yield_distance >= 120.0:
			vegetation_yield_distance = distance
			await parent.get_tree().process_frame
		var point := _sample_route_distance(route_points, route_distance_lookup, distance)
		var tangent := _route_tangent_at(route_points, route_distance_lookup, distance, total)
		if tangent.length_squared() > 0.001:
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			# Forest density changes in broad, deterministic bands: dense stands,
			# thinner transition zones and occasional clearings along the route.
			var cluster_phase := fposmod(distance + 37.0, 170.0)
			var forest_density := 0.96 if cluster_phase < 46.0 else (0.72 if cluster_phase < 91.0 else (0.44 if cluster_phase < 116.0 else (0.14 if cluster_phase < 139.0 else 0.68)))
			for sign_value in [-1.0, 1.0]:
				if rng.randf() < forest_density:
					var offset := rng.randf_range(20.0, 46.0) if cluster_phase < 46.0 else rng.randf_range(25.0, 62.0)
					var position: Vector3 = point + side * float(sign_value) * offset
					# A roadside tree offset from the local tangent can still land on
					# another leg of a tight serpentine/hairpin. Check against the full
					# canonical road polyline, not only the route station at this sample.
					var nearest_road_distance := _distance_to_route_centerline_xz(position, route_points)
					if nearest_road_distance < 7.5:
						road_overlap_tree_candidates += 1
						print("VEGETATION ROAD OVERLAP FILTER: skipped tree at route station %.1fm; nearest road centerline %.2fm." % [distance, nearest_road_distance])
						continue
					if _is_near_building_footprint(position, building_clearance, 5.0):
						continue
					if terrain.slope_for_local_position(position) > 0.62:
						continue
					position.y = terrain.height_for_local_position(position)
					# A weighted age profile creates young understorey trees, a broad
					# middle canopy, and occasional mature trees instead of uniform sizing.
					var age_roll := rng.randf()
					var growth_scale := rng.randf_range(0.72, 0.88) if age_roll < 0.18 else (rng.randf_range(1.12, 1.30) if age_roll > 0.82 else rng.randf_range(0.90, 1.10))
					var trunk_height := rng.randf_range(2.4, 3.8) * growth_scale
					var crown_scale := rng.randf_range(2.1, 3.5) * growth_scale
					var angle := rng.randf_range(0.0, TAU)
					var scale_xz := rng.randf_range(0.78, 1.18) * growth_scale
					var trunk_basis := Basis(Vector3.UP, angle).scaled(Vector3(scale_xz, trunk_height / 2.8, scale_xz))
					var crown_basis := Basis(Vector3.UP, angle).scaled(Vector3(crown_scale, crown_scale * rng.randf_range(0.82, 1.18), crown_scale))
					trunk_transforms.append(Transform3D(trunk_basis, position + Vector3.UP * (trunk_height * 0.5)))
					if rng.randf() < 0.34:
						var pine_scale := rng.randf_range(0.85, 1.25) * growth_scale
						var pine_basis := Basis(Vector3.UP, angle).scaled(Vector3(pine_scale, pine_scale, pine_scale))
						pine_transforms.append(Transform3D(pine_basis, position + Vector3.UP * (trunk_height + 1.0)))
					else:
						crown_transforms.append(Transform3D(crown_basis, position + Vector3.UP * (trunk_height + crown_scale * 0.35)))
		distance += rng.randf_range(15.0, 23.0)

	var trunks := MeshInstance3D.new()
	trunks.name = "RoadsideTreeTrunks"
	trunks.mesh = _combine_transformed_mesh(trunk_mesh, trunk_transforms)
	var tree_ground_positions := PackedVector3Array()
	for tree_transform in trunk_transforms:
		tree_ground_positions.append(Vector3(
			tree_transform.origin.x,
			tree_transform.origin.y - tree_transform.basis.y.length() * 1.4,
			tree_transform.origin.z
		))
	trunks.set_meta("tree_count", trunk_transforms.size())
	# Tree crowns stay visual; solid trunk capsules prevent driving through tree stems.
	var tree_collision_root := StaticBody3D.new()
	tree_collision_root.name = "RoadsideTreeTrunk_Collision"
	tree_collision_root.collision_layer = 1
	tree_collision_root.collision_mask = 3
	tree_collision_root.add_to_group("Obstacle")
	for tree_transform in trunk_transforms:
		var trunk_collision := CollisionShape3D.new()
		var trunk_shape := CylinderShape3D.new()
		trunk_shape.radius = 0.19
		trunk_shape.height = tree_transform.basis.y.length() * 2.8
		trunk_collision.shape = trunk_shape
		trunk_collision.position = tree_transform.origin
		tree_collision_root.add_child(trunk_collision)
	parent.add_child(tree_collision_root)
	trunks.set_meta("tree_ground_positions", tree_ground_positions)
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color.WHITE
	var bark_texture := _create_detail_texture(3101, Color(0.12, 0.075, 0.045), Color(0.42, 0.29, 0.17), true)
	bark.albedo_texture = bark_texture
	bark.normal_enabled = true
	bark.normal_texture = _create_normal_map_from_texture(bark_texture, 1.8)
	bark.normal_scale = 0.72
	bark.roughness = 1.0
	# Triplanar projection avoids stretched bark UVs on scaled trunks.
	bark.uv1_triplanar = true
	bark.uv1_scale = Vector3(0.72, 0.72, 0.72)
	trunks.material_override = bark
	parent.add_child(trunks)

	# Split the already-combined canopy meshes into a few deterministic color groups.
	# This adds forest depth without increasing per-tree draw calls.
	var canopy_palette := [Color(0.13, 0.27, 0.11), Color(0.17, 0.33, 0.14), Color(0.21, 0.36, 0.16)]
	for tint_index in range(canopy_palette.size()):
		var group_transforms: Array[Transform3D] = []
		for tree_index in range(crown_transforms.size()):
			if tree_index % canopy_palette.size() == tint_index:
				group_transforms.append(crown_transforms[tree_index])
		if group_transforms.is_empty():
			continue
		var canopy_group := MeshInstance3D.new()
		canopy_group.name = "RoadsideForestCanopies_%d" % tint_index
		canopy_group.mesh = _combine_transformed_mesh(crown_mesh, group_transforms)
		var leaves := StandardMaterial3D.new()
		leaves.albedo_color = Color.WHITE
		var leaf_texture := _create_detail_texture(3200 + tint_index,
			canopy_palette[tint_index].darkened(0.30), canopy_palette[tint_index].lightened(0.48), false)
		leaves.albedo_texture = leaf_texture
		leaves.normal_enabled = true
		leaves.normal_texture = _create_normal_map_from_texture(leaf_texture, 0.9)
		leaves.normal_scale = 0.28
		leaves.roughness = 1.0
		# The baked multi-lobe canopy has no reliable UV unwrap; project leaf detail in 3D.
		leaves.uv1_triplanar = true
		leaves.uv1_scale = Vector3(0.48, 0.48, 0.48)
		leaves.cull_mode = BaseMaterial3D.CULL_DISABLED
		canopy_group.material_override = leaves
		parent.add_child(canopy_group)

	var pine_palette := [Color(0.08, 0.20, 0.13), Color(0.12, 0.26, 0.16)]
	for tint_index in range(pine_palette.size()):
		var pine_group_transforms: Array[Transform3D] = []
		for tree_index in range(pine_transforms.size()):
			if tree_index % pine_palette.size() == tint_index:
				pine_group_transforms.append(pine_transforms[tree_index])
		if pine_group_transforms.is_empty():
			continue
		var pine_group := MeshInstance3D.new()
		pine_group.name = "RoadsideConifers_%d" % tint_index
		pine_group.mesh = _combine_transformed_mesh(pine_mesh, pine_group_transforms)
		var pine_material := StandardMaterial3D.new()
		pine_material.albedo_color = Color.WHITE
		var pine_texture := _create_detail_texture(3300 + tint_index,
			pine_palette[tint_index].darkened(0.28), pine_palette[tint_index].lightened(0.42), false)
		pine_material.albedo_texture = pine_texture
		pine_material.normal_enabled = true
		pine_material.normal_texture = _create_normal_map_from_texture(pine_texture, 0.85)
		pine_material.normal_scale = 0.24
		pine_material.roughness = 1.0
		# Keep foliage grain consistent across all three overlapping conifer tiers.
		pine_material.uv1_triplanar = true
		pine_material.uv1_scale = Vector3(0.52, 0.52, 0.52)
		pine_group.material_override = pine_material
		parent.add_child(pine_group)
	print("VEGETATION ROAD OVERLAP FILTER: removed %d tree candidates within 7.5m of any canonical road segment." % road_overlap_tree_candidates)
	return trunk_transforms.size()


static func _distance_to_route_centerline_xz(position: Vector3, route_points: PackedVector3Array) -> float:
	var nearest_distance_squared := INF
	for segment_index in range(route_points.size() - 1):
		var a := Vector2(route_points[segment_index].x, route_points[segment_index].z)
		var b := Vector2(route_points[segment_index + 1].x, route_points[segment_index + 1].z)
		var p := Vector2(position.x, position.z)
		var segment := b - a
		var segment_length_squared := segment.length_squared()
		var weight := 0.0
		if segment_length_squared > 0.0001:
			weight = clampf((p - a).dot(segment) / segment_length_squared, 0.0, 1.0)
		var closest := a + segment * weight
		nearest_distance_squared = minf(nearest_distance_squared, p.distance_squared_to(closest))
	return sqrt(nearest_distance_squared)


## Low-cost roadside ground cover: instanced grass tufts and collidable rock clusters.
## These are deterministic, generated from the same offline DEM and kept clear of mapped buildings.
static func _build_ground_cover(route_points: PackedVector3Array, terrain: TerrainBuilder, parent: Node, building_clearance: Dictionary) -> Dictionary:
	if route_points.size() < 2:
		return {"grass": 0, "shrubs": 0, "rocks": 0, "leaf_litter": 0, "moss": 0, "ferns": 0, "deadwood": 0, "stumps": 0}
	var total := 0.0
	for i in range(route_points.size() - 1):
		total += Vector2(route_points[i + 1].x - route_points[i].x, route_points[i + 1].z - route_points[i].z).length()
	if total < 100.0:
		return {"grass": 0, "shrubs": 0, "rocks": 0, "leaf_litter": 0, "moss": 0, "ferns": 0, "deadwood": 0, "stumps": 0}
	var route_distance_lookup := _build_route_distance_lookup(route_points)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261219

	var grass_mesh := _create_grass_tuft_mesh()
	var grass_multi := MultiMesh.new()
	grass_multi.transform_format = MultiMesh.TRANSFORM_3D
	grass_multi.use_colors = true
	grass_multi.mesh = grass_mesh
	var grass_transforms: Array[Transform3D] = []

	# Ferns add a taller understorey layer in shaded forest-edge pockets.
	var fern_multi := MultiMesh.new()
	fern_multi.transform_format = MultiMesh.TRANSFORM_3D
	fern_multi.use_colors = true
	fern_multi.mesh = _create_fern_cluster_mesh()
	var fern_transforms: Array[Transform3D] = []

	var shrub_source := SphereMesh.new()
	shrub_source.radius = 1.0
	shrub_source.height = 1.25
	shrub_source.radial_segments = 12
	shrub_source.rings = 8
	var shrub_mesh := _create_shrub_cluster_mesh(shrub_source)
	var shrub_multi := MultiMesh.new()
	shrub_multi.transform_format = MultiMesh.TRANSFORM_3D
	shrub_multi.use_colors = true
	shrub_multi.mesh = shrub_mesh
	var shrub_transforms: Array[Transform3D] = []

	# Small, flattened leaf clusters add a forest-floor layer without individual nodes.
	var leaf_litter_mesh := _create_leaf_litter_mesh()
	var leaf_litter_multi := MultiMesh.new()
	leaf_litter_multi.transform_format = MultiMesh.TRANSFORM_3D
	leaf_litter_multi.use_colors = true
	leaf_litter_multi.mesh = leaf_litter_mesh
	var leaf_litter_transforms: Array[Transform3D] = []

	# Low, flattened moss islands break up the bare soil between grass and litter.
	var moss_multi := MultiMesh.new()
	moss_multi.transform_format = MultiMesh.TRANSFORM_3D
	moss_multi.use_colors = true
	moss_multi.mesh = _create_moss_patch_mesh()
	var moss_transforms: Array[Transform3D] = []

	# Fallen branches/logs create a few natural horizontal accents under the canopy.
	var deadwood_multi := MultiMesh.new()
	deadwood_multi.transform_format = MultiMesh.TRANSFORM_3D
	deadwood_multi.use_colors = true
	deadwood_multi.mesh = _create_fallen_log_mesh()
	var deadwood_transforms: Array[Transform3D] = []

	# Sparse cut stumps add vertical remnants without individual scene nodes.
	var stump_multi := MultiMesh.new()
	stump_multi.transform_format = MultiMesh.TRANSFORM_3D
	stump_multi.use_colors = true
	stump_multi.mesh = _create_stump_mesh()
	var stump_transforms: Array[Transform3D] = []

	var rock_source := SphereMesh.new()
	rock_source.radius = 1.0
	rock_source.height = 1.35
	rock_source.radial_segments = 7
	rock_source.rings = 4
	# Break the repeated perfect-sphere silhouette into angular, fractured boulders.
	# One shared mesh keeps this entirely inside the existing MultiMesh draw call.
	var rock_mesh := _create_irregular_rock_mesh(rock_source)
	var rock_multi := MultiMesh.new()
	rock_multi.transform_format = MultiMesh.TRANSFORM_3D
	rock_multi.use_colors = true
	rock_multi.mesh = rock_mesh
	var rock_arrays := rock_mesh.surface_get_arrays(0)
	var rock_vertices: PackedVector3Array = rock_arrays[Mesh.ARRAY_VERTEX]
	var rock_transforms: Array[Transform3D] = []
	var rock_collision_root := StaticBody3D.new()
	rock_collision_root.name = "RoadsideRock_Collision"
	rock_collision_root.collision_layer = 1
	rock_collision_root.collision_mask = 3
	rock_collision_root.add_to_group("Obstacle")

	var distance := 4.0
	var cover_yield_distance := distance
	while distance < total - 4.0:
		if distance - cover_yield_distance >= 60.0:
			cover_yield_distance = distance
			await parent.get_tree().process_frame
		var point := _sample_route_distance(route_points, route_distance_lookup, distance)
		var tangent := _route_tangent_at(route_points, route_distance_lookup, distance, total)
		if tangent.length_squared() > 0.001:
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			# Undergrowth follows broad forest bands rather than appearing uniformly.
			# Keep some grass in every zone while allowing genuine sparse clearings.
			var forest_phase := fposmod(distance + 37.0, 170.0)
			var undergrowth_density := 1.0 if forest_phase < 46.0 else (0.78 if forest_phase < 91.0 else (0.52 if forest_phase < 116.0 else (0.24 if forest_phase < 139.0 else 0.72)))
			for sign_value in [-1.0, 1.0]:
				# Two sparse bands soften the asphalt-to-forest transition without
				# placing vegetation on the road shoulder or mapped building plots.
				for band in range(2):
					if rng.randf() < 0.76 * undergrowth_density:
						var offset := rng.randf_range(8.0 + float(band) * 7.0, 15.0 + float(band) * 10.0)
						var grass_position: Vector3 = point + side * float(sign_value) * offset
						if not _is_near_building_footprint(grass_position, building_clearance, 4.0) and terrain.slope_for_local_position(grass_position) < 0.52:
							grass_position.y = terrain.height_for_local_position(grass_position) + 0.25
							var scale_value := rng.randf_range(0.72, 1.28)
							var grass_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(scale_value, scale_value, scale_value))
							grass_transforms.append(Transform3D(grass_basis, grass_position))
				# Ferns prefer the deeper, shaded edge behind roadside grass.
				if rng.randf() < 0.24 * undergrowth_density:
					var fern_position: Vector3 = point + side * float(sign_value) * rng.randf_range(15.0, 25.0)
					if not _is_near_building_footprint(fern_position, building_clearance, 5.0) and terrain.slope_for_local_position(fern_position) < 0.46:
						fern_position.y = terrain.height_for_local_position(fern_position) + 0.025
						var fern_scale := rng.randf_range(0.68, 1.18)
						var fern_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(fern_scale, fern_scale, fern_scale))
						fern_transforms.append(Transform3D(fern_basis, fern_position))
				# Low shrubs fill the gap between roadside grass and the taller forest.
				if rng.randf() < 0.22 * undergrowth_density:
					var shrub_position: Vector3 = point + side * float(sign_value) * rng.randf_range(12.0, 24.0)
					if not _is_near_building_footprint(shrub_position, building_clearance, 5.0) and terrain.slope_for_local_position(shrub_position) < 0.58:
						var shrub_ground := terrain.height_for_local_position(shrub_position)
						var shrub_x := rng.randf_range(0.85, 1.55)
						var shrub_y := rng.randf_range(0.55, 0.95)
						var shrub_z := rng.randf_range(0.85, 1.55)
						var shrub_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(shrub_x, shrub_y, shrub_z))
						var shrub_center := Vector3(shrub_position.x, shrub_ground + shrub_y * 0.48, shrub_position.z)						shrub_transforms.append(Transform3D(shrub_basis, shrub_center))
				# Fallen leaves gather in scattered patches beneath the roadside canopy.
				if rng.randf() < 0.62 * undergrowth_density:
					var leaf_position: Vector3 = point + side * float(sign_value) * rng.randf_range(13.0, 27.0)
					if not _is_near_building_footprint(leaf_position, building_clearance, 5.0) and terrain.slope_for_local_position(leaf_position) < 0.50:
						leaf_position.y = terrain.height_for_local_position(leaf_position) + 0.035
						var leaf_scale := rng.randf_range(0.78, 1.42)
						var leaf_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(leaf_scale, leaf_scale, leaf_scale))
						leaf_litter_transforms.append(Transform3D(leaf_basis, leaf_position))
				# Moss prefers flatter, shaded forest-floor pockets.
				if rng.randf() < 0.30 * undergrowth_density:
					var moss_position: Vector3 = point + side * float(sign_value) * rng.randf_range(17.0, 34.0)
					if not _is_near_building_footprint(moss_position, building_clearance, 6.0) and terrain.slope_for_local_position(moss_position) < 0.38:
						moss_position.y = terrain.height_for_local_position(moss_position) + 0.022
						var moss_x := rng.randf_range(1.25, 2.8)
						var moss_z := rng.randf_range(1.0, 2.4)
						var moss_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(moss_x, rng.randf_range(0.10, 0.18), moss_z))
						moss_transforms.append(Transform3D(moss_basis, moss_position))
				# Occasional fallen timber breaks up the repeated low ground-cover silhouette.
				if rng.randf() < 0.11 * undergrowth_density:
					var log_position: Vector3 = point + side * float(sign_value) * rng.randf_range(16.0, 30.0)
					if not _is_near_building_footprint(log_position, building_clearance, 6.0) and terrain.slope_for_local_position(log_position) < 0.32:
						var log_length := rng.randf_range(1.8, 3.8)
						# The shared mesh is already about 10 cm in radius; use a relative
						# multiplier so the final logs remain roughly 8–16 cm thick.
						var log_radius_scale := rng.randf_range(0.75, 1.4)
						log_position.y = terrain.height_for_local_position(log_position) + 0.16
						var log_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(log_length, log_radius_scale, log_radius_scale))
						deadwood_transforms.append(Transform3D(log_basis, log_position))
				# Rare old stumps sit deeper in the forest, away from roads and buildings.
				if rng.randf() < 0.035 * undergrowth_density:
					var stump_position: Vector3 = point + side * float(sign_value) * rng.randf_range(22.0, 34.0)
					if not _is_near_building_footprint(stump_position, building_clearance, 7.0) and terrain.slope_for_local_position(stump_position) < 0.28:
						var stump_height := rng.randf_range(0.38, 0.82)
						var stump_width := rng.randf_range(0.78, 1.28)
						stump_position.y = terrain.height_for_local_position(stump_position)
						var stump_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(stump_width, stump_height, stump_width))
						stump_transforms.append(Transform3D(stump_basis, stump_position))
				# Low-poly stone outcrops sit farther from the road and follow the DEM.
				if fposmod(distance, 31.0) < 8.0 and rng.randf() < 0.48:
					var rock_position: Vector3 = point + side * float(sign_value) * rng.randf_range(17.0, 29.0)
					if not _is_near_building_footprint(rock_position, building_clearance, 7.0) and terrain.slope_for_local_position(rock_position) < 0.68:
						var ground_y := terrain.height_for_local_position(rock_position)
						var scale_x := rng.randf_range(0.85, 1.8)
						var scale_y := rng.randf_range(0.42, 0.92)
						var scale_z := rng.randf_range(0.8, 1.65)
						var rock_rotation := Vector3(
							rng.randf_range(-0.16, 0.16),
							rng.randf_range(0.0, TAU),
							rng.randf_range(-0.16, 0.16)
						)
						var rock_basis := Basis.from_euler(rock_rotation).scaled(Vector3(scale_x, scale_y, scale_z))
						# Rotate first, then lift the rock so its lowest transformed vertex
						# rests just above the sampled DEM instead of clipping into slopes.
						var collision_points := PackedVector3Array()
						var lowest_vertex_y := INF
						for vertex in rock_vertices:
							var transformed_vertex := rock_basis * vertex
							collision_points.append(transformed_vertex)
							lowest_vertex_y = minf(lowest_vertex_y, transformed_vertex.y)
						var rock_center := Vector3(rock_position.x, ground_y - lowest_vertex_y + 0.025, rock_position.z)
						rock_transforms.append(Transform3D(rock_basis, rock_center))
						# The convex hitbox uses the exact same transformed vertices as the visual.
						var collision_shape := ConvexPolygonShape3D.new()
						collision_shape.points = collision_points
						var collision := CollisionShape3D.new()
						collision.shape = collision_shape
						collision.position = rock_center
						rock_collision_root.add_child(collision)
		distance += 7.5

	grass_multi.instance_count = grass_transforms.size()
	for i in range(grass_transforms.size()):
		grass_multi.set_instance_transform(i, grass_transforms[i])
		var grass_tint := 0.84 + fposmod(float(i) * 0.6180339, 0.28)
		grass_multi.set_instance_color(i, Color(0.88 * grass_tint, grass_tint, 0.76 * grass_tint, 1.0))
	var grass := MultiMeshInstance3D.new()
	grass.name = "RoadsideGrassTufts"
	grass.multimesh = grass_multi
	var grass_material := StandardMaterial3D.new()
	grass_material.albedo_color = Color.WHITE
	grass_material.albedo_texture = _create_detail_texture(3601, Color(0.12, 0.23, 0.07), Color(0.48, 0.62, 0.25), false)
	grass_material.uv1_triplanar = true
	grass_material.uv1_scale = Vector3(0.72, 0.72, 0.72)
	grass_material.vertex_color_use_as_albedo = true
	grass_material.roughness = 1.0
	grass_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass.material_override = grass_material
	parent.add_child(grass)

	fern_multi.instance_count = fern_transforms.size()
	for i in range(fern_transforms.size()):
		fern_multi.set_instance_transform(i, fern_transforms[i])
		var fern_tint := 0.82 + fposmod(float(i) * 0.6180339, 0.30)
		fern_multi.set_instance_color(i, Color(0.58 * fern_tint, 0.88 * fern_tint, 0.48 * fern_tint, 1.0))
	var ferns := MultiMeshInstance3D.new()
	ferns.name = "RoadsideFernClusters"
	ferns.multimesh = fern_multi
	var fern_material := StandardMaterial3D.new()
	fern_material.albedo_color = Color.WHITE
	fern_material.albedo_texture = _create_detail_texture(3602, Color(0.10, 0.25, 0.08), Color(0.43, 0.66, 0.25), false)
	fern_material.uv1_triplanar = true
	fern_material.uv1_scale = Vector3(0.58, 0.58, 0.58)
	fern_material.vertex_color_use_as_albedo = true
	fern_material.roughness = 1.0
	fern_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	ferns.material_override = fern_material
	parent.add_child(ferns)

	shrub_multi.instance_count = shrub_transforms.size()
	for i in range(shrub_transforms.size()):
		shrub_multi.set_instance_transform(i, shrub_transforms[i])
		var shrub_tint := 0.80 + fposmod(float(i) * 0.6180339, 0.34)
		shrub_multi.set_instance_color(i, Color(0.82 * shrub_tint, shrub_tint, 0.72 * shrub_tint, 1.0))
	var shrubs := MultiMeshInstance3D.new()
	shrubs.name = "RoadsideShrubClusters"
	shrubs.multimesh = shrub_multi
	var shrub_material := StandardMaterial3D.new()
	shrub_material.albedo_color = Color.WHITE
	shrub_material.albedo_texture = _create_detail_texture(3401, Color(0.075, 0.16, 0.045), Color(0.30, 0.43, 0.13), false)
	shrub_material.vertex_color_use_as_albedo = true
	shrub_material.roughness = 1.0
	shrubs.material_override = shrub_material
	parent.add_child(shrubs)

	leaf_litter_multi.instance_count = leaf_litter_transforms.size()
	for i in range(leaf_litter_transforms.size()):
		leaf_litter_multi.set_instance_transform(i, leaf_litter_transforms[i])
		var leaf_tint := 0.84 + fposmod(float(i) * 0.6180339, 0.28)
		leaf_litter_multi.set_instance_color(i, Color(leaf_tint, 0.72 * leaf_tint, 0.48 * leaf_tint, 1.0))
	var leaf_litter := MultiMeshInstance3D.new()
	leaf_litter.name = "RoadsideLeafLitter"
	leaf_litter.multimesh = leaf_litter_multi
	var leaf_material := StandardMaterial3D.new()
	leaf_material.albedo_color = Color(0.54, 0.37, 0.20)
	leaf_material.vertex_color_use_as_albedo = true
	leaf_material.roughness = 1.0
	leaf_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf_litter.material_override = leaf_material
	parent.add_child(leaf_litter)

	moss_multi.instance_count = moss_transforms.size()
	for i in range(moss_transforms.size()):
		moss_multi.set_instance_transform(i, moss_transforms[i])
		var moss_tint := 0.78 + fposmod(float(i) * 0.6180339, 0.30)
		moss_multi.set_instance_color(i, Color(0.68 * moss_tint, 0.88 * moss_tint, 0.58 * moss_tint, 1.0))
	var moss := MultiMeshInstance3D.new()
	moss.name = "RoadsideMossPatches"
	moss.multimesh = moss_multi
	var moss_material := StandardMaterial3D.new()
	moss_material.albedo_color = Color(0.20, 0.30, 0.12)
	moss_material.vertex_color_use_as_albedo = true
	moss_material.roughness = 1.0
	moss_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	moss.material_override = moss_material
	parent.add_child(moss)

	deadwood_multi.instance_count = deadwood_transforms.size()
	for i in range(deadwood_transforms.size()):
		deadwood_multi.set_instance_transform(i, deadwood_transforms[i])
		var wood_tint := 0.78 + fposmod(float(i) * 0.6180339, 0.30)
		deadwood_multi.set_instance_color(i, Color(wood_tint, 0.78 * wood_tint, 0.58 * wood_tint, 1.0))
	var deadwood := MultiMeshInstance3D.new()
	deadwood.name = "RoadsideFallenTimber"
	deadwood.multimesh = deadwood_multi
	var deadwood_material := StandardMaterial3D.new()
	deadwood_material.albedo_color = Color.WHITE
	deadwood_material.albedo_texture = _create_detail_texture(3501, Color(0.10, 0.065, 0.035), Color(0.38, 0.25, 0.13), true)
	deadwood_material.vertex_color_use_as_albedo = true
	deadwood_material.uv1_triplanar = true
	deadwood_material.uv1_scale = Vector3(0.8, 0.8, 0.8)
	deadwood_material.roughness = 1.0
	deadwood.material_override = deadwood_material
	parent.add_child(deadwood)

	stump_multi.instance_count = stump_transforms.size()
	for i in range(stump_transforms.size()):
		stump_multi.set_instance_transform(i, stump_transforms[i])
		var stump_tint := 0.76 + fposmod(float(i) * 0.41421356, 0.25)
		stump_multi.set_instance_color(i, Color(stump_tint, 0.78 * stump_tint, 0.56 * stump_tint, 1.0))
	var stumps := MultiMeshInstance3D.new()
	stumps.name = "RoadsideTreeStumps"
	stumps.multimesh = stump_multi
	var stump_material := StandardMaterial3D.new()
	stump_material.albedo_color = Color.WHITE
	stump_material.albedo_texture = _create_detail_texture(3502, Color(0.10, 0.065, 0.035), Color(0.38, 0.25, 0.13), true)
	stump_material.vertex_color_use_as_albedo = true
	stump_material.uv1_triplanar = true
	stump_material.uv1_scale = Vector3(0.8, 0.8, 0.8)
	stump_material.roughness = 1.0
	stumps.material_override = stump_material
	parent.add_child(stumps)

	rock_multi.instance_count = rock_transforms.size()
	for i in range(rock_transforms.size()):
		rock_multi.set_instance_transform(i, rock_transforms[i])
		var rock_tint := 0.80 + fposmod(float(i) * 0.6180339, 0.36)
		rock_multi.set_instance_color(i, Color(rock_tint, 0.94 * rock_tint, 0.82 * rock_tint, 1.0))
	var rocks := MultiMeshInstance3D.new()
	rocks.name = "RoadsideRockOutcrops"
	rocks.multimesh = rock_multi
	var rock_centers := PackedVector3Array()
	for rock_transform in rock_transforms:
		rock_centers.append(rock_transform.origin)
	rocks.set_meta("rock_centers", rock_centers)
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = Color.WHITE
	rock_material.albedo_texture = terrain.get_stone_texture()
	rock_material.vertex_color_use_as_albedo = true
	rock_material.uv1_triplanar = true
	rock_material.uv1_scale = Vector3(0.34, 0.34, 0.34)
	rock_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	rock_material.roughness = 1.0
	rocks.material_override = rock_material
	parent.add_child(rocks)
	if rock_collision_root.get_child_count() > 0:
		parent.add_child(rock_collision_root)
	return {"grass": grass_transforms.size(), "shrubs": shrub_transforms.size(), "rocks": rock_transforms.size(), "leaf_litter": leaf_litter_transforms.size(), "moss": moss_transforms.size(), "ferns": fern_transforms.size(), "deadwood": deadwood_transforms.size(), "stumps": stump_transforms.size()}


static func _create_fallen_log_mesh() -> ArrayMesh:
	# Short tapered cylinder aligned to local X, with lighter cut ends.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Declare the vertex-color channel before the first vertex; end grain is tinted below.
	surface.set_color(Color.WHITE)
	const sides := 9
	const half_length := 0.5
	const radius_a := 0.115
	const radius_b := 0.082
	for segment in range(sides):
		var a0 := float(segment) * TAU / float(sides)
		var a1 := float(segment + 1) * TAU / float(sides)
		var p0 := Vector3(-half_length, cos(a0) * radius_a, sin(a0) * radius_a)
		var p1 := Vector3(-half_length, cos(a1) * radius_a, sin(a1) * radius_a)
		var q0 := Vector3(half_length, cos(a0) * radius_b, sin(a0) * radius_b)
		var q1 := Vector3(half_length, cos(a1) * radius_b, sin(a1) * radius_b)
		surface.add_vertex(p0)
		surface.add_vertex(q0)
		surface.add_vertex(p1)
		surface.add_vertex(p1)
		surface.add_vertex(q0)
		surface.add_vertex(q1)
	# Flat end grain keeps the open cylinder ends from looking hollow.
	var left_center := Vector3(-half_length, 0.0, 0.0)
	var right_center := Vector3(half_length, 0.0, 0.0)
	var end_grain := Color(0.72, 0.57, 0.36, 1.0)
	for segment in range(sides):
		var a0 := float(segment) * TAU / float(sides)
		var a1 := float(segment + 1) * TAU / float(sides)
		var left_p0 := Vector3(-half_length, cos(a0) * radius_a, sin(a0) * radius_a)
		var left_p1 := Vector3(-half_length, cos(a1) * radius_a, sin(a1) * radius_a)
		var right_p0 := Vector3(half_length, cos(a0) * radius_b, sin(a0) * radius_b)
		var right_p1 := Vector3(half_length, cos(a1) * radius_b, sin(a1) * radius_b)
		surface.set_color(end_grain)
		surface.add_vertex(left_center)
		surface.add_vertex(left_p1)
		surface.add_vertex(left_p0)
		surface.set_color(end_grain)
		surface.add_vertex(right_center)
		surface.add_vertex(right_p0)
		surface.add_vertex(right_p1)
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_rooted_tree_trunk_mesh(source: Mesh) -> ArrayMesh:
	# Buttress roots and tapered branches are baked into the shared trunk mesh:
	# each tree keeps one combined draw-call mesh, but gains a visible branch structure.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.append_from(source, 0, Transform3D.IDENTITY)
	for root_index in range(6):
		var angle := float(root_index) * TAU / 6.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var across := Vector3(-direction.z, 0.0, direction.x)
		var inner_low := direction * 0.13 + Vector3.UP * -1.28
		var outer_low := direction * 0.52 + Vector3.UP * -1.37
		var inner_high := direction * 0.14 + Vector3.UP * -0.72
		var half_width := 0.055
		var a := inner_low - across * half_width
		var b := inner_low + across * half_width
		var c := outer_low - across * half_width * 0.62
		var d := outer_low + across * half_width * 0.62
		var e := inner_high - across * half_width * 0.72
		var f := inner_high + across * half_width * 0.72
		surface.add_vertex(a)
		surface.add_vertex(c)
		surface.add_vertex(e)
		surface.add_vertex(b)
		surface.add_vertex(f)
		surface.add_vertex(d)
		surface.add_vertex(a)
		surface.add_vertex(e)
		surface.add_vertex(f)
		surface.add_vertex(a)
		surface.add_vertex(f)
		surface.add_vertex(b)
		surface.add_vertex(c)
		surface.add_vertex(d)
		surface.add_vertex(f)
		surface.add_vertex(c)
		surface.add_vertex(f)
		surface.add_vertex(e)
		surface.add_vertex(a)
		surface.add_vertex(b)
		surface.add_vertex(d)
		surface.add_vertex(a)
		surface.add_vertex(d)
		surface.add_vertex(c)

	# Three radial branch tiers break up the bare pole silhouette. Each branch is
	# a tapered low-poly tube that grows outward and slightly upward from the trunk.
	const branch_sides := 7
	for tier in range(3):
		var base_y := -0.30 + float(tier) * 0.42
		var branch_length := 0.78 + float(tier) * 0.10
		for branch_index in range(3):
			var angle := float(branch_index) * TAU / 3.0 + float(tier) * 0.47
			var branch_direction := Vector3(cos(angle), 0.30 + float(tier) * 0.035, sin(angle)).normalized()
			var start := Vector3(cos(angle) * 0.12, base_y, sin(angle) * 0.12)
			var finish := start + branch_direction * branch_length
			var axis := (finish - start).normalized()
			var side := axis.cross(Vector3.UP).normalized()
			if side.length_squared() < 0.001:
				side = Vector3.RIGHT
			var other := axis.cross(side).normalized()
			for side_index in range(branch_sides):
				var angle_a := float(side_index) * TAU / float(branch_sides)
				var angle_b := float(side_index + 1) * TAU / float(branch_sides)
				var radial_a := side * cos(angle_a) + other * sin(angle_a)
				var radial_b := side * cos(angle_b) + other * sin(angle_b)
				var p0 := start + radial_a * 0.075
				var p1 := start + radial_b * 0.075
				var q0 := finish + radial_a * 0.024
				var q1 := finish + radial_b * 0.024
				surface.add_vertex(p0)
				surface.add_vertex(q0)
				surface.add_vertex(p1)
				surface.add_vertex(p1)
				surface.add_vertex(q0)
				surface.add_vertex(q1)
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_stump_mesh() -> ArrayMesh:
	# A short tapered trunk remnant with a lighter cut top.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Declare the vertex-color channel before the first vertex; the cut top is tinted below.
	surface.set_color(Color.WHITE)
	const sides := 9
	const radius_bottom := 0.13
	const radius_top := 0.095
	for segment in range(sides):
		var a0 := float(segment) * TAU / float(sides)
		var a1 := float(segment + 1) * TAU / float(sides)
		var bottom0 := Vector3(cos(a0) * radius_bottom, 0.0, sin(a0) * radius_bottom)
		var bottom1 := Vector3(cos(a1) * radius_bottom, 0.0, sin(a1) * radius_bottom)
		var top0 := Vector3(cos(a0) * radius_top, 1.0, sin(a0) * radius_top)
		var top1 := Vector3(cos(a1) * radius_top, 1.0, sin(a1) * radius_top)
		surface.add_vertex(bottom0)
		surface.add_vertex(top0)
		surface.add_vertex(bottom1)
		surface.add_vertex(bottom1)
		surface.add_vertex(top0)
		surface.add_vertex(top1)
	var top_center := Vector3(0.0, 1.0, 0.0)
	var cut_color := Color(0.72, 0.57, 0.36, 1.0)
	for segment in range(sides):
		var a0 := float(segment) * TAU / float(sides)
		var a1 := float(segment + 1) * TAU / float(sides)
		var p0 := Vector3(cos(a0) * radius_top, 1.0, sin(a0) * radius_top)
		var p1 := Vector3(cos(a1) * radius_top, 1.0, sin(a1) * radius_top)
		surface.set_color(cut_color)
		# Reverse the winding so the cut face normal points upward.
		surface.add_vertex(top_center)
		surface.add_vertex(p1)
		surface.add_vertex(p0)
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_fern_cluster_mesh() -> ArrayMesh:
	# Five paired, tapered fronds around a short central stem; one shared low-poly mesh.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stem_bottom := Vector3.ZERO
	var stem_top := Vector3(0.0, 0.92, 0.0)
	var stem_side := Vector3(0.018, 0.0, 0.0)
	surface.add_vertex(stem_bottom - stem_side)
	surface.add_vertex(stem_bottom + stem_side)
	surface.add_vertex(stem_top)
	for frond_index in range(5):
		var height := 0.18 + float(frond_index) * 0.145
		var reach := 0.26 + float(frond_index) * 0.055
		for sign_value in [-1.0, 1.0]:
			var base := Vector3(0.0, height, 0.0)
			var tip := Vector3(sign_value * reach, height + 0.12, 0.0)			var outer := Vector3(sign_value * reach * 0.72, height + 0.045, 0.035)
			var inner := Vector3(sign_value * reach * 0.42, height + 0.09, -0.035)
			surface.add_vertex(base)
			surface.add_vertex(tip)
			surface.add_vertex(outer)
			surface.add_vertex(base)
			surface.add_vertex(inner)
			surface.add_vertex(tip)
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_moss_patch_mesh() -> ArrayMesh:
	# Three overlapping, flat irregular islands form one shared low-poly patch mesh.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for patch_index in range(3):
		var center := Vector3(cos(float(patch_index) * TAU / 3.0) * 0.22, 0.0, sin(float(patch_index) * TAU / 3.0) * 0.22)
		var radius_x := 0.48 + float(patch_index % 2) * 0.12
		var radius_z := 0.38 + float((patch_index + 1) % 2) * 0.10
		for segment in range(7):
			var a0 := float(segment) * TAU / 7.0
			var a1 := float(segment + 1) * TAU / 7.0
			var p0 := center + Vector3(cos(a0) * radius_x, 0.0, sin(a0) * radius_z)
			var p1 := center + Vector3(cos(a1) * radius_x, 0.0, sin(a1) * radius_z)
			surface.add_vertex(center)
			surface.add_vertex(p0)
			surface.add_vertex(p1)
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_leaf_litter_mesh() -> ArrayMesh:
	# One shared mesh containing six flat, irregular leaf silhouettes per patch.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for leaf_index in range(6):
		var angle := float(leaf_index) * TAU / 6.0 + float(leaf_index % 2) * 0.18
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var across := Vector3(-direction.z, 0.0, direction.x)
		var base := direction * (0.035 + float(leaf_index % 3) * 0.025)
		var length := 0.22 + float(leaf_index % 3) * 0.045
		var half_width := 0.055 + float(leaf_index % 2) * 0.012
		var left := base - across * half_width
		var right := base + across * half_width
		var tip := base + direction * length
		var center := base + direction * length * 0.52
		# Four triangles form a pointed leaf; winding keeps the upper face normal upward.
		surface.add_vertex(base)
		surface.add_vertex(left)
		surface.add_vertex(center)
		surface.add_vertex(left)
		surface.add_vertex(tip)
		surface.add_vertex(center)
		surface.add_vertex(center)
		surface.add_vertex(tip)
		surface.add_vertex(right)
		surface.add_vertex(center)
		surface.add_vertex(right)
		surface.add_vertex(base)
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_broadleaf_canopy_mesh(source: Mesh) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var lobes: Array[Transform3D] = [
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.66, 0.62, 0.66)), Vector3(0.0, 0.02, 0.0)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.48, 0.48, 0.48)), Vector3(-0.48, -0.12, 0.05)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.50, 0.50, 0.48)), Vector3(0.43, -0.10, 0.12)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.47, 0.46, 0.49)), Vector3(0.02, -0.14, -0.46)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.46, 0.47, 0.47)), Vector3(-0.08, -0.08, 0.44)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.44, 0.43, 0.44)), Vector3(0.02, 0.42, 0.02))
	]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lobe_transform in lobes:
		for i in range(0, indices.size(), 3):
			surface.add_vertex(lobe_transform * vertices[indices[i]])
			surface.add_vertex(lobe_transform * vertices[indices[i + 1]])
			surface.add_vertex(lobe_transform * vertices[indices[i + 2]])
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_layered_conifer_mesh() -> ArrayMesh:
	var source := CylinderMesh.new()
	source.top_radius = 0.0
	source.bottom_radius = 1.0
	source.height = 1.0
	source.radial_segments = 16
	source.rings = 4
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var tiers: Array[Transform3D] = [
		Transform3D(Basis.IDENTITY.scaled(Vector3(1.00, 1.65, 1.00)), Vector3(0.0, -0.48, 0.0)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.78, 1.35, 0.78)), Vector3(0.0, 0.30, 0.0)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.56, 1.12, 0.56)), Vector3(0.0, 0.94, 0.0))
	]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tier_transform in tiers:
		for i in range(0, indices.size(), 3):
			surface.add_vertex(tier_transform * vertices[indices[i]])
			surface.add_vertex(tier_transform * vertices[indices[i + 1]])
			surface.add_vertex(tier_transform * vertices[indices[i + 2]])
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_shrub_cluster_mesh(source: Mesh) -> ArrayMesh:
	# Several overlapping low-poly lobes create a loose, irregular bush silhouette.
	# The lobes are baked into one mesh so the existing MultiMesh remains one draw call.
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var lobes: Array[Transform3D] = [
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.58, 0.48, 0.58)), Vector3(0.0, -0.04, 0.0)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.48, 0.39, 0.48)), Vector3(-0.43, -0.08, 0.04)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.47, 0.40, 0.48)), Vector3(0.42, -0.07, 0.08)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.46, 0.39, 0.46)), Vector3(0.02, -0.10, -0.43)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.45, 0.38, 0.46)), Vector3(-0.04, -0.11, 0.42)),
		Transform3D(Basis.IDENTITY.scaled(Vector3(0.43, 0.40, 0.43)), Vector3(0.02, 0.25, 0.02))
	]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for lobe_transform in lobes:
		for i in range(0, indices.size(), 3):
			surface.add_vertex(lobe_transform * vertices[indices[i]])
			surface.add_vertex(lobe_transform * vertices[indices[i + 1]])
			surface.add_vertex(lobe_transform * vertices[indices[i + 2]])
	surface.generate_normals()
	return surface.commit() as ArrayMesh


static func _create_grass_tuft_mesh() -> ArrayMesh:
	# Three crossed, tapered blades read as grass rather than tiny rectangular blocks.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for blade_index in range(3):
		var angle := float(blade_index) * PI / 3.0
		var axis := Vector3(cos(angle), 0.0, sin(angle))
		var across := Vector3(-axis.z, 0.0, axis.x)
		var base := Vector3.ZERO
		var left := base - across * 0.075
		var right := base + across * 0.075
		var tip := axis * 0.035 + Vector3.UP * (0.38 + float(blade_index % 2) * 0.10)
		surface.add_vertex(left)
		surface.add_vertex(right)
		surface.add_vertex(tip)
	var mesh := surface.commit() as ArrayMesh
	return mesh


static func _create_irregular_rock_mesh(source: Mesh) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var noise := FastNoiseLite.new()
	noise.seed = 78123
	noise.frequency = 2.8
	var displaced := PackedVector3Array()
	displaced.resize(vertices.size())
	for i in range(vertices.size()):
		var direction := vertices[i].normalized()
		var variation := noise.get_noise_3d(direction.x * 4.0, direction.y * 4.0, direction.z * 4.0)
		var radial := 0.88 + variation * 0.14
		displaced[i] = Vector3(direction.x * radial, direction.y * radial * (0.90 + variation * 0.08), direction.z * radial)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, indices.size(), 3):
		surface.add_vertex(displaced[indices[i]])
		surface.add_vertex(displaced[indices[i + 1]])
		surface.add_vertex(displaced[indices[i + 2]])
	surface.generate_normals()
	var mesh := surface.commit() as ArrayMesh
	return mesh


## Small deterministic, tileable-style detail maps add natural colour variation without
## extra draw calls or large imported texture assets. Mipmaps keep them stable on mobile.
static func _create_detail_texture(seed_value: int, dark_color: Color, light_color: Color, bark_pattern: bool) -> Texture2D:
	const texture_size := 512
	var broad_noise := FastNoiseLite.new()
	broad_noise.seed = seed_value
	broad_noise.frequency = 0.035 if not bark_pattern else 0.045
	broad_noise.fractal_octaves = 3
	broad_noise.fractal_gain = 0.55
	var fine_noise := FastNoiseLite.new()
	fine_noise.seed = seed_value + 97
	fine_noise.frequency = 0.19
	fine_noise.fractal_octaves = 2
	var micro_noise := FastNoiseLite.new()
	micro_noise.seed = seed_value + 193
	micro_noise.frequency = 0.58
	micro_noise.fractal_octaves = 2
	var image := Image.create(texture_size, texture_size, false, Image.FORMAT_RGBA8)
	for y in range(texture_size):
		for x in range(texture_size):
			var sample_x := float(x)
			var sample_y := float(y)
			if bark_pattern:
				# Stretch the noise vertically to create layered bark grain.
				sample_x *= 1.65
				sample_y *= 0.22
			var broad := broad_noise.get_noise_2d(sample_x, sample_y)
			var fine := fine_noise.get_noise_2d(float(x) * 1.4, float(y) * 1.4)
			var micro := micro_noise.get_noise_2d(float(x) * 1.8, float(y) * 1.8)
			var amount := clampf(0.5 + broad * 0.32 + fine * 0.15 + micro * 0.065, 0.0, 1.0)
			image.set_pixel(x, y, dark_color.lerp(light_color, amount))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _create_normal_map_from_texture(source: Texture2D, strength: float) -> Texture2D:
	if source == null:
		return null
	var source_image := source.get_image()
	if source_image == null or source_image.is_empty():
		return null
	var normal_image := source_image.duplicate()
	normal_image.bump_map_to_normal_map(strength)
	normal_image.generate_mipmaps()
	return ImageTexture.create_from_image(normal_image)

static func _combine_transformed_mesh(source_mesh: Mesh, transforms: Array[Transform3D]) -> ArrayMesh:
	var combined := SurfaceTool.new()
	combined.begin(Mesh.PRIMITIVE_TRIANGLES)
	for instance_transform in transforms:
		combined.append_from(source_mesh, 0, instance_transform)
	return combined.commit()


static func _load_building_clearance_polygons(origin_lon: float, origin_lat: float, parsed: Variant) -> Dictionary:
	# Reuse the already parsed GeoJSON; building geometry and its spatial index
	# must come from the same source snapshot without another file read/JSON parse.
	var result: Array[Dictionary] = []
	var cells: Dictionary = {}
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"polygons": result, "cells": cells, "cell_size": 32.0}
	for feature in parsed.get("features", []):
		var geometry: Dictionary = feature.get("geometry", {})
		if geometry.get("type", "") != "Polygon":
			continue
		var rings: Array = geometry.get("coordinates", [])
		if rings.is_empty():
			continue
		var polygon := PackedVector2Array()
		var minimum := Vector2(INF, INF)
		var maximum := Vector2(-INF, -INF)
		for coordinate in rings[0]:
			if coordinate is Array and coordinate.size() >= 2:
				var local := _geo_to_local(float(coordinate[0]), float(coordinate[1]), origin_lon, origin_lat)
				var point := Vector2(local.x, local.z)
				polygon.append(point)
				minimum.x = minf(minimum.x, point.x)
				minimum.y = minf(minimum.y, point.y)
				maximum.x = maxf(maximum.x, point.x)
				maximum.y = maxf(maximum.y, point.y)
		if polygon.size() < 4:
			continue
		var footprint_index := result.size()
		var bounds := Rect2(minimum, maximum - minimum)
		result.append({"polygon": polygon, "bounds": bounds})
		var indexed_bounds := bounds.grow(8.0)
		var min_cell := Vector2i(floori(indexed_bounds.position.x / 32.0), floori(indexed_bounds.position.y / 32.0))
		var max_cell := Vector2i(floori(indexed_bounds.end.x / 32.0), floori(indexed_bounds.end.y / 32.0))
		for cell_x in range(min_cell.x, max_cell.x + 1):
			for cell_y in range(min_cell.y, max_cell.y + 1):
				var cell := Vector2i(cell_x, cell_y)
				var bucket: Array = cells.get(cell, [])
				bucket.append(footprint_index)
				cells[cell] = bucket
	return {"polygons": result, "cells": cells, "cell_size": 32.0}


static func _is_near_building_footprint(position: Vector3, footprint_index: Dictionary, clearance: float) -> bool:
	var point := Vector2(position.x, position.z)
	var cell_size := float(footprint_index.get("cell_size", 32.0))
	var cell := Vector2i(floori(point.x / cell_size), floori(point.y / cell_size))
	var cells: Dictionary = footprint_index.get("cells", {})
	var candidates: Array = cells.get(cell, [])
	var footprints: Array = footprint_index.get("polygons", [])
	for candidate_index in candidates:
		var footprint: Dictionary = footprints[int(candidate_index)]
		var bounds: Rect2 = footprint["bounds"]
		if not bounds.grow(clearance).has_point(point):
			continue
		var polygon: PackedVector2Array = footprint["polygon"]
		if Geometry2D.is_point_in_polygon(point, polygon):
			return true
		for i in range(polygon.size() - 1):
			if Geometry2D.get_closest_point_to_segment(point, polygon[i], polygon[i + 1]).distance_to(point) < clearance:
				return true
	return false

static func _build_route_distance_lookup(points: PackedVector3Array) -> PackedFloat32Array:
	var cumulative := PackedFloat32Array()
	cumulative.resize(points.size())
	if points.is_empty():
		return cumulative
	cumulative[0] = 0.0
	for i in range(1, points.size()):
		var segment_length := Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).length()
		cumulative[i] = cumulative[i - 1] + segment_length
	return cumulative


static func _sample_route_distance(points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	if distance <= 0.0:
		return points[0]
	if distance >= cumulative[cumulative.size() - 1]:
		return points[points.size() - 1]
	# Binary search the precomputed route arc lengths instead of rescanning
	# every segment from the beginning for every roadside placement sample.
	var low := 1
	var high := cumulative.size() - 1
	while low < high:
		var middle := int((low + high) / 2)
		if cumulative[middle] < distance:
			low = middle + 1
		else:
			high = middle
	var segment_index := low
	var segment_length := cumulative[segment_index] - cumulative[segment_index - 1]
	if segment_length <= 0.0001:
		return points[segment_index]
	var weight := (distance - cumulative[segment_index - 1]) / segment_length
	return points[segment_index - 1].lerp(points[segment_index], weight)


static func _route_tangent_at(points: PackedVector3Array, cumulative: PackedFloat32Array, distance: float, total: float) -> Vector3:
	var before := _sample_route_distance(points, cumulative, maxf(0.0, distance - 1.0))
	var after := _sample_route_distance(points, cumulative, minf(total, distance + 1.0))
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized()