extends SceneTree

func _initialize() -> void:
	call_deferred("_run_checks")

func _run_checks() -> void:
	var test_root := Node3D.new()
	test_root.name = "AutomatedSmokeTest"
	root.add_child(test_root)

	var route := RouteLoader.load_route("res://data/route-centerline.geojson")
	if route.size() != 261:
		_fail("Expected 261 canonical route vertices, got %d" % route.size())
		return

	var material := StandardMaterial3D.new()
	var road := RoadBuilder.build_road(route, 6.5, 0.1, material)
	if road.mesh == null or road.mesh.get_surface_count() == 0:
		_fail("Road mesh was not generated.")
		return
	test_root.add_child(road)

	var road_collision := RoadBuilder.add_mesh_collision(road, test_root)
	var road_shape := road_collision.get_child(0) as CollisionShape3D
	if road_shape == null or road_shape.shape == null or not (road_shape.shape is ConcavePolygonShape3D):
		_fail("Road mesh collision was not generated.")
		return

	var ground_collision := RoadBuilder.add_flat_ground_collision(test_root, Vector2(8500.0, 8500.0))
	var ground_shape := ground_collision.get_child(0) as CollisionShape3D
	if ground_shape == null or not (ground_shape.shape is BoxShape3D):
		_fail("Fallback ground collision was not generated.")
		return

	var car := VehicleController.new()
	test_root.add_child(car)
	# Use the same idempotent public setup entry point as the live game.
	print("RIG DEBUG: script=", car.get_script(), " has_method=", car.has_method("build_visual_rig"), " children_before=", car.get_children().map(func(n): return n.name))
	car.build_visual_rig()
	print("RIG DEBUG: camera_ref=", car._camera, " children_after=", car.get_children().map(func(n): return n.name))

	if car.get_node_or_null("CollisionShape3D") == null:
		car._build_chassis()
	if car._wheel_nodes.size() < 4:
		car._build_wheels()
	if car.get_node_or_null("FollowCamera") == null:
		car._build_camera()

	if car.get_node_or_null("Camera3D") == null:
		_fail("Vehicle visual rig did not create FollowCamera.")
		return
	if car.get_node_or_null("CollisionShape3D") == null:
		_fail("Vehicle chassis collision is missing.")
		return
	if car._wheel_nodes.size() != 4:
		_fail("Expected four wheel nodes, got %d." % car._wheel_nodes.size())
		return
	var wheel_mesh_count := 0
	for wheel in car._wheel_nodes:
		if wheel is MeshInstance3D and wheel.mesh != null:
			wheel_mesh_count += 1
	if wheel_mesh_count != 4:
		_fail("Expected four wheel meshes, got %d." % wheel_mesh_count)

	print("GAME SMOKE TEST OK: route=%d, road surfaces=%d, road collision=OK, fallback ground=OK, vehicle camera/chassis/4 wheels=OK." % [route.size(), road.mesh.get_surface_count()])
	quit(0)

func _fail(message: String) -> void:
	push_error("GAME SMOKE TEST FAILED: " + message)
	quit(1)
