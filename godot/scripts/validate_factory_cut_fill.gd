extends SceneTree

const ROUTE_PATH := "res://tracks/nakhodka/route.geojson"
const ROUTE_ORIGIN_LON := 132.851921
const ROUTE_ORIGIN_LAT := 42.782296
const TEST_START_M := 2685.0
const TEST_END_M := 2885.0
const ROAD_WIDTH_M := 6.0
const ASPHALT_CLEARANCE_M := 0.058
const SHOULDER_CLEARANCE_M := 0.060

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var parent := Node3D.new()
	parent.name = "FactoryCutFillTargetedValidation"
	root.add_child(parent)

	var route := RouteLoader.load_route(ROUTE_PATH)
	if route.size() < 100:
		_fail("Canonical route is unavailable.")
		return

	var terrain := TerrainBuilder.new()
	var terrain_result: Dictionary = await terrain.build(ROUTE_ORIGIN_LON, ROUTE_ORIGIN_LAT, parent, route)
	if not terrain_result.get("ok", false):
		_fail("DEM build failed: " + str(terrain_result.get("error", "unknown")))
		return

	var section := _extract_route_section(route, TEST_START_M, TEST_END_M)
	if section.size() < 100:
		_fail("Could not extract the complete 200 m factory route section.")
		return

	var max_natural_delta := 0.0
	var max_engineered_delta := 0.0
	var worst_station := -1
	var worst_left_height := 0.0
	var worst_right_height := 0.0
	var worst_left_cell := Vector2i.ZERO
	var worst_right_cell := Vector2i.ZERO
	for station in range(2690, 2881, 5):
		var center := _sample_route_at_distance(route, float(station))
		var tangent := _route_tangent(route, float(station))
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var left := center - side * 3.0
		var right := center + side * 3.0
		max_natural_delta = maxf(max_natural_delta, absf(
			terrain._base_mesh_height_for_local_position(right) -
			terrain._base_mesh_height_for_local_position(left)
		))
		var engineered_left := terrain.mesh_height_for_local_position(left)
		var engineered_right := terrain.mesh_height_for_local_position(right)
		var engineered_delta := absf(engineered_right - engineered_left)
		if engineered_delta > max_engineered_delta:
			max_engineered_delta = engineered_delta
			worst_station = station
			worst_left_height = engineered_left
			worst_right_height = engineered_right
			var left_px := terrain._origin_pixel.x + left.x * terrain._pixel_scale / terrain._ground_scale
			var left_py := terrain._origin_pixel.y + left.z * terrain._pixel_scale / terrain._ground_scale
			var right_px := terrain._origin_pixel.x + right.x * terrain._pixel_scale / terrain._ground_scale
			var right_py := terrain._origin_pixel.y + right.z * terrain._pixel_scale / terrain._ground_scale
			worst_left_cell = Vector2i(floori((left_px - terrain._mesh_grid_start_x) / float(terrain.PIXEL_STEP)), floori((left_py - terrain._mesh_grid_start_y) / float(terrain.PIXEL_STEP)))
			worst_right_cell = Vector2i(floori((right_px - terrain._mesh_grid_start_x) / float(terrain.PIXEL_STEP)), floori((right_py - terrain._mesh_grid_start_y) / float(terrain.PIXEL_STEP)))
	print("FACTORY TARGET: natural cross delta=%.3f m; engineered cross delta=%.3f m; worst station=%.1f m; left/right heights=%.3f/%.3f m; refined cells=%s/%s." % [max_natural_delta, max_engineered_delta, float(worst_station), worst_left_height, worst_right_height, str(terrain._factory_cut_fill_refined_heights.has(worst_left_cell)), str(terrain._factory_cut_fill_refined_heights.has(worst_right_cell))])
	if max_natural_delta < 0.20 or max_engineered_delta > 0.20:
		_fail("The 200 m cut/fill cross-section is outside its 0.20 m tolerance.")
		return

	var asphalt_material := RoadBuilder.create_asphalt_material()
	var asphalt: MeshInstance3D = await RoadBuilder.build_road(
		section, ROAD_WIDTH_M, 0.0, asphalt_material, terrain,
		ASPHALT_CLEARANCE_M, 0.5, 24
	)
	if asphalt.mesh == null or asphalt.mesh.get_surface_count() == 0:
		_fail("Factory asphalt mesh was not generated.")
		return
	parent.add_child(asphalt)
	var asphalt_range := _mesh_clearance_range(asphalt, terrain)
	print("FACTORY TARGET ASPHALT: vertices=%d clearance=%.3f–%.3f m." % [
		asphalt.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(),
		asphalt_range.x, asphalt_range.y
	])
	if asphalt_range.x < 0.055 or asphalt_range.y > 0.061:
		_fail("Factory asphalt does not follow the refined DEM at the expected 0.058 m clearance.")
		return

	var details: Node3D = await RoadBuilder.add_road_details(
		section, ROAD_WIDTH_M, parent, terrain, SHOULDER_CLEARANCE_M
	)
	if details == null:
		_fail("Factory road details were not generated.")
		return
	for strip_name in ["LeftCompactedShoulder", "RightCompactedShoulder", "LeftGravelVerge", "RightGravelVerge"]:
		var strip := details.find_child(strip_name, true, false) as MeshInstance3D
		if strip == null or strip.mesh == null or strip.mesh.get_surface_count() == 0:
			_fail("Missing factory shoulder strip: " + strip_name)
			return
		var strip_range := _mesh_clearance_range(strip, terrain)
		print("FACTORY TARGET %s: vertices=%d clearance=%.3f–%.3f m." % [
			strip_name, strip.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(),
			strip_range.x, strip_range.y
		])
		if strip_range.x < 0.015 or strip_range.y > 0.065:
			_fail(strip_name + " is outside the 0.015–0.065 m DEM clearance band.")
			return

	var centre_line := details.find_child("BrokenCentreLine", true, false) as MeshInstance3D
	if centre_line == null or centre_line.mesh == null or centre_line.mesh.get_surface_count() == 0:
		_fail("Factory centre line was not generated.")
		return
	var marking_range := _mesh_clearance_range(centre_line, terrain)
	print("FACTORY TARGET CENTRE LINE: clearance=%.3f–%.3f m." % [marking_range.x, marking_range.y])
	if marking_range.x < 0.068 or marking_range.y > 0.072:
		_fail("Factory centre line must sit 0.068–0.072 m above the refined DEM.")
		return

	print("FACTORY CUT-FILL TARGETED VALIDATION PASSED: 200 m asphalt, both compacted shoulders, both gravel verges and centre marking follow the refined DEM.")
	quit(0)

func _mesh_clearance_range(mesh_instance: MeshInstance3D, terrain: TerrainBuilder) -> Vector2:
	var vertices: PackedVector3Array = mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var minimum := INF
	var maximum := -INF
	for vertex in vertices:
		var clearance := vertex.y - terrain.mesh_height_for_local_position(vertex)
		minimum = minf(minimum, clearance)
		maximum = maxf(maximum, clearance)
	return Vector2(minimum, maximum)

func _extract_route_section(route: PackedVector3Array, start_m: float, end_m: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	var distance := start_m
	while distance < end_m - 0.0001:
		result.append(_sample_route_at_distance(route, distance))
		distance += 1.0
	result.append(_sample_route_at_distance(route, end_m))
	return result

func _sample_route_at_distance(route: PackedVector3Array, target_distance: float) -> Vector3:
	var remaining := maxf(target_distance, 0.0)
	for index in range(route.size() - 1):
		var a := route[index]
		var b := route[index + 1]
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		if length < 0.0001:
			continue
		if remaining <= length:
			return a.lerp(b, clampf(remaining / length, 0.0, 1.0))
		remaining -= length
	return route[route.size() - 1]

func _route_tangent(route: PackedVector3Array, distance: float) -> Vector3:
	var before := _sample_route_at_distance(route, maxf(distance - 1.0, 0.0))
	var after := _sample_route_at_distance(route, distance + 1.0)
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized() if tangent.length_squared() > 0.0001 else Vector3.FORWARD

func _fail(message: String) -> void:
	push_error("FACTORY CUT-FILL TARGETED VALIDATION FAILED: " + message)
	quit(1)
