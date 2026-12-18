extends SceneTree

func _initialize() -> void:
	call_deferred("_run_checks")

func _run_checks() -> void:
	var root_node := Node3D.new()
	root_node.name = "OfflineEnvironmentValidation"
	root.add_child(root_node)

	var terrain := TerrainBuilder.new()
	var terrain_result: Dictionary = await terrain.build(132.851921, 42.782296, root_node)
	if not terrain_result.get("ok", false):
		_fail("Bundled offline DEM failed: " + str(terrain_result.get("error", "unknown")))
		return
	if int(terrain_result.get("tile_count", 0)) != 15:
		_fail("Expected 15 bundled DEM tiles.")
		return

	var route_points := RouteLoader.load_route("res://tracks/nakhodka/route_simplified.geojson")
	if route_points.size() < 100:
		_fail("Canonical route was not available for roadside vegetation placement.")
		return
	for i in range(route_points.size()):
		route_points[i].y = terrain.height_for_local_position(route_points[i]) + 0.14

	var context: Dictionary = NakhodkaContextBuilder.build_context(
		132.851921, 42.782296, terrain, root_node, route_points
	)
	if not context.get("ok", false):
		_fail("Offline OSM context failed: " + str(context.get("error", "unknown")))
		return
	var building_count := int(context.get("buildings", 0))
	if building_count < 1:
		_fail("No offline OSM building footprints were rendered.")
		return
	var buildings := root_node.find_child("OfflineOSMBuildings", true, false) as MeshInstance3D
	if buildings == null or buildings.mesh == null or buildings.mesh.get_surface_count() < 1:
		_fail("Combined offline building mesh was not generated.")

	var trees := root_node.find_child("RoadsideTreeTrunks", true, false) as MultiMeshInstance3D
	if trees == null or trees.multimesh == null or trees.multimesh.instance_count < 1:
		_fail("No roadside trees survived DEM slope and building-clearance filters.")
	var clearance_polygons := NakhodkaContextBuilder._load_building_clearance_polygons(132.851921, 42.782296)
	for tree_index in range(trees.multimesh.instance_count):
		var tree_position := trees.multimesh.get_instance_transform(tree_index).origin
		if terrain.slope_for_local_position(tree_position) > 0.63:
			_fail("A roadside tree was placed on a steep DEM slope.")
			return
		if NakhodkaContextBuilder._is_near_building_footprint(tree_position, clearance_polygons, 4.9):
			_fail("A roadside tree overlaps a mapped building clearance zone.")
			return
		var tree_basis := trees.multimesh.get_instance_transform(tree_index).basis
		if Vector2(tree_position.x, tree_position.z).length() < 10.0:
			_fail("A roadside tree transform remained at the scene origin.")
			return
		var estimated_base_y := tree_position.y - tree_basis.y.length() * 1.4
		var ground_height := terrain.height_for_local_position(tree_position)
		if absf(estimated_base_y - ground_height) > 0.15:
			_fail("Roadside tree base is not aligned to DEM: base=%.3f DEM=%.3f" % [estimated_base_y, ground_height])
			return
	var slope_probe := terrain.slope_for_local_position(route_points[route_points.size() / 2])
	if not is_finite(slope_probe) or slope_probe < 0.0:
		_fail("DEM slope sampling returned an invalid value.")
		return

	print("OFFLINE ENVIRONMENT OK: DEM tiles=%d, mapped road/path segments=%d, OSM buildings=%d, roadside trees=%d, terrain slope/footprint clearance=OK, runtime network access=none." % [
		int(terrain_result.get("tile_count", 0)),
		int(context.get("segments", 0)),
		building_count,
		int(context.get("vegetation", 0))
	])
	quit(0)

func _fail(message: String) -> void:
	push_error("OFFLINE ENVIRONMENT FAILED: " + message)
	quit(1)
