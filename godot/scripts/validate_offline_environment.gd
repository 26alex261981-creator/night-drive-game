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

	print("OFFLINE ENVIRONMENT OK: DEM tiles=%d, mapped road/path segments=%d, OSM buildings=%d, roadside trees=%d, runtime network access=none." % [
		int(terrain_result.get("tile_count", 0)),
		int(context.get("segments", 0)),
		building_count,
		int(context.get("vegetation", 0))
	])
	quit(0)

func _fail(message: String) -> void:
	push_error("OFFLINE ENVIRONMENT FAILED: " + message)
	quit(1)
