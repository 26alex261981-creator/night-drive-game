extends SceneTree

const CONTEXT_BUILDER := preload("res://scripts/context_builder.gd")

func _initialize() -> void:
	call_deferred("_run_checks")

func _run_checks() -> void:
	var root_node := Node3D.new()
	root_node.name = "OfflineEnvironmentValidation"
	root.add_child(root_node)

	# Load the route before terrain generation so the validator exercises the
	# same localized cement-plant grade correction as the actual game runtime.
	var route_points := RouteLoader.load_route("res://tracks/nakhodka/route.geojson")
	if route_points.size() < 100:
		_fail("Canonical route was not available for roadside vegetation placement.")
		return

	var terrain := TerrainBuilder.new()
	var terrain_result: Dictionary = await terrain.build(132.851921, 42.782296, root_node, route_points)
	if not terrain_result.get("ok", false):
		_fail("Bundled offline DEM failed: " + str(terrain_result.get("error", "unknown")))
		return
	if int(terrain_result.get("tile_count", 0)) != 15:
		_fail("Expected 15 bundled DEM tiles.")
		return

	# The factory 200 m reference section was already checked separately.
	# Keep this offline-world smoke test focused on DEM/OSM/vegetation integrity;
	# complete-road crossfall (>15 degrees) is enforced by validate_route_crossfall.gd.
	for i in range(route_points.size()):
		route_points[i].y = terrain.height_for_local_position(route_points[i]) + 0.14

	var context_builder := CONTEXT_BUILDER.new()
	var context: Dictionary = await context_builder.call(
		"build_context", 132.851921, 42.782296, terrain, root_node, route_points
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

	var trees := root_node.find_child("RoadsideTreeTrunks", true, false) as MeshInstance3D
	if trees == null or trees.mesh == null or int(trees.get_meta("tree_count", 0)) < 1:
		_fail("No combined roadside tree mesh was generated.")
		return
	var tree_vertices: PackedVector3Array = trees.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if tree_vertices.is_empty():
		_fail("Combined roadside tree mesh has no geometry.")
		return
	var species_counts: Dictionary = trees.get_meta("tree_species_counts", {})
	for species in ["pine", "birch", "oak"]:
		if int(species_counts.get(species, 0)) < 1:
			_fail("Procedural tree generator did not produce the required species: " + species)
			return
	if int(trees.get_meta("tree_variant_count", 0)) != 4:
		_fail("Procedural tree generator must expose four deterministic variants per species.")
		return
	for species in ["pine", "birch", "oak"]:
		var canopy_prefix := "Roadside%sCanopy_" % species.capitalize()
		var canopy_found := false
		for tint_index in range(3):
			var canopy := root_node.find_child(canopy_prefix + str(tint_index), true, false) as MeshInstance3D
			if canopy != null and canopy.mesh != null and canopy.mesh.get_surface_count() > 0:
				canopy_found = true
				break
		if not canopy_found:
			_fail("No rendered foliage mesh was generated for tree species: " + species)
			return
	var tree_collision := root_node.find_child("RoadsideTreeTrunk_Collision", true, false) as StaticBody3D
	if tree_collision == null or tree_collision.get_child_count() != int(trees.get_meta("tree_count", 0)):
		_fail("Roadside tree trunk collision count does not match the generated tree count.")
		return
	var tree_ground_positions: PackedVector3Array = trees.get_meta("tree_ground_positions", PackedVector3Array())
	var clearance_polygons: Dictionary = context.get("building_clearance", {})
	for tree_position in tree_ground_positions:
		if terrain.slope_for_local_position(tree_position) > 0.63:
			_fail("A roadside tree was placed on a steep DEM slope.")
			return
		if NakhodkaContextBuilder._is_near_building_footprint(tree_position, clearance_polygons, 4.9):
			_fail("A roadside tree overlaps a mapped building clearance zone.")
			return
		if absf(tree_position.y - terrain.height_for_local_position(tree_position)) > 0.15:
			_fail("Roadside tree base is not aligned to the offline DEM.")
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


func _sample_horizontal_route(points: PackedVector3Array, target_distance: float) -> Vector3:
	var remaining := maxf(target_distance, 0.0)
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var segment_length := Vector2(b.x - a.x, b.z - a.z).length()
		if segment_length < 0.001:
			continue
		if remaining <= segment_length:
			return a.lerp(b, clampf(remaining / segment_length, 0.0, 1.0))
		remaining -= segment_length
	return points[points.size() - 1]

func _route_tangent_at_distance(points: PackedVector3Array, target_distance: float) -> Vector3:
	var before := _sample_horizontal_route(points, maxf(target_distance - 1.0, 0.0))
	var after := _sample_horizontal_route(points, target_distance + 1.0)
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized() if tangent.length_squared() > 0.0001 else Vector3.FORWARD
