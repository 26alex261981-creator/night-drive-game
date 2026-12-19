extends SceneTree

func _initialize() -> void:
	call_deferred("_run_checks")

func _run_checks() -> void:
	print("SMOKE 1: begin")
	if int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)) != 2:
		_fail("Mobile graphics profile must enable 4x MSAA.")
		return
	if int(ProjectSettings.get_setting("rendering/textures/default_filters/anisotropic_filtering_level", 0)) != 3:
		_fail("Mobile graphics profile must enable 8x anisotropic filtering.")
		return
	var test_root := Node3D.new()
	test_root.name = "AutomatedSmokeTest"
	root.add_child(test_root)

	print("SMOKE 2: building isolated road-builder fixture (not a game track)")
	var smoke_road_points := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -120.0)
	])
	var material := StandardMaterial3D.new()
	var road := RoadBuilder.build_road(smoke_road_points, 12.0, 0.1, material)
	if road.mesh == null or road.mesh.get_surface_count() == 0:
		_fail("Road mesh was not generated.")
		return
	test_root.add_child(road)

	print("SMOKE 4: road built, adding collision")
	var road_collision := RoadBuilder.add_mesh_collision(road, test_root)
	print("SMOKE 5: adding road details")
	var road_details := RoadBuilder.add_road_details(smoke_road_points, 12.0, test_root)
	print("SMOKE 6: road details built")
	if road_details.get_child_count() < 5:
		_fail("Road shoulders and lane marking details were not generated.")
		return
	var collidable_verges := 0
	for detail_child in road_details.get_children():
		if detail_child is StaticBody3D and detail_child.get_child_count() > 0:
			collidable_verges += 1
	if collidable_verges < 4:
		_fail("Both compacted shoulders and gravel verges must have physical collision.")
		return
	var centre_line := road_details.find_child("BrokenCentreLine", true, false) as MeshInstance3D
	if centre_line == null or centre_line.mesh == null or centre_line.mesh.get_surface_count() == 0:
		_fail("Broken centre lane marking was not generated.")
		return
	var delineators := road_details.find_child("RoadDelineatorPosts", true, false) as MultiMeshInstance3D
	if delineators == null or delineators.multimesh == null or delineators.multimesh.instance_count < 2:
		_fail("Batched roadside delineator posts were not generated.")
		return
	if road_details.find_child("CurveGuardrailBeams", true, false) != null:
		_fail("Guardrails were incorrectly placed on a straight road.")
		return

	print("SMOKE 6A: validating guardrails on a sustained bend")
	var curved_points := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -10.0),
		Vector3(1.0, 0.0, -20.0),
		Vector3(5.0, 0.0, -29.0),
		Vector3(13.0, 0.0, -35.0),
		Vector3(23.0, 0.0, -37.0)
	])
	var curved_root := RoadBuilder.add_road_details(curved_points, 12.0, test_root)
	var guardrail_mesh := curved_root.find_child("CurveGuardrailBeams", true, false) as MeshInstance3D
	var guardrail_collision := curved_root.find_child("CurveGuardrail_Collision", true, false) as StaticBody3D
	var guardrail_posts := curved_root.find_child("CurveGuardrailPosts", true, false) as MultiMeshInstance3D
	if guardrail_mesh == null or guardrail_mesh.mesh == null or guardrail_mesh.mesh.get_surface_count() == 0:
		_fail("Guardrail beam mesh was not generated on a sustained bend.")
		return
	if guardrail_collision == null or guardrail_collision.get_child_count() < 1:
		_fail("Guardrail collision shapes were not generated on a sustained bend.")
		return
	if guardrail_posts == null or guardrail_posts.multimesh == null or guardrail_posts.multimesh.instance_count < 2:
		_fail("Guardrail support posts were not generated.")
		return

	var road_shape := road_collision.get_child(0) as CollisionShape3D
	if road_shape == null or road_shape.shape == null or not (road_shape.shape is ConcavePolygonShape3D):
		_fail("Road mesh collision was not generated.")
		return

	var ground_collision := RoadBuilder.add_flat_ground_collision(test_root, Vector2(8500.0, 8500.0))
	var ground_shape := ground_collision.get_child(0) as CollisionShape3D
	if ground_shape == null or not (ground_shape.shape is BoxShape3D):
		_fail("Fallback ground collision was not generated.")
		return

	print("SMOKE 7: loading approved imported Subaru GLB through vehicle controller")
	var levorg_scene := load("res://scenes/vehicles/levorg_vm4_glb.tscn") as PackedScene
	if levorg_scene == null:
		_fail("Approved Subaru GLB wrapper scene failed to load.")
		return
	var car := VehicleController.new()
	car.vehicle_model_scene = levorg_scene
	test_root.add_child(car)
	if car.get_node_or_null("VehicleModel") == null or car._model_body == null:
		_fail("Approved Subaru GLB was not attached by VehicleController.")
		return
	if not car._model_wheels.is_empty():
		_fail("Merged GLB wheel geometry must use static-wheel visual mode.")
		return
	var levorg_imported_meshes := car._model_root.find_children("*", "MeshInstance3D", true, false)
	if levorg_imported_meshes.size() < 10:
		_fail("Subaru GLB import contains too few mesh nodes: %d." % levorg_imported_meshes.size())
		return
	if car._model_root.find_child("license_plate_rear_GOST_1", true, false) == null:
		_fail("Subaru GLB rear registration plate mesh is missing.")
		return
	if car.get_node_or_null("BodyMesh") != null or car.get_node_or_null("CabinMesh") != null:
		_fail("Legacy procedural body/cabin meshes must not be generated in the production controller.")
		return
	for wheel_marker in car._wheel_nodes:
		if wheel_marker is MeshInstance3D:
			_fail("Physics wheel contact markers must not create hidden procedural wheel visuals.")
			return
	if car.get_node_or_null("FollowCamera") == null or car.get_node_or_null("ChassisCollision") == null:
		_fail("Subaru controller lost its camera or physics chassis.")
		return
	if car._wheel_nodes.size() != 4:
		_fail("Subaru controller must retain four independent physics wheel probes.")
		return
	if car._tail_lamp_shader_materials.is_empty():
		_fail("Subaru original rear lamp shader was not initialized.")
		return
	car._update_lighting_for_drive_state(0.0, -1.0, 0.0)
	if not car.reverse_gear_engaged:
		_fail("Reverse drive input must remain available.")
		return
	if car.brake_lights_active or car.reverse_lights_active:
		_fail("Reverse driving must not illuminate brake or reverse lamps.")
		return
	if float(car._tail_lamp_shader_materials[0].get_shader_parameter("reverse_level")) != 0.0:
		_fail("Reverse-lamp shader emission must remain disabled while reversing.")
		return
	car._update_lighting_for_drive_state(1.0, 0.0, 10.0)
	if not car.brake_lights_active or car.reverse_lights_active:
		_fail("Brake input while moving forward must activate red brake lamps only.")
		return
	car._update_lighting_for_drive_state(0.0, 0.0, 0.0)
	if car.brake_lights_active or car.reverse_lights_active:
		_fail("Brake lamps must return to idle after brake input stops.")
		return
	car._apply_lighting_state(false, false)
	if not is_equal_approx(car._tail_lamp_shader_materials[0].get_shader_parameter("running_level"), 0.32):
		_fail("Subaru running-light level is incorrect.")
		return
	car._apply_lighting_state(true, false)
	print("BRAKE DIAGNOSTIC: active=%s shader_count=%d brake_level=%s" % [str(car.brake_lights_active), car._tail_lamp_shader_materials.size(), str(car._tail_lamp_shader_materials[0].get_shader_parameter("brake_level"))])
	if not car.brake_lights_active or float(car._tail_lamp_shader_materials[0].get_shader_parameter("brake_level")) < 11.0:
		_fail("Subaru brake-light level did not increase.")
		return
	car._apply_lighting_state(false, true)
	if car.reverse_lights_active or car._tail_lamp_shader_materials[0].get_shader_parameter("reverse_level") != 0.0:
		_fail("Reverse lamp channel must remain disabled.")
		return
	car._apply_lighting_state(true, true)
	if not car.brake_lights_active or car.reverse_lights_active:
		_fail("Only brake lamps may activate.")
		return

	print("SMOKE 8: loading approved imported Honda GLB")
	var honda_scene := load("res://scenes/vehicles/honda_crz_zf2_glb.tscn") as PackedScene
	if honda_scene == null:
		_fail("Approved Honda GLB wrapper scene failed to load.")
		return
	var honda := honda_scene.instantiate() as Node3D
	test_root.add_child(honda)
	var honda_meshes := honda.find_children("*", "MeshInstance3D", true, false)
	if honda_meshes.size() < 10:
		_fail("Honda GLB import contains too few mesh nodes: %d." % honda_meshes.size())
		return
	if honda.find_child("license_plate_rear_GOST_1A", true, false) == null:
		_fail("Honda GLB rear registration plate mesh is missing.")
		return
	if honda.find_child("license_plate_front_GOST_1A", true, false) == null:
		_fail("Honda GLB front registration plate mesh is missing.")
		return
	var honda_lighting_car := VehicleController.new()
	honda_lighting_car.vehicle_model_scene = honda_scene
	honda_lighting_car.enable_camera = false
	test_root.add_child(honda_lighting_car)
	if honda_lighting_car._tail_lamp_materials.is_empty() or honda_lighting_car._tail_lamp_shader_materials.is_empty():
		_fail("Honda original rear red/clear lamp materials were not initialized.")
		return
	honda_lighting_car._update_lighting_for_drive_state(0.0, -1.0, 0.0)
	if not honda_lighting_car.reverse_gear_engaged or honda_lighting_car.reverse_lights_active:
		_fail("Honda must drive in reverse without illuminating reverse lamps.")
		return
	honda_lighting_car._apply_lighting_state(true, false)
	if not honda_lighting_car.brake_lights_active or honda_lighting_car._tail_lamp_materials[0].emission_energy_multiplier < 2.0:
		_fail("Honda brake lights did not brighten the original red lens.")
		return
	honda_lighting_car._apply_lighting_state(false, true)
	if honda_lighting_car.reverse_lights_active or honda_lighting_car._tail_lamp_shader_materials[0].get_shader_parameter("reverse_level") != 0.0:
		_fail("Honda reverse lamp channel must remain disabled.")
		return
	honda_lighting_car._apply_lighting_state(true, true)
	if not honda_lighting_car.brake_lights_active or honda_lighting_car.reverse_lights_active:
		_fail("Honda must activate brake lamps only.")
		return

	print("SMOKE 9: Honda checked, loading showroom")
	var showroom_scene := load("res://scenes/vehicle_showroom.tscn") as PackedScene
	if showroom_scene == null:
		_fail("Vehicle showroom scene failed to load.")
		return
	var showroom := showroom_scene.instantiate() as Node3D
	test_root.add_child(showroom)
	if showroom.get_node_or_null("ShowroomCamera") == null or showroom.get_node_or_null("Subaru_Levorg_VM4_2014") == null or showroom.get_node_or_null("Honda_CR-Z_ZF2_2013") == null:
		_fail("Vehicle showroom did not instantiate both display cars and camera.")
		return

	print("SMOKE 10: showroom checked")
	var buildings_file := FileAccess.open("res://data/nakhodka-buildings.geojson", FileAccess.READ)
	if buildings_file == null:
		_fail("Bundled offline building footprints are missing.")
		return
	var buildings_data = JSON.parse_string(buildings_file.get_as_text())
	if typeof(buildings_data) != TYPE_DICTIONARY or buildings_data.get("features", []).size() < 1:
		_fail("Bundled offline building footprints are invalid or empty.")
		return
	var export_preset := FileAccess.open("res://export_presets.cfg", FileAccess.READ)
	if export_preset == null:
		_fail("Android export preset is missing.")
		return
	var export_text := export_preset.get_as_text()
	if not export_text.contains("permissions/internet=false") or export_text.contains("permissions/internet=true"):
		_fail("Android build must not request the INTERNET permission.")
		return

	print("SMOKE 11: instantiate the actual Nakhodka race scene with bundled route and DEM")
	var race_scene := load("res://scenes/main.tscn") as PackedScene
	if race_scene == null:
		_fail("Main Nakhodka race scene failed to load.")
		return
	var race := race_scene.instantiate() as Node3D
	root.add_child(race)
	await process_frame
	var world_sun := race.get_node_or_null("WorldSun") as DirectionalLight3D
	if world_sun == null or not world_sun.shadow_enabled:
		_fail("World sun must retain real-time shadows.")
		return
	if world_sun.directional_shadow_mode != DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS or not is_equal_approx(world_sun.directional_shadow_max_distance, 320.0):
		_fail("Mobile shadow profile must use two splits and a 320 m range.")
		return
	if race.get_node_or_null("CanonicalRoadCenterline") == null:
		_fail("Actual race scene did not build the canonical road.")
		return
	if race.get_node_or_null("CanonicalRoadCenterline_Collision") == null:
		_fail("Actual race scene did not build road collision.")
		return
	if race.get_node_or_null("DEM_Terrain_15_Offline") == null:
		_fail("Actual race scene did not build bundled offline DEM terrain.")
	var roadside_grass := race.get_node_or_null("RoadsideGrassTufts") as MultiMeshInstance3D
	var roadside_shrubs := race.get_node_or_null("RoadsideShrubClusters") as MultiMeshInstance3D
	var roadside_rocks := race.get_node_or_null("RoadsideRockOutcrops") as MultiMeshInstance3D
	var roadside_rock_collision := race.get_node_or_null("RoadsideRock_Collision") as StaticBody3D
	var roadside_tree_collision := race.get_node_or_null("RoadsideTreeTrunk_Collision") as StaticBody3D
	if roadside_grass == null or roadside_grass.multimesh == null or roadside_grass.multimesh.instance_count < 100:
		_fail("Roadside ground cover did not generate enough instanced grass tufts.")
		return
	if roadside_shrubs == null or roadside_shrubs.multimesh == null or roadside_shrubs.multimesh.instance_count < 100:
		_fail("Roadside shrub clusters were not generated in sufficient numbers.")
		return
	if roadside_rocks == null or roadside_rocks.multimesh == null or roadside_rocks.multimesh.instance_count < 10:
		_fail("Roadside low-poly rock outcrops were not generated.")
		return
	for scenery_item in [roadside_grass, roadside_shrubs, roadside_rocks]:
		if not scenery_item.multimesh.use_colors:
			_fail("Roadside vegetation and rocks must use per-instance color variation.")
			return
		var scenery_material := scenery_item.material_override as StandardMaterial3D
		if scenery_material == null or not scenery_material.vertex_color_use_as_albedo:
			_fail("Roadside scenery material must display its per-instance colors.")
			return
	if roadside_rock_collision == null or roadside_rock_collision.get_child_count() != roadside_rocks.multimesh.instance_count:
		_fail("Roadside rock visuals must have matching static collision shapes.")
		return
	var generated_rock_centers: PackedVector3Array = roadside_rocks.get_meta("rock_centers", PackedVector3Array())
	if generated_rock_centers.size() != roadside_rocks.multimesh.instance_count:
		_fail("Roadside rock visual and collision source counts do not match.")
		return
	for rock_index in range(roadside_rocks.multimesh.instance_count):
		var rock_collision := roadside_rock_collision.get_child(rock_index) as CollisionShape3D
		if rock_collision == null or not (rock_collision.shape is ConvexPolygonShape3D):
			_fail("Roadside rock collision must use a convex shape matching its low-poly visual.")
			return
		if rock_collision.position.distance_to(generated_rock_centers[rock_index]) > 0.01:
			_fail("Roadside rock collision %d is offset from its generated visual transform." % rock_index)
			return
	if roadside_tree_collision == null or roadside_tree_collision.get_child_count() < 10:
		_fail("Roadside tree trunks are missing their solid collision shapes.")
		return
	print("SCENERY CHECK: grass=%d shrubs=%d rocks=%d tree_colliders=%d rock_colliders=%d" % [
		roadside_grass.multimesh.instance_count,
		roadside_shrubs.multimesh.instance_count,
		roadside_rocks.multimesh.instance_count,
		roadside_tree_collision.get_child_count(),
		roadside_rock_collision.get_child_count()
	])
	var selection_layer := race.get_node_or_null("VehicleSelection")
	if selection_layer == null:
		_fail("Actual race scene did not display the start/vehicle-selection screen.")
		return
	var splash_node := selection_layer.get_node_or_null("NakhodkaSplashBackground") as TextureRect
	if splash_node == null or splash_node.texture == null:
		_fail("Bundled coastal splash artwork did not decode into a texture.")
		return
	var splash_aspect := float(splash_node.texture.get_width()) / maxf(float(splash_node.texture.get_height()), 1.0)
	if splash_node.texture.get_width() < 1000 or absf(splash_aspect - (1672.0 / 941.0)) > 0.015:
		_fail("Uploaded splash PNG dimensions/aspect do not match the approved artwork: %dx%d." % [splash_node.texture.get_width(), splash_node.texture.get_height()])
		return
	if selection_layer.get_node_or_null("NakhodkaSplashTitle") == null:
		_fail("Splash title panel is missing.")
		return
	if selection_layer.find_child("SelectSubaruButton", true, false) == null or selection_layer.find_child("SelectHondaButton", true, false) == null:
		_fail("Separate Subaru and Honda vehicle-selection buttons are missing.")
		return
	var terrain_sampler := race.get("_terrain_builder") as TerrainBuilder
	var actual_road := race.get_node_or_null("CanonicalRoadCenterline") as MeshInstance3D
	if terrain_sampler == null or actual_road == null or actual_road.mesh == null:
		_fail("Actual race scene is missing its DEM-aligned asphalt mesh.")
		return
	var asphalt_material := actual_road.material_override as StandardMaterial3D
	if asphalt_material == null or asphalt_material.cull_mode != BaseMaterial3D.CULL_DISABLED:
		_fail("Asphalt material must render from either side to prevent disappearing road surfaces.")
		return
	if not actual_road.visible or asphalt_material.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED:
		_fail("Asphalt must be visible and unlit on the mobile renderer.")
		return
	var road_arrays := actual_road.mesh.surface_get_arrays(0)
	var road_normals: PackedVector3Array = road_arrays[Mesh.ARRAY_NORMAL]
	if road_normals.is_empty():
		_fail("Asphalt mesh has no generated surface normals.")
		return
	var upward_normal_count := 0
	var positive_normal_count := 0
	var minimum_normal_y := 1.0
	var maximum_normal_y := -1.0
	for normal in road_normals:
		minimum_normal_y = minf(minimum_normal_y, normal.y)
		maximum_normal_y = maxf(maximum_normal_y, normal.y)
		if normal.y > 0.75:
			upward_normal_count += 1
		if normal.y > 0.0:
			positive_normal_count += 1
	var upward_ratio := float(upward_normal_count) / float(road_normals.size())
	var positive_ratio := float(positive_normal_count) / float(road_normals.size())
	print("ASPHALT NORMAL DIAGNOSTIC: vertices=%d upward=%.3f positive=%.3f min_y=%.3f max_y=%.3f" % [road_normals.size(), upward_ratio, positive_ratio, minimum_normal_y, maximum_normal_y])
	if positive_ratio < 0.95:
		_fail("Asphalt mesh normals have downward-facing majority; upward=%.3f positive=%.3f." % [upward_ratio, positive_ratio])
		return
	await physics_frame
	var road_route_for_probe: PackedVector3Array = race.get("_route_points")
	if road_route_for_probe.size() < 2:
		_fail("Canonical route unavailable for asphalt collision probe.")
		return
	var road_probe := road_route_for_probe[0].lerp(road_route_for_probe[1], 0.5)
	road_probe.y = terrain_sampler.mesh_height_for_local_position(road_probe) + 2.0
	var road_ray := PhysicsRayQueryParameters3D.create(road_probe, road_probe - Vector3.UP * 3.0)
	var road_hit := race.get_world_3d().direct_space_state.intersect_ray(road_ray)
	if road_hit.is_empty() or road_hit.collider != race.get_node_or_null("CanonicalRoadCenterline_Collision"):
		_fail("Vertical probe did not hit the asphalt collision first; hit=%s." % [str(road_hit.get("collider", null))])
		return
	var road_vertices: PackedVector3Array = actual_road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var minimum_road_clearance := INF
	var road_sample_stride := maxi(1, int(road_vertices.size() / 160))
	for vertex_index in range(0, road_vertices.size(), road_sample_stride):
		var road_vertex: Vector3 = road_vertices[vertex_index]
		minimum_road_clearance = minf(minimum_road_clearance, road_vertex.y - terrain_sampler.mesh_height_for_local_position(road_vertex))
	if minimum_road_clearance < 0.30:
		_fail("Asphalt mesh intersects the DEM terrain; minimum clearance %.3f m." % minimum_road_clearance)
		return
	if race.get_node_or_null("VehicleSelection") == null:
		_fail("Actual race scene did not show the vehicle selection screen.")
		return
	var live_route: PackedVector3Array = race.get("_route_points")
	if live_route.size() < 100:
		_fail("Actual race scene loaded too few route points: %d." % live_route.size())
		return

	# Exercise the real Subaru menu button: Subaru must become player and Honda AI rival.
	var subaru_button := race.get_node("VehicleSelection").find_child("SelectSubaruButton", true, false) as Button
	if subaru_button == null:
		_fail("Vehicle selection screen is missing its Subaru button.")
		return
	subaru_button.pressed.emit()
	await process_frame
	if race.get_node_or_null("Levorg_Player") == null:
		_fail("Choosing Subaru did not create the Levorg player.")
		return
	var subaru_player := race.get_node_or_null("Levorg_Player") as VehicleController
	if subaru_player == null or not subaru_player.enable_camera or subaru_player.get_node_or_null("FollowCamera") == null or not (subaru_player.get_node("FollowCamera") as Camera3D).current:
		_fail("Subaru player does not own the active follow camera.")
		return
	if subaru_player.mass != 1550.0 or subaru_player.vehicle_profile != VehicleController.VehicleProfile.SUBARU_LEVORG:
		_fail("Subaru player must use its VM4 turbo Lineartronic AWD profile and 1,550 kg reference mass.")
		return
	if subaru_player._get_driven_wheel_share(0) != 0.25 or subaru_player._get_driven_wheel_share(2) != 0.25:
		_fail("Subaru Levorg must distribute propulsion across all four wheels.")
		return
	var subaru_hub_distance := subaru_player._get_tire_radius() + 0.07
	if not is_equal_approx(subaru_player._get_suspension_travel_distance(subaru_hub_distance), 0.07):
		_fail("Subaru raycast suspension must account for its tire radius.")
		return
	var subaru_axle_contacts: Array[bool] = [true, true, false, false]
	if not subaru_player._can_apply_drive_forces(subaru_axle_contacts):
		_fail("Subaru AWD must retain propulsion when two wheels on one axle are grounded.")
		return
	var rival := race.get_node_or_null("Honda_CRZ_Rival") as VehicleController
	if rival == null or rival.mass != 1170.0 or rival.vehicle_profile != VehicleController.VehicleProfile.HONDA_CRZ:
		_fail("Honda rival must use its ZF2 hybrid CVT FWD profile and 1,170 kg reference mass.")
		return
	if rival._get_driven_wheel_share(0) != 0.5 or rival._get_driven_wheel_share(2) != 0.0:
		_fail("Honda CR-Z rival must drive only its front axle.")
		return
	if rival == null or not rival.ai_controlled or rival.enable_camera or rival.get_node_or_null("VehicleModel") == null:
		_fail("Choosing Subaru did not create the AI-controlled Honda CR-Z rival.")
		return
	if race.get_node_or_null("Rival_AI") == null or race.get_node_or_null("RaceHUD") == null:
		_fail("Subaru selection did not create the rival driver and race HUD.")
		return

	# Remove the first race actors and exercise the opposite choice on the same loaded route.
	race.get_node("Levorg_Player").free()
	race.get_node("Honda_CRZ_Rival").free()
	race.get_node("Rival_AI").free()
	race.get_node("RaceHUD").free()
	race.set("_checkpoint_positions", [])
	race.set("_checkpoint_forwards", [])
	race.set("_race_setup_complete", false)
	race.call("_start_race", true)
	await process_frame
	if race.get_node_or_null("Honda_CRZ_Player") == null:
		_fail("Choosing Honda did not create the Honda CR-Z player.")
		return
	var honda_player := race.get_node_or_null("Honda_CRZ_Player") as VehicleController
	if honda_player == null or honda_player.mass != 1170.0 or honda_player.vehicle_profile != VehicleController.VehicleProfile.HONDA_CRZ:
		_fail("Honda must use its ZF2 hybrid CVT vehicle profile and 1,170 kg reference mass.")
		return
	if honda_player._get_driven_wheel_share(0) != 0.5 or honda_player._get_driven_wheel_share(2) != 0.0:
		_fail("Honda CR-Z CVT must send propulsion only to the front axle.")
		return
	var honda_front_contacts: Array[bool] = [true, true, false, false]
	if not honda_player._can_apply_drive_forces(honda_front_contacts):
		_fail("Honda front-wheel drive must remain active when both front wheels are grounded.")
		return
	if honda_player._can_apply_tire_forces(2):
		_fail("Honda steering stability assist must still disable lateral tire forces with only two contacts.")
		return
	if honda_player._calculate_cvt_drive_force(1.0, 20.0) <= 0.0 or honda_player._calculate_cvt_drive_force(1.0, 80.0) <= 0.0:
		_fail("Honda hybrid CVT must generate positive drive force across its operating range.")
		return
	var honda_hub_distance := honda_player._get_tire_radius() + 0.07
	var honda_suspension_travel := honda_player._get_suspension_travel_distance(honda_hub_distance)
	if not is_equal_approx(honda_suspension_travel, 0.07) or not honda_player._is_wheel_in_contact(honda_suspension_travel):
		_fail("Honda raycast suspension must subtract tire radius before evaluating suspension travel.")
		return
	if honda_player._calculate_suspension_force(honda_suspension_travel, 0.0, 0) <= 0.0:
		_fail("Honda suspension must generate spring force at a valid compressed travel distance.")
		return
	var anti_roll_test := honda_player._calculate_anti_roll_adjustment(0.15, 0.05)
	if anti_roll_test.x <= 0.0 or anti_roll_test.y >= 0.0:
		_fail("Anti-roll bar must support the more-compressed side and unload the opposite side.")
		return
	if honda_player == null or not honda_player.enable_camera or honda_player.get_node_or_null("FollowCamera") == null or not (honda_player.get_node("FollowCamera") as Camera3D).current:
		_fail("Honda player does not own the active follow camera.")
		return
	if not is_equal_approx(honda_player.model_yaw_offset, PI) or not is_equal_approx(honda_player._model_root.rotation.y, PI):
		_fail("Honda visual model must be rotated 180 degrees to face the driving direction.")
		return
	var follow_camera := honda_player.get_node("FollowCamera") as Camera3D
	if not is_equal_approx(honda_player.suspension_rest_length, 0.20):
		_fail("Wheel suspension must measure compression from the wheel anchor, with a 0.20 m rest length.")
		return
	if honda_player._is_wheel_in_contact(honda_player.suspension_rest_length + 0.25):
		_fail("A wheel beyond suspension travel must not count as grounded while airborne.")
		return
	if not is_zero_approx(honda_player._calculate_suspension_force(honda_player.suspension_rest_length + 0.25, -20.0, 0)):
		_fail("Suspension damping must not push the chassis upward when the wheel is fully extended in mid-air.")
		return
	if honda_player._can_apply_tire_forces(2) or not honda_player._can_apply_tire_forces(3):
		_fail("Steering and tire forces must be disabled below three grounded wheels.")
		return
	for wheel_index in range(4):
		if honda_player._calculate_spring_rate(wheel_index) <= 0.0 or honda_player._calculate_damper_coefficient(wheel_index) <= 0.0:
			_fail("Each wheel must have positive sprung-mass-derived spring and damper coefficients.")
			return
	var loaded_front_force := honda_player._calculate_suspension_force(honda_player.suspension_rest_length - 0.10, 0.0, 0)
	var loaded_rear_force := honda_player._calculate_suspension_force(honda_player.suspension_rest_length - 0.10, 0.0, 2)
	if loaded_front_force <= 0.0 or loaded_rear_force <= 0.0:
		_fail("Suspension must produce positive spring force under normal compression.")
		return
	var front_force_limit := honda_player._get_wheel_sprung_mass(0) * 9.81 * 3.0
	var rear_force_limit := honda_player._get_wheel_sprung_mass(2) * 9.81 * 3.0
	if loaded_front_force > front_force_limit or loaded_rear_force > rear_force_limit:
		_fail("Suspension force must remain within the sprung-mass-based bump-force limit.")
		return
	if follow_camera.position.distance_to(Vector3(0.0, 2.0, 3.65)) > 0.01 or follow_camera.fov > 65.0 or follow_camera.far < 6000.0:
		_fail("Follow camera must use the slightly wider vehicle framing.")
		return
	honda_player.touch_actions["steer_left"] = 1.0
	if honda_player._get_player_steer_input() <= 0.0:
		_fail("Left steering input must produce a positive left steering command.")
		return
	honda_player.touch_actions["steer_left"] = 0.0
	honda_player.touch_actions["steer_right"] = 1.0
	if honda_player._get_player_steer_input() >= 0.0:
		_fail("Right steering input must produce a negative right steering command.")
		return
	honda_player.touch_actions["steer_right"] = 0.0
	var honda_rival := race.get_node_or_null("Levorg_Rival") as VehicleController
	if honda_rival == null or not honda_rival.ai_controlled or honda_rival.enable_camera or honda_rival.get_node_or_null("VehicleModel") == null:
		_fail("Choosing Honda did not create the AI-controlled Subaru Levorg rival.")
		return
	if race.get_node_or_null("Rival_AI") == null or race.get_node_or_null("RaceHUD") == null:
		_fail("Honda selection did not create the rival driver and race HUD.")
		return
	var rival_driver := race.get_node("Rival_AI") as RivalDriver
	var rival_start := honda_rival.global_position
	# Use a straight isolated route so the steering-sign test is independent
	# of the real track's first bend or junction geometry.
	var steering_test_vehicle := VehicleController.new()
	steering_test_vehicle.enable_camera = false
	test_root.add_child(steering_test_vehicle)
	steering_test_vehicle.global_basis = Basis.IDENTITY
	var steering_test_route := PackedVector3Array([
		Vector3.ZERO, Vector3(0.0, 0.0, -5.0), Vector3(0.0, 0.0, -10.0),
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, -30.0)
	])
	var steering_test_driver := RivalDriver.new()
	steering_test_driver.setup(steering_test_vehicle, steering_test_route)
	steering_test_vehicle.global_position = Vector3(2.0, 0.0, 0.0)
	steering_test_driver._physics_process(1.0 / 60.0)
	if steering_test_vehicle.ai_steer <= 0.0:
		_fail("AI must steer left when the route centerline is to the vehicle's left.")
		return
	steering_test_vehicle.global_position = Vector3(-2.0, 0.0, 0.0)
	steering_test_driver.progress_distance = 0.0
	steering_test_driver._physics_process(1.0 / 60.0)
	if steering_test_vehicle.ai_steer >= 0.0:
		_fail("AI must steer right when the route centerline is to the vehicle's right.")
		return
	steering_test_vehicle.queue_free()
	var player_start := honda_player.global_position
	honda_player.touch_actions["accelerate"] = 1.0
	await create_timer(2.5).timeout
	honda_player.touch_actions["accelerate"] = 0.0
	var player_distance := honda_player.global_position.distance_to(player_start)
	var player_speed := honda_player.linear_velocity.length() * 3.6
	print("TOUCH INPUT DIAGNOSTIC: moved=%.2f m speed=%.1f km/h." % [player_distance, player_speed])
	if player_distance < 1.0 or player_speed < 5.0:
		_fail("Player did not move under simulated mobile accelerator input.")
		return
	var road_height_under_car := terrain_sampler.mesh_height_for_local_position(honda_player.global_position) + 0.368
	var car_clearance := honda_player.global_position.y - road_height_under_car
	var uprightness := honda_player.global_transform.basis.y.dot(Vector3.UP)
	print("SUSPENSION DIAGNOSTIC: road_clearance=%.3f m uprightness=%.3f vertical_speed=%.3f m/s angular=%s" % [car_clearance, uprightness, honda_player.linear_velocity.y, str(honda_player.angular_velocity)])
	if car_clearance < -0.15 or car_clearance > 0.45:
		_fail("Player chassis left the road suspension envelope: %.3f m." % car_clearance)
		return
	if uprightness < 0.92 or absf(honda_player.angular_velocity.x) > 0.9 or absf(honda_player.angular_velocity.z) > 0.9:
		_fail("Player vehicle tipped or rolled during straight-line acceleration.")
		return
	print("AI DIAGNOSTIC: pos=%s start=%s velocity=%s speed=%.2f km/h throttle=%.2f brake=%.2f steer=%.2f progress=%.1f m" % [str(honda_rival.global_position), str(rival_start), str(honda_rival.linear_velocity), honda_rival.linear_velocity.length() * 3.6, honda_rival.ai_throttle, honda_rival.ai_brake, honda_rival.ai_steer, (race.get_node("Rival_AI") as RivalDriver).progress_distance])
	if honda_rival.global_position.distance_to(rival_start) < 1.0 or honda_rival.linear_velocity.length() * 3.6 < 5.0:
		_fail("Subaru AI rival did not accelerate along the route during the live-scene simulation.")
		return
	print("AI RIVAL DRIVE OK: moved %.1f m, speed %.1f km/h." % [honda_rival.global_position.distance_to(rival_start), honda_rival.linear_velocity.length() * 3.6])
	var ai_route_target := rival_driver._sample_route(rival_driver.progress_distance)
	var ai_lateral_error := Vector2(honda_rival.global_position.x - ai_route_target.x, honda_rival.global_position.z - ai_route_target.z).length()
	print("AI ROUTE TRACKING: progress=%.1f m lateral_error=%.2f m." % [rival_driver.progress_distance, ai_lateral_error])
	if ai_lateral_error > 6.0:
		_fail("AI rival left the canonical route corridor: lateral error %.2f m." % ai_lateral_error)
		return
	print("ACTUAL RACE SCENE OK: route vertices=%d, DEM terrain=OK, road mesh/collision=OK, Subaru/Honda player selection and automatic rival swap=OK, race HUD=OK." % live_route.size())
	print("GAME SMOKE TEST OK: road fixture points=%d, road width=12m, road surfaces=%d, road collision=OK, offline buildings=%d, fallback ground=OK, Levorg + Honda CR-Z models/plates/four wheels + showroom=OK, full race scene=OK." % [smoke_road_points.size(), road.mesh.get_surface_count(), buildings_data.get("features", []).size()])
	quit(0)

func _fail(message: String) -> void:
	push_error("GAME SMOKE TEST FAILED: " + message)
	quit(1)

func _make_test_vehicle_model() -> PackedScene:
	var root_node := Node3D.new()
	root_node.name = "TestVehicleModel"
	var body := MeshInstance3D.new()
	body.name = "body"
	body.mesh = BoxMesh.new()
	root_node.add_child(body)
	body.owner = root_node
	var wheel_names := ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"]
	for wheel_name in wheel_names:
		var wheel := MeshInstance3D.new()
		wheel.name = wheel_name
		wheel.mesh = CylinderMesh.new()
		root_node.add_child(wheel)
		wheel.owner = root_node
	var packed := PackedScene.new()
	var pack_error := packed.pack(root_node)
	root_node.free()
	if pack_error != OK:
		_fail("Could not pack custom vehicle model fixture.")
	return packed
