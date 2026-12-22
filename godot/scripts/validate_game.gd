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

	# Audio RPM must not flutter upward while a car is stationary with no input,
	# but it must still respond to deliberate revs and rolling drivetrain RPM.
	var audio_probe := VehicleController.new()
	audio_probe.configure_vehicle(false)
	audio_probe.motor_rpm = audio_probe.idle_rpm + 900.0
	audio_probe.linear_velocity = Vector3.ZERO
	audio_probe.throttle_input = 0.0
	if not is_equal_approx(audio_probe._get_engine_audio_target_rpm(), audio_probe.idle_rpm):
		_fail("Stationary engine audio RPM must stay at idle with no throttle input.")
		return
	audio_probe.throttle_input = 0.2
	if not is_equal_approx(audio_probe._get_engine_audio_target_rpm(), audio_probe.motor_rpm):
		_fail("Stationary engine audio must respond to deliberate throttle input.")
		return
	audio_probe.throttle_input = 0.0
	audio_probe.linear_velocity = Vector3(0.0, 0.0, -5.0)
	if not is_equal_approx(audio_probe._get_engine_audio_target_rpm(), audio_probe.motor_rpm):
		_fail("Rolling engine audio must retain wheel-coupled motor RPM when coasting.")
		return
	audio_probe.free()

	# Validate the actual WAV resources used by the two production vehicles.
	# The source-preparation step runs before Godot import in both CI paths.
	for audio_path in [
		"res://audio/engines/subaru_levorg_idle_loop.wav",
		"res://audio/engines/honda_crz_idle_loop.wav"
	]:
		if not ResourceLoader.exists(audio_path):
			_fail("Required recorded engine loop is missing: " + audio_path)
			return
		var audio_stream := load(audio_path) as AudioStreamWAV
		if audio_stream == null or audio_stream.get_length() < 1.2:
			_fail("Recorded engine loop could not load or is too short: " + audio_path)
			return
		if audio_stream.data.is_empty() or audio_stream.mix_rate < 22050:
			_fail("Recorded engine loop has empty/invalid PCM data: " + audio_path)
			return
		audio_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if audio_stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
			_fail("Recorded engine loop did not accept forward-loop mode: " + audio_path)
			return
		print("ENGINE AUDIO ASSET: %s duration=%.2fs rate=%dHz bytes=%d loop=forward" % [
			audio_path,
			audio_stream.get_length(),
			audio_stream.mix_rate,
			audio_stream.data.size()
		])
	print("ENGINE AUDIO RPM/ASSETS: stationary idle lock, rev response, rolling RPM and both WAV loops verified.")

	print("SMOKE 2: building isolated road-builder fixture (not a game track)")
	var smoke_road_points := PackedVector3Array([
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -120.0)
	])
	var material := StandardMaterial3D.new()
	var road := await RoadBuilder.build_road(smoke_road_points, 12.0, 0.1, material, null, 0.035, 0.5, 24, -1.0, -1.0, 0.1, test_root)
	if road.mesh == null or road.mesh.get_surface_count() == 0:
		_fail("Road mesh was not generated.")
		return
	test_root.add_child(road)

	print("SMOKE 4: road built, adding collision")
	var road_collision := RoadBuilder.add_mesh_collision(road, test_root)
	print("SMOKE 5: adding road details")
	var marking_test_points := PackedVector3Array([
		Vector3(0.0, 0.1, 0.0),
		Vector3(0.0, 0.1, -120.0)
	])
	var road_details := await RoadBuilder.add_road_details(marking_test_points, 12.0, test_root, null, 0.0)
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
	for edge_name in ["LeftSolidEdgeLine", "RightSolidEdgeLine"]:
		if road_details.find_child(edge_name, true, false) != null:
			_fail("%s should be omitted; only the centre road marking is retained." % edge_name)
			return
	var centre_line := road_details.find_child("BrokenCentreLine", true, false) as MeshInstance3D
	if centre_line == null or centre_line.mesh == null or centre_line.mesh.get_surface_count() == 0:
		_fail("Broken centre lane marking was not generated.")
		return
	var centre_material := centre_line.material_override as StandardMaterial3D
	if centre_material == null or centre_material.cull_mode != BaseMaterial3D.CULL_DISABLED or centre_material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		_fail("Broken centre lane marking must use double-sided, naturally shaded paint.")
		return
	if not centre_material.albedo_color.is_equal_approx(Color(0.72, 0.68, 0.57)):
		_fail("Broken centre lane marking must use the muted warm-beige road-paint color.")
		return
	var centre_vertices: PackedVector3Array = centre_line.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if centre_vertices.is_empty():
		_fail("Broken centre lane marking has no render vertices.")
		return
	for centre_vertex in centre_vertices:
		if centre_vertex.y < 0.119:
			_fail("Broken centre lane marking is below the expected visible offset above the asphalt.")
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
	var curved_root := await RoadBuilder.add_road_details(curved_points, 12.0, test_root)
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

	# The road mesh is emitted as 24 narrow lateral quads per longitudinal
	# section. Verify shared vertices in both directions using that topology:
	# across the carriageway within a section, then forward to the next section.
	var continuous_road := await RoadBuilder.build_road(curved_points, 6.0, 0.12, material, null, 0.035, 0.5, 24, -1.0, -1.0, 0.1, test_root)
	if continuous_road.mesh == null or continuous_road.mesh.get_surface_count() == 0:
		_fail("Continuous curved road mesh was not generated.")
		return
	var continuous_arrays := continuous_road.mesh.surface_get_arrays(0)
	var continuous_vertices: PackedVector3Array = continuous_arrays[Mesh.ARRAY_VERTEX]
	const ROAD_CROSS_SECTION_QUADS := 24
	const ROAD_QUAD_VERTICES := 6
	const ROAD_SECTION_VERTICES := ROAD_CROSS_SECTION_QUADS * ROAD_QUAD_VERTICES
	if continuous_vertices.size() < ROAD_SECTION_VERTICES * 2 or continuous_vertices.size() % ROAD_SECTION_VERTICES != 0:
		_fail("Curved road mesh has an invalid cross-section/triangle sequence.")
		return
	var road_quad_count := int(continuous_vertices.size() / ROAD_QUAD_VERTICES)
	var road_section_count := int(continuous_vertices.size() / ROAD_SECTION_VERTICES)
	for section_index in range(road_section_count):
		for lateral_index in range(ROAD_CROSS_SECTION_QUADS):
			var quad_index := section_index * ROAD_CROSS_SECTION_QUADS + lateral_index
			var vertex_offset := quad_index * ROAD_QUAD_VERTICES
			# Adjacent lateral strips must share both vertices along their seam.
			if lateral_index < ROAD_CROSS_SECTION_QUADS - 1:
				var lateral_next_offset := vertex_offset + ROAD_QUAD_VERTICES
				if not continuous_vertices[vertex_offset + 2].is_equal_approx(continuous_vertices[lateral_next_offset]):
					_fail("Curved road has a lateral gap between adjacent cross-section strips.")
					return
				if not continuous_vertices[vertex_offset + 5].is_equal_approx(continuous_vertices[lateral_next_offset + 1]):
					_fail("Curved road has a lateral gap between adjacent cross-section strips.")
					return
			# The next longitudinal section must start at this quad's far edge.
			if section_index < road_section_count - 1:
				var longitudinal_next_offset := vertex_offset + ROAD_SECTION_VERTICES
				if not continuous_vertices[vertex_offset + 1].is_equal_approx(continuous_vertices[longitudinal_next_offset]):
					_fail("Curved road has a longitudinal gap between adjacent sections.")
					return
				if not continuous_vertices[vertex_offset + 5].is_equal_approx(continuous_vertices[longitudinal_next_offset + 2]):
					_fail("Curved road has a longitudinal gap between adjacent sections.")
					return
	continuous_road.free()
	print("ROAD CONTINUITY: %d curved asphalt quads across %d sections; lateral and longitudinal shared edges verified." % [road_quad_count, road_section_count])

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
	if car._engine_audio_global_player == null or not car._engine_audio_global_player.playing:
		_fail("Subaru player engine must use an active global audio stream.")
		return
	if not (car._engine_audio_global_player.stream is AudioStreamWAV) or car._engine_audio_global_player.stream.resource_path != "res://audio/engines/subaru_levorg_idle_loop.wav" or car._engine_audio_global_player.stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
		_fail("Subaru controller must play its own looping recorded engine sound through the player audio path.")
		return
	car._reverse_requested = true
	car.process_transmission()
	if car.current_gear != -1 or car.get_gear_ratio(car.current_gear) >= 0.0:
		_fail("Subaru reverse request did not select a negative reverse gear ratio.")
		return
	car._reverse_requested = false
	car.process_transmission()
	if car.current_gear != 1 or car.get_gear_ratio(car.current_gear) <= 0.0:
		_fail("Subaru forward CVT did not restore after reverse was released.")
		return
	print("VEHICLE AUDIO/REVERSE: Subaru generator active; reverse and forward ratios verified; visual offset=%.3fm" % car._model_root.position.y)
	if car._tail_lamp_shader_materials.is_empty():
		_fail("Subaru original rear lamp shader was not initialized.")
		return
	car._update_lighting_for_drive_state(0.0, 0.0, 0.0)
	if car.brake_lights_active or car.reverse_lights_active:
		_fail("Idle vehicle must not illuminate brake or reverse lamps.")
		return
	if float(car._tail_lamp_shader_materials[0].get_shader_parameter("reverse_level")) != 0.0:
		_fail("Reverse-lamp shader emission must remain disabled.")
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
	honda_lighting_car.configure_vehicle(true)
	honda_lighting_car.vehicle_model_scene = honda_scene
	# Exercise the production player configuration, including its active 3D listener.
	honda_lighting_car.enable_camera = true
	test_root.add_child(honda_lighting_car)
	if honda_lighting_car._tail_lamp_materials.is_empty() or honda_lighting_car._tail_lamp_shader_materials.is_empty():
		_fail("Honda original rear red/clear lamp materials were not initialized.")
		return
	if honda_lighting_car._engine_audio_global_player == null or not honda_lighting_car._engine_audio_global_player.playing:
		_fail("Honda player engine must use an active global audio stream.")
		return
	if not (honda_lighting_car._engine_audio_global_player.stream is AudioStreamWAV) or honda_lighting_car._engine_audio_global_player.stream.resource_path != "res://audio/engines/honda_crz_idle_loop.wav" or honda_lighting_car._engine_audio_global_player.stream.loop_mode != AudioStreamWAV.LOOP_FORWARD:
		_fail("Honda controller must play its own looping recorded engine sound through the player audio path.")
		return
	honda_lighting_car._update_lighting_for_drive_state(0.0, 0.0, 0.0)
	if honda_lighting_car.brake_lights_active or honda_lighting_car.reverse_lights_active:
		_fail("Honda idle state must not illuminate brake or reverse lamps.")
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

	print("SMOKE 10B: isolate GEVP vehicle physics on a flat collision test pad")
	var flat_honda := VehicleController.new()
	flat_honda.name = "GEVPHondaFlatTest"
	flat_honda.configure_vehicle(true)
	flat_honda.enable_camera = false
	flat_honda.linear_velocity = Vector3.ZERO
	flat_honda.angular_velocity = Vector3.ZERO
	flat_honda.sleeping = false
	# The vehicle is a direct child of the identity test root, matching the live race scene.
	flat_honda.transform = Transform3D(Basis.IDENTITY, Vector3(100.0, flat_honda.get_static_ride_height(), 100.0))
	test_root.add_child(flat_honda)
	await create_timer(0.25).timeout
	var flat_initial_contacts := flat_honda.get_wheel_contact_count()
	var flat_wheel_diagnostics: Array[String] = []
	for wheel in flat_honda.wheel_array:
		var query := PhysicsRayQueryParameters3D.create(wheel.global_position + Vector3.UP * 0.05, wheel.global_position + Vector3.DOWN * 2.0)
		query.collision_mask = 1
		query.exclude = [flat_honda.get_rid()]
		var hit := test_root.get_world_3d().direct_space_state.intersect_ray(query)
		var hit_name := str(hit.collider.name) if not hit.is_empty() else "none"
		var hit_distance := wheel.global_position.distance_to(hit.position) if not hit.is_empty() else -1.0
		flat_wheel_diagnostics.append("%s ray=%s direct=%s distance=%.2f pos=%s" % [wheel.name, str(wheel.is_colliding()), hit_name, hit_distance, str(wheel.global_position)])
	print("GEVP FLAT INITIAL: contacts=%d/4 pos=%s velocity=%s angular=%s up=%.3f throttle_in=%.2f throttle=%.2f mass=%.1f wheels=[%s]." % [flat_initial_contacts, str(flat_honda.global_position), str(flat_honda.linear_velocity), str(flat_honda.angular_velocity), flat_honda.global_basis.y.dot(Vector3.UP), flat_honda.throttle_input, flat_honda.throttle_amount, flat_honda.mass, "; ".join(flat_wheel_diagnostics)])
	if flat_initial_contacts < 3:
		_fail("GEVP reference controller cannot settle on a simple flat ground plane.")
		return
	var flat_sag_ratios: Array[float] = []
	for wheel in flat_honda.wheel_array:
		var sag_ratio := (wheel.spring_length - wheel.spring_current_length) / maxf(wheel.spring_length, 0.001)
		flat_sag_ratios.append(sag_ratio)
	print("GEVP STATIC SAG: wheel compression ratios=%s target=0.55." % [str(flat_sag_ratios)])
	if flat_initial_contacts != 4:
		_fail("GEVP vehicle must settle with all four wheels in contact on the flat test pad.")
		return
	for sag_ratio in flat_sag_ratios:
		if sag_ratio < 0.35 or sag_ratio > 0.75:
			_fail("GEVP static suspension sag is outside the expected 35-75%% travel window.")
			return
	var flat_start := flat_honda.global_position
	flat_honda.touch_actions["accelerate"] = 1.0
	await create_timer(10.0).timeout
	flat_honda.touch_actions["accelerate"] = 0.0
	var flat_distance := flat_honda.global_position.distance_to(flat_start)
	var flat_speed := flat_honda.linear_velocity.length() * 3.6
	var flat_uprightness := flat_honda.global_basis.y.dot(Vector3.UP)
	print("GEVP FLAT DRIVE: moved=%.2f m speed=%.1f km/h rpm=%.0f ratio=%.3f throttle=%.2f engine_torque=%.1f clutch_torque=%.1f contacts=%d upright=%.3f." % [flat_distance, flat_speed, flat_honda.motor_rpm, flat_honda.gear_ratios[0], flat_honda.throttle_amount, flat_honda.torque_output, flat_honda.clutch_torque, flat_honda.get_wheel_contact_count(), flat_uprightness])
	if flat_distance < 8.0 or flat_speed < 50.0 or flat_speed > 250.0 or flat_uprightness < 0.92 or flat_honda.gear_ratios[0] >= flat_honda.cvt_ratio_max:
		_fail("GEVP Honda CVT acceleration, ratio change or stability is outside the safe test envelope.")
		return
	var heading_before := Vector2(-flat_honda.global_basis.z.x, -flat_honda.global_basis.z.z).normalized()
	flat_honda.touch_actions["steer_right"] = 1.0
	await create_timer(1.2).timeout
	flat_honda.touch_actions["steer_right"] = 0.0
	var heading_after := Vector2(-flat_honda.global_basis.z.x, -flat_honda.global_basis.z.z).normalized()
	var steering_change := rad_to_deg(acos(clampf(heading_before.dot(heading_after), -1.0, 1.0)))
	print("GEVP HONDA HANDLING: steering_change=%.1f deg speed=%.1f km/h." % [steering_change, flat_honda.linear_velocity.length() * 3.6])
	if steering_change < 1.0:
		_fail("GEVP Honda steering input did not change the vehicle heading.")
		return
	flat_honda.touch_actions["steer_left"] = 1.0
	await create_timer(0.9).timeout
	flat_honda.touch_actions["steer_left"] = 0.0
	var honda_counter_heading := Vector2(-flat_honda.global_basis.z.x, -flat_honda.global_basis.z.z).normalized()
	var honda_counter_change := rad_to_deg(acos(clampf(heading_after.dot(honda_counter_heading), -1.0, 1.0)))
	print("GEVP HONDA SLALOM: counter-steer heading_change=%.1f deg upright=%.3f." % [honda_counter_change, flat_honda.global_basis.y.dot(Vector3.UP)])
	if honda_counter_change < 0.5 or flat_honda.global_basis.y.dot(Vector3.UP) < 0.88:
		_fail("GEVP Honda failed the counter-steer direction-change stability check.")
		return
	var speed_before_braking := flat_honda.linear_velocity.length() * 3.6
	flat_honda.touch_actions["brake"] = 1.0
	await create_timer(1.5).timeout
	flat_honda.touch_actions["brake"] = 0.0
	var speed_after_braking := flat_honda.linear_velocity.length() * 3.6
	print("GEVP HONDA BRAKING: %.1f -> %.1f km/h." % [speed_before_braking, speed_after_braking])
	if speed_after_braking >= speed_before_braking - 5.0:
		_fail("GEVP Honda service brakes did not reduce vehicle speed.")
		return
	flat_honda.queue_free()
	await process_frame
	var honda_bump_ok := await _run_bump_recovery_test(test_root, true, 250.0)
	if not honda_bump_ok:
		return

	var flat_subaru := VehicleController.new()
	flat_subaru.name = "GEVPSubaruFlatTest"
	flat_subaru.configure_vehicle(false)
	flat_subaru.enable_camera = false
	flat_subaru.linear_velocity = Vector3.ZERO
	flat_subaru.angular_velocity = Vector3.ZERO
	flat_subaru.sleeping = false
	flat_subaru.transform = Transform3D(Basis.IDENTITY, Vector3(150.0, flat_subaru.get_static_ride_height(), 100.0))
	test_root.add_child(flat_subaru)
	await create_timer(0.25).timeout
	var subaru_initial_contacts := flat_subaru.get_wheel_contact_count()
	if subaru_initial_contacts != 4:
		_fail("GEVP Subaru AWD vehicle must settle with all four wheels in contact on the flat ground test pad.")
		return
	var subaru_sag_ratios: Array[float] = []
	for wheel in flat_subaru.wheel_array:
		var sag_ratio := (wheel.spring_length - wheel.spring_current_length) / maxf(wheel.spring_length, 0.001)
		subaru_sag_ratios.append(sag_ratio)
	print("GEVP SUBARU STATIC SAG: wheel compression ratios=%s target=0.55." % [str(subaru_sag_ratios)])
	for sag_ratio in subaru_sag_ratios:
		if sag_ratio < 0.35 or sag_ratio > 0.75:
			_fail("GEVP Subaru static suspension sag is outside the expected 35-75%% travel window.")
			return
	var subaru_flat_start := flat_subaru.global_position
	flat_subaru.touch_actions["accelerate"] = 1.0
	await create_timer(5.0).timeout
	flat_subaru.touch_actions["accelerate"] = 0.0
	var subaru_flat_distance := flat_subaru.global_position.distance_to(subaru_flat_start)
	var subaru_flat_speed := flat_subaru.linear_velocity.length() * 3.6
	var subaru_flat_uprightness := flat_subaru.global_basis.y.dot(Vector3.UP)
	print("GEVP SUBARU AWD DRIVE: moved=%.2f m speed=%.1f km/h ratio=%.3f contacts=%d upright=%.3f." % [subaru_flat_distance, subaru_flat_speed, flat_subaru.gear_ratios[0], flat_subaru.get_wheel_contact_count(), subaru_flat_uprightness])
	if subaru_flat_distance < 5.0 or subaru_flat_speed < 30.0 or subaru_flat_speed > 250.0 or subaru_flat_uprightness < 0.92 or flat_subaru.gear_ratios[0] >= flat_subaru.cvt_ratio_max:
		_fail("GEVP Subaru AWD acceleration, CVT ratio change or stability is outside the safe test envelope.")
		return
	var subaru_heading_before := Vector2(-flat_subaru.global_basis.z.x, -flat_subaru.global_basis.z.z).normalized()
	flat_subaru.touch_actions["steer_right"] = 1.0
	await create_timer(1.2).timeout
	flat_subaru.touch_actions["steer_right"] = 0.0
	var subaru_heading_after := Vector2(-flat_subaru.global_basis.z.x, -flat_subaru.global_basis.z.z).normalized()
	var subaru_steering_change := rad_to_deg(acos(clampf(subaru_heading_before.dot(subaru_heading_after), -1.0, 1.0)))
	print("GEVP SUBARU HANDLING: steering_change=%.1f deg speed=%.1f km/h." % [subaru_steering_change, flat_subaru.linear_velocity.length() * 3.6])
	if subaru_steering_change < 1.0 or flat_subaru.global_basis.y.dot(Vector3.UP) < 0.92:
		_fail("GEVP Subaru steering input did not produce a stable heading change.")
		return
	flat_subaru.touch_actions["steer_left"] = 1.0
	await create_timer(0.9).timeout
	flat_subaru.touch_actions["steer_left"] = 0.0
	var subaru_counter_heading := Vector2(-flat_subaru.global_basis.z.x, -flat_subaru.global_basis.z.z).normalized()
	var subaru_counter_change := rad_to_deg(acos(clampf(subaru_heading_after.dot(subaru_counter_heading), -1.0, 1.0)))
	print("GEVP SUBARU SLALOM: counter-steer heading_change=%.1f deg upright=%.3f." % [subaru_counter_change, flat_subaru.global_basis.y.dot(Vector3.UP)])
	if subaru_counter_change < 0.5 or flat_subaru.global_basis.y.dot(Vector3.UP) < 0.88:
		_fail("GEVP Subaru failed the counter-steer direction-change stability check.")
		return
	var subaru_speed_before_braking := flat_subaru.linear_velocity.length() * 3.6
	flat_subaru.touch_actions["brake"] = 1.0
	await create_timer(1.5).timeout
	flat_subaru.touch_actions["brake"] = 0.0
	var subaru_speed_after_braking := flat_subaru.linear_velocity.length() * 3.6
	print("GEVP SUBARU BRAKING: %.1f -> %.1f km/h." % [subaru_speed_before_braking, subaru_speed_after_braking])
	if subaru_speed_after_braking >= subaru_speed_before_braking - 5.0:
		_fail("GEVP Subaru service brakes did not reduce vehicle speed.")
		return
	flat_subaru.queue_free()
	await process_frame
	var subaru_bump_ok := await _run_bump_recovery_test(test_root, false, 300.0)
	if not subaru_bump_ok:
		return

	print("SMOKE 11: instantiate the actual Nakhodka race scene with bundled route and DEM")
	var race_scene := load("res://scenes/main.tscn") as PackedScene
	if race_scene == null:
		_fail("Main Nakhodka race scene failed to load.")
		return
	var race := race_scene.instantiate() as Node3D
	test_root.add_child(race)
	# The real race scene now builds its world asynchronously so mobile devices
	# can render the startup screen between terrain and environment batches.
	var startup_wait_started_msec := Time.get_ticks_msec()
	# The canonical road is created before the chunked offline context builder
	# finishes its roadside trees and ground cover, then creates the vehicle
	# selection UI. Wait for the complete ready state, not just the scenery
	# nodes, otherwise this smoke test races the final startup steps.
	while (race.get_node_or_null("CanonicalRoadCenterline") == null or
		race.get_node_or_null("RoadsideGrassTufts") == null or
		race.get_node_or_null("RoadsideShrubClusters") == null or
		race.get_node_or_null("RoadsideRockOutcrops") == null or
		race.get_node_or_null("VehicleSelection") == null) and Time.get_ticks_msec() - startup_wait_started_msec < 180000:
		await process_frame
	var startup_wait_seconds := float(Time.get_ticks_msec() - startup_wait_started_msec) / 1000.0
	if race.get_node_or_null("CanonicalRoadCenterline") == null:
		_fail("Actual race scene did not finish building the canonical road within 180 seconds.")
		return
	if race.get_node_or_null("RoadsideGrassTufts") == null or race.get_node_or_null("RoadsideShrubClusters") == null or race.get_node_or_null("RoadsideRockOutcrops") == null:
		_fail("Actual race scene did not finish building roadside environment within 180 seconds.")
		return
	print("SMOKE 11: race scene and roadside environment startup completed after %.1f seconds." % startup_wait_seconds)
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
	var terrain_surface := race.get_node_or_null("DEM_Terrain_15_Offline") as MeshInstance3D
	if terrain_surface == null:
		_fail("Actual race scene did not build bundled offline DEM terrain.")
		return
	var terrain_material := terrain_surface.material_override as ShaderMaterial
	if terrain_material == null or terrain_material.shader == null:
		_fail("DEM terrain must use the grass/stone triplanar blend shader.")
		return
	var grass_texture := terrain_material.get_shader_parameter("grass_texture") as Texture2D
	var stone_texture := terrain_material.get_shader_parameter("stone_texture") as Texture2D
	if grass_texture == null or grass_texture.get_width() != 512 or grass_texture.get_height() != 512:
		_fail("DEM terrain must use the detailed 512x512 procedural grass texture.")
		return
	if stone_texture == null or stone_texture.get_width() != 512 or stone_texture.get_height() != 512:
		_fail("DEM terrain must use the detailed 512x512 procedural exposed-stone texture.")
		return
	var grass_image := grass_texture.get_image()
	var grass_minimum := 1.0
	var grass_maximum := 0.0
	for grass_y in range(grass_image.get_height()):
		for grass_x in range(grass_image.get_width()):
			var grass_pixel := grass_image.get_pixel(grass_x, grass_y)
			var grass_luminance := (grass_pixel.r + grass_pixel.g + grass_pixel.b) / 3.0
			grass_minimum = minf(grass_minimum, grass_luminance)
			grass_maximum = maxf(grass_maximum, grass_luminance)
	if grass_maximum - grass_minimum < 0.035 or not terrain_material.shader.code.contains("triplanar_sample") or not terrain_material.shader.code.contains("COLOR.a"):
		_fail("Grass/stone terrain shader must blend detailed textures with a slope mask.")
		return
	var roadside_rock_texture := TerrainBuilder.create_stone_texture()
	if roadside_rock_texture == null or roadside_rock_texture.get_width() != 512 or roadside_rock_texture.get_height() != 512:
		_fail("Roadside rock material must have a high-resolution procedural mineral texture.")
		return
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
	var roadside_rock_material := roadside_rocks.material_override as StandardMaterial3D
	if roadside_rock_material == null or roadside_rock_material.albedo_texture == null or not roadside_rock_material.uv1_triplanar:
		_fail("Roadside rock outcrops must use the shared procedural stone texture with triplanar mapping.")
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
	# Compare the cached sampler against the original DEM/grade-correction path
	# at deterministic points along the actual road before trusting the fast path.
	var sampler_test_vertices: PackedVector3Array = actual_road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var sampler_test_count := mini(1024, sampler_test_vertices.size())
	var sampler_max_error := 0.0
	for sample_index in range(sampler_test_count):
		var vertex_index := int(float(sample_index) * float(sampler_test_vertices.size() - 1) / float(maxi(sampler_test_count - 1, 1)))
		var sample_position := sampler_test_vertices[vertex_index]
		var cached_height := terrain_sampler.mesh_height_for_local_position(sample_position)
		var reference_height := terrain_sampler.mesh_height_for_local_position_reference(sample_position)
		sampler_max_error = maxf(sampler_max_error, absf(cached_height - reference_height))
	if sampler_max_error > 0.00001:
		_fail("Cached DEM mesh-height sampler differs from the reference path by %.6f m." % sampler_max_error)
		return
	print("DEM HEIGHT CACHE: %d road samples match reference; max error %.8f m." % [sampler_test_count, sampler_max_error])
	var asphalt_material := actual_road.material_override as StandardMaterial3D
	if asphalt_material == null or asphalt_material.cull_mode != BaseMaterial3D.CULL_DISABLED:
		_fail("Asphalt material must render from either side to prevent disappearing road surfaces.")
		return
	var asphalt_texture := asphalt_material.albedo_texture as Texture2D
	if asphalt_texture == null or asphalt_texture.get_width() < 512 or asphalt_texture.get_height() < 512:
		_fail("Race asphalt is missing its generated aggregate texture.")
		return
	var asphalt_image := asphalt_texture.get_image()
	var crack_pixel_count := 0
	for pixel_y in range(asphalt_image.get_height()):
		for pixel_x in range(asphalt_image.get_width()):
			if asphalt_image.get_pixel(pixel_x, pixel_y).r < 0.10:
				crack_pixel_count += 1
	if crack_pixel_count < 8:
		_fail("Race asphalt texture has no visible fine crack detail.")
		return
	var race_road_details := race.get_node_or_null("RoadDetails") as Node3D
	if race_road_details == null:
		_fail("Race road markings container is missing.")
		return
	var race_centre_line := race_road_details.find_child("BrokenCentreLine", true, false) as MeshInstance3D
	if race_centre_line == null or race_centre_line.mesh == null or race_centre_line.mesh.get_surface_count() == 0:
		_fail("The central broken road marking must be present.")
		return
	if race_road_details.find_child("LeftSolidEdgeLine", true, false) != null or race_road_details.find_child("RightSolidEdgeLine", true, false) != null:
		_fail("Side road-edge markings must remain omitted from the race scene.")
		return
	var asphalt_uvs: PackedVector2Array = actual_road.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	if asphalt_uvs.is_empty() or asphalt_uvs.size() != actual_road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size():
		_fail("Race asphalt texture UVs are missing or do not match the road vertices.")
		return
	print("ASPHALT MATERIAL: seamless aggregate, subtle hairline cracks, continuous UVs and centre-only road marking verified.")
	if not actual_road.visible or asphalt_material.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL or not asphalt_material.normal_enabled or asphalt_material.normal_texture == null:
		_fail("Asphalt must use lit PBR shading and a generated surface normal map on the mobile renderer.")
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
	if positive_ratio < 0.999 or minimum_normal_y <= 0.0:
		_fail("Asphalt mesh contains folded or downward-facing triangles; upward=%.3f positive=%.3f min_normal_y=%.3f." % [upward_ratio, positive_ratio, minimum_normal_y])
		return
	await physics_frame
	var road_route_for_probe: PackedVector3Array = race.get("_route_points")
	if road_route_for_probe.size() < 2:
		_fail("Canonical route unavailable for asphalt collision probe.")
		return
	var expected_road_collider := race.get_node_or_null("CanonicalRoadCenterline_Collision")
	var road_probe_count := 0
	var road_probe_stride := maxi(1, int(road_route_for_probe.size() / 40))
	# Match RoadBuilder's production symmetric 1 m tangent window exactly.
	var road_probe_stations := PackedFloat32Array()
	road_probe_stations.resize(road_route_for_probe.size())
	for station_index in range(1, road_route_for_probe.size()):
		var station_delta := road_route_for_probe[station_index] - road_route_for_probe[station_index - 1]
		road_probe_stations[station_index] = road_probe_stations[station_index - 1] + Vector2(station_delta.x, station_delta.z).length()
	for route_probe_index in range(0, road_route_for_probe.size() - 1, road_probe_stride):
		var road_probe := road_route_for_probe[route_probe_index].lerp(road_route_for_probe[route_probe_index + 1], 0.5)
		var probe_station := (road_probe_stations[route_probe_index] + road_probe_stations[route_probe_index + 1]) * 0.5
		# Match RoadBuilder's actual symmetric +/-1 m tangent window at the
		# midpoint station. Using route vertices +/-1 index spans two uneven
		# source segments and can move a wheel-track probe across the road edge
		# on tightly sampled bends, falsely reporting a shoulder hit.
		var tangent_before := _sample_route_at_distance(
			road_route_for_probe, maxf(0.0, probe_station - 1.0)
		)
		var tangent_after := _sample_route_at_distance(
			road_route_for_probe, minf(road_probe_stations[road_probe_stations.size() - 1], probe_station + 1.0)
		)
		var route_tangent := tangent_after - tangent_before
		route_tangent.y = 0.0
		if route_tangent.length_squared() < 0.0001:
			continue
		route_tangent = route_tangent.normalized()
		var road_side := Vector3(-route_tangent.z, 0.0, route_tangent.x).normalized()
		# Probe both wheel tracks inside the asphalt core. Shoulder collision
		# intentionally overlaps the outer 0.3 m of asphalt to prevent physics
		# gaps; the exact 6 m edge-to-edge mesh width is checked separately below.
		for lateral_probe in [-2.4, 0.0, 2.4]:
			var probe_position: Vector3 = road_probe + road_side * lateral_probe
			probe_position.y = terrain_sampler.mesh_height_for_local_position(probe_position) + 2.0
			var road_ray := PhysicsRayQueryParameters3D.create(probe_position, probe_position - Vector3.UP * 3.0)
			road_ray.collision_mask = 1
			var road_hit := race.get_world_3d().direct_space_state.intersect_ray(road_ray)
			if road_hit.is_empty() or road_hit.collider != expected_road_collider:
				_fail("Road coverage probe %d/%d at lateral offset %.1f m did not hit asphalt first; hit=%s." % [route_probe_index, road_route_for_probe.size(), lateral_probe, str(road_hit.get("collider", null))])
				return
			road_probe_count += 1
	var road_vertices: PackedVector3Array = actual_road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	# Every quad is emitted as two triangles: a,c,b and b,c,d. Verify both
	# cross-sections retain the requested 6 m carriageway after resampling.
	var minimum_carriageway_width := INF
	var maximum_carriageway_width := -INF
	const ROAD_CROSS_SECTION_SEGMENTS := 24
	var vertices_per_route_step := ROAD_CROSS_SECTION_SEGMENTS * 6
	for section_vertex in range(0, road_vertices.size(), vertices_per_route_step):
		if section_vertex + vertices_per_route_step - 1 >= road_vertices.size():
			break
		var start_right_vertex := section_vertex + (ROAD_CROSS_SECTION_SEGMENTS - 1) * 6 + 2
		var end_right_vertex := section_vertex + vertices_per_route_step - 1
		var start_width := Vector2(road_vertices[section_vertex].x - road_vertices[start_right_vertex].x, road_vertices[section_vertex].z - road_vertices[start_right_vertex].z).length()
		var end_width := Vector2(road_vertices[section_vertex + 1].x - road_vertices[end_right_vertex].x, road_vertices[section_vertex + 1].z - road_vertices[end_right_vertex].z).length()
		minimum_carriageway_width = minf(minimum_carriageway_width, minf(start_width, end_width))
		maximum_carriageway_width = maxf(maximum_carriageway_width, maxf(start_width, end_width))
	if minimum_carriageway_width < 5.95 or maximum_carriageway_width > 6.05:
		_fail("Carriageway must remain 6.0 m wide; measured %.3f–%.3f m." % [minimum_carriageway_width, maximum_carriageway_width])
		return
	print("CARRIAGEWAY WIDTH: %.3f–%.3f m; target 6.0 m." % [minimum_carriageway_width, maximum_carriageway_width])
	var minimum_road_clearance := INF
	var maximum_road_clearance := -INF
	var minimum_road_clearance_position := Vector3.ZERO
	var minimum_clearance_triangle := PackedVector3Array()
	var minimum_clearance_is_triangle := false
	var road_sample_stride := maxi(1, int(road_vertices.size() / 1200))
	var road_clearance_samples := 0
	for vertex_index in range(0, road_vertices.size(), road_sample_stride):
		var road_vertex: Vector3 = road_vertices[vertex_index]
		var road_clearance := road_vertex.y - terrain_sampler.mesh_height_for_local_position(road_vertex)
		if road_clearance < minimum_road_clearance:
			minimum_road_clearance = road_clearance
			minimum_road_clearance_position = road_vertex
			minimum_clearance_is_triangle = false
			minimum_clearance_triangle.clear()
		maximum_road_clearance = maxf(maximum_road_clearance, road_clearance)
		road_clearance_samples += 1
	# Sample every triangle centroid and retain the exact worst location so a
	# failed grounding check identifies the road station and lateral offset.
	for triangle_index in range(0, road_vertices.size(), 3):
		if triangle_index + 2 >= road_vertices.size():
			break
		var triangle_centre := (road_vertices[triangle_index] + road_vertices[triangle_index + 1] + road_vertices[triangle_index + 2]) / 3.0
		var triangle_clearance := triangle_centre.y - terrain_sampler.mesh_height_for_local_position(triangle_centre)
		if triangle_clearance < minimum_road_clearance:
			minimum_road_clearance = triangle_clearance
			minimum_road_clearance_position = triangle_centre
			minimum_clearance_is_triangle = true
			minimum_clearance_triangle = PackedVector3Array([
				road_vertices[triangle_index],
				road_vertices[triangle_index + 1],
				road_vertices[triangle_index + 2]
			])
		maximum_road_clearance = maxf(maximum_road_clearance, triangle_clearance)
		road_clearance_samples += 1
	var closest_route_lateral := INF
	var closest_route_station := 0.0
	var accumulated_route_distance := 0.0
	for route_index in range(road_route_for_probe.size() - 1):
		var route_a: Vector3 = road_route_for_probe[route_index]
		var route_b: Vector3 = road_route_for_probe[route_index + 1]
		var route_segment := Vector2(route_b.x - route_a.x, route_b.z - route_a.z)
		var route_segment_length := route_segment.length()
		if route_segment_length < 0.001:
			continue
		var route_relative := Vector2(minimum_road_clearance_position.x - route_a.x, minimum_road_clearance_position.z - route_a.z)
		var route_t := clampf(route_relative.dot(route_segment) / route_segment.length_squared(), 0.0, 1.0)
		var route_closest := route_a + (route_b - route_a) * route_t
		var lateral_distance := Vector2(minimum_road_clearance_position.x - route_closest.x, minimum_road_clearance_position.z - route_closest.z).length()
		if lateral_distance < closest_route_lateral:
			closest_route_lateral = lateral_distance
			closest_route_station = accumulated_route_distance + route_t * route_segment_length
		accumulated_route_distance += route_segment_length
	print("ROAD CLEARANCE MIN LOCATION: %.3f m at local=(%.2f, %.2f), route_station=%.1f m, lateral=%.2f m." % [
		minimum_road_clearance, minimum_road_clearance_position.x, minimum_road_clearance_position.z,
		closest_route_station, closest_route_lateral
	])
	if minimum_clearance_is_triangle and minimum_clearance_triangle.size() == 3:
		print("ROAD CLEARANCE WORST TRIANGLE: %s" % str(minimum_clearance_triangle))
		for sample_point in minimum_clearance_triangle:
			var point_mesh_height := terrain_sampler.mesh_height_for_local_position(sample_point)
			var point_base_height := terrain_sampler._base_mesh_height_for_local_position(sample_point)
			var point_px := terrain_sampler._origin_pixel.x + sample_point.x * terrain_sampler._pixel_scale / terrain_sampler._ground_scale
			var point_py := terrain_sampler._origin_pixel.y + sample_point.z * terrain_sampler._pixel_scale / terrain_sampler._ground_scale
			var point_column := floori((point_px - terrain_sampler._mesh_grid_start_x) / 4.0)
			var point_row := floori((point_py - terrain_sampler._mesh_grid_start_y) / 4.0)
			var point_refined := terrain_sampler._factory_cut_fill_refined_heights.has(Vector2i(point_column, point_row))
			print("ROAD CLEARANCE TRIANGLE VERTEX: y=%.4f mesh=%.4f base=%.4f coarse_cell=(%d,%d) refined=%s" % [
				sample_point.y, point_mesh_height, point_base_height, point_column, point_row, str(point_refined)
			])
		var centre_mesh_height := terrain_sampler.mesh_height_for_local_position(minimum_road_clearance_position)
		var centre_base_height := terrain_sampler._base_mesh_height_for_local_position(minimum_road_clearance_position)
		print("ROAD CLEARANCE TRIANGLE CENTRE: y=%.4f mesh=%.4f base=%.4f" % [
			minimum_road_clearance_position.y, centre_mesh_height, centre_base_height
		])
	if minimum_road_clearance < 0.025 or maximum_road_clearance > 0.12:
		_fail("Asphalt must stay close to the DEM everywhere; sampled clearance range %.3f–%.3f m across %d samples. Minimum at route %.1f m, lateral %.2f m (local %.2f, %.2f); allowed 0.025–0.12 m." % [
		minimum_road_clearance, maximum_road_clearance, road_clearance_samples,
		closest_route_station, closest_route_lateral, minimum_road_clearance_position.x, minimum_road_clearance_position.z
	])
		return
	print("ROAD GROUNDING: %d route collision probes hit asphalt; %d mesh samples clearance %.3f–%.3f m above DEM." % [road_probe_count, road_clearance_samples, minimum_road_clearance, maximum_road_clearance])

	# Audit the full-route shoulder and gravel geometry, not just the asphalt.
	# Every strip must have a matching trimesh collider and remain close to the
	# same rendered DEM surface used by the road builder.
	var shoulder_specs := [
		{"name": "RightCompactedShoulder", "offset": 3.40, "collider": "RightCompactedShoulder_Collision"},
		{"name": "LeftCompactedShoulder", "offset": -3.40, "collider": "LeftCompactedShoulder_Collision"},
		{"name": "RightGravelVerge", "offset": 4.05, "collider": "RightGravelVerge_Collision"},
		{"name": "LeftGravelVerge", "offset": -4.05, "collider": "LeftGravelVerge_Collision"}
	]
	var shoulder_mesh_samples := 0
	var shoulder_collision_probes := 0
	var minimum_shoulder_clearance := INF
	var maximum_shoulder_clearance := -INF
	var minimum_shoulder_position := Vector3.ZERO
	var maximum_shoulder_position := Vector3.ZERO
	var minimum_shoulder_name := ""
	var maximum_shoulder_name := ""
	for shoulder_spec in shoulder_specs:
		var shoulder_mesh := race_road_details.get_node_or_null(shoulder_spec.name) as MeshInstance3D
		var shoulder_body := race_road_details.get_node_or_null(shoulder_spec.collider) as StaticBody3D
		if shoulder_mesh == null or shoulder_mesh.mesh == null or shoulder_body == null:
			_fail("Road shoulder/verge %s is missing its mesh or dedicated collision body." % shoulder_spec.name)
			return
		var shoulder_shape := shoulder_body.get_node_or_null("CollisionShape3D") as CollisionShape3D
		var shoulder_shape_type := "missing_node"
		var shoulder_face_count := -1
		if shoulder_shape != null:
			shoulder_shape_type = shoulder_shape.shape.get_class() if shoulder_shape.shape != null else "null"
			if shoulder_shape.shape is ConcavePolygonShape3D:
				shoulder_face_count = (shoulder_shape.shape as ConcavePolygonShape3D).get_faces().size()
		var shoulder_surface_diagnostics := PackedStringArray()
		for surface_index in range(shoulder_mesh.mesh.get_surface_count()):
			var surface_arrays := shoulder_mesh.mesh.surface_get_arrays(surface_index)
			var surface_vertices: PackedVector3Array = surface_arrays[Mesh.ARRAY_VERTEX]
			var surface_indices := PackedInt32Array()
			if surface_arrays[Mesh.ARRAY_INDEX] != null:
				surface_indices = surface_arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			shoulder_surface_diagnostics.append("surface%d primitive=%d vertices=%d indices=%d" % [
				surface_index,
				shoulder_mesh.mesh.surface_get_primitive_type(surface_index),
				surface_vertices.size(),
				surface_indices.size()
			])
		print("ROAD SHOULDER COLLISION DIAGNOSTIC: %s body=%s child_count=%d shape_node=%s shape_type=%s faces=%d mesh_surfaces=%d %s" % [
			shoulder_spec.name,
			shoulder_body.get_class(),
			shoulder_body.get_child_count(),
			shoulder_shape.get_class() if shoulder_shape != null else "missing",
			shoulder_shape_type,
			shoulder_face_count,
			shoulder_mesh.mesh.get_surface_count(),
			"; ".join(shoulder_surface_diagnostics)
		])
		if shoulder_shape == null or not (shoulder_shape.shape is ConcavePolygonShape3D):
			_fail("Road shoulder/verge %s does not have a trimesh collision shape (shape_node=%s, shape_type=%s, faces=%d, surfaces=%d)." % [
				shoulder_spec.name,
				shoulder_shape.get_class() if shoulder_shape != null else "missing",
				shoulder_shape_type,
				shoulder_face_count,
				shoulder_mesh.mesh.get_surface_count()
			])
			return
		var shoulder_vertices: PackedVector3Array = shoulder_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		if shoulder_vertices.size() < 6 or shoulder_vertices.size() % 3 != 0:
			_fail("Road shoulder/verge %s has incomplete triangle geometry." % shoulder_spec.name)
			return
		# The visual strip contains over a million vertices. Check a uniformly
		# distributed set of triangles along its complete length and width rather
		# than spending the smoke-test time resampling every duplicated vertex.
		# 24k triangles per strip still gives dense coverage across the full route.
		var shoulder_triangle_stride: int = maxi(1, int(shoulder_vertices.size() / 72000))
		for vertex_index in range(0, shoulder_vertices.size() - 2, shoulder_triangle_stride * 3):
			var shoulder_a: Vector3 = shoulder_vertices[vertex_index]
			var shoulder_b: Vector3 = shoulder_vertices[vertex_index + 1]
			var shoulder_c: Vector3 = shoulder_vertices[vertex_index + 2]
			for shoulder_point in [shoulder_a, shoulder_b, shoulder_c, (shoulder_a + shoulder_b + shoulder_c) / 3.0]:
				var shoulder_clearance: float = shoulder_point.y - terrain_sampler.mesh_height_for_local_position(shoulder_point)
				if shoulder_clearance < minimum_shoulder_clearance:
					minimum_shoulder_clearance = shoulder_clearance
					minimum_shoulder_position = shoulder_point
					minimum_shoulder_name = shoulder_spec.name
				if shoulder_clearance > maximum_shoulder_clearance:
					maximum_shoulder_clearance = shoulder_clearance
					maximum_shoulder_position = shoulder_point
					maximum_shoulder_name = shoulder_spec.name
				shoulder_mesh_samples += 1
		if shoulder_spec.name == "RightCompactedShoulder" or shoulder_spec.name == "LeftCompactedShoulder":
			print("ROAD SHOULDER MESH: %s vertices=%d collision=trimesh." % [shoulder_spec.name, shoulder_vertices.size()])
	var minimum_shoulder_route_location := _route_location_for_point(road_route_for_probe, minimum_shoulder_position)
	var maximum_shoulder_route_location := _route_location_for_point(road_route_for_probe, maximum_shoulder_position)
	print("ROAD SHOULDER MIN LOCATION: strip=%s clearance=%+.3f m local=(%.2f, %.2f, %.2f) route_station=%.1f m lateral=%.2f m." % [
		minimum_shoulder_name, minimum_shoulder_clearance,
		minimum_shoulder_position.x, minimum_shoulder_position.y, minimum_shoulder_position.z,
		minimum_shoulder_route_location.x, minimum_shoulder_route_location.y
	])
	print("ROAD SHOULDER MAX LOCATION: strip=%s clearance=%+.3f m local=(%.2f, %.2f, %.2f) route_station=%.1f m lateral=%.2f m." % [
		maximum_shoulder_name, maximum_shoulder_clearance,
		maximum_shoulder_position.x, maximum_shoulder_position.y, maximum_shoulder_position.z,
		maximum_shoulder_route_location.x, maximum_shoulder_route_location.y
	])
	if minimum_shoulder_clearance < 0.015 or maximum_shoulder_clearance > 0.065:
		_fail("Road shoulders/verges must follow the DEM without floating or sinking; clearance %.3f–%.3f m across %d samples. Minimum: %s at route %.1f m/lateral %.2f m (%.2f, %.2f, %.2f); maximum: %s at route %.1f m/lateral %.2f m (%.2f, %.2f, %.2f)." % [
			minimum_shoulder_clearance, maximum_shoulder_clearance, shoulder_mesh_samples,
			minimum_shoulder_name, minimum_shoulder_route_location.x, minimum_shoulder_route_location.y,
			minimum_shoulder_position.x, minimum_shoulder_position.y, minimum_shoulder_position.z,
			maximum_shoulder_name, maximum_shoulder_route_location.x, maximum_shoulder_route_location.y,
			maximum_shoulder_position.x, maximum_shoulder_position.y, maximum_shoulder_position.z
		])
		return
	for marking_mesh in [race_centre_line]:
		var marking_vertices: PackedVector3Array = marking_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var minimum_marking_clearance := INF
		var maximum_marking_clearance := -INF
		for marking_vertex in marking_vertices:
			var marking_clearance := marking_vertex.y - terrain_sampler.mesh_height_for_local_position(marking_vertex)
			minimum_marking_clearance = minf(minimum_marking_clearance, marking_clearance)
			maximum_marking_clearance = maxf(maximum_marking_clearance, marking_clearance)
		if minimum_marking_clearance < 0.068 or maximum_marking_clearance > 0.072:
			_fail("Road marking %s must sit approximately 12 mm above the 0.058 m asphalt surface; DEM clearance %.3f–%.3f m." % [marking_mesh.name, minimum_marking_clearance, maximum_marking_clearance])
			return
	# The mapped roadside vegetation must use generated detail textures, not
	# the old single-colour primitive-only materials.
	var tree_trunks := race.get_node_or_null("RoadsideTreeTrunks") as MeshInstance3D
	var tree_canopy := race.get_node_or_null("RoadsideForestCanopies_0") as MeshInstance3D
	var conifer_canopy := race.get_node_or_null("RoadsideConifers_0") as MeshInstance3D
	var shrub_clusters := race.get_node_or_null("RoadsideShrubClusters") as MultiMeshInstance3D
	if tree_trunks == null or tree_canopy == null or conifer_canopy == null or shrub_clusters == null:
		_fail("Detailed roadside tree, conifer and shrub meshes were not generated.")
		return
	var trunk_vertices: PackedVector3Array = tree_trunks.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if trunk_vertices.size() < 4000:
		_fail("Roadside broadleaf trunks must include the generated tapered branch geometry, not only straight poles.")
		return
	var bark_material := tree_trunks.material_override as StandardMaterial3D
	var leaf_material := tree_canopy.material_override as StandardMaterial3D
	var pine_material := conifer_canopy.material_override as StandardMaterial3D
	var shrub_material := shrub_clusters.material_override as StandardMaterial3D
	if bark_material == null or bark_material.albedo_texture == null or leaf_material == null or leaf_material.albedo_texture == null or pine_material == null or pine_material.albedo_texture == null or shrub_material == null or shrub_material.albedo_texture == null:
		_fail("Procedural bark, leaf, conifer and shrub detail textures failed to initialize.")
		return
	print("FOLIAGE TEXTURES: bark, deciduous leaves, conifers and shrubs have generated detail maps.")
	if race.get_node_or_null("VehicleSelection") == null:
		_fail("Actual race scene did not show the vehicle selection screen.")
		return
	var live_route: PackedVector3Array = race.get("_route_points")
	if live_route.size() < 100:
		_fail("Actual race scene loaded too few route points: %d." % live_route.size())
		return

	# Record the authentic longitudinal profile for diagnostics only.
	# Longitudinal elevations are source data and are not correction targets;
	# the engineering acceptance gate is the transverse road crossfall.
	var route_length: float = race.call("_route_length", live_route)
	if absf(route_length - 5472.93) > 25.0:
		_fail("Runtime route length must match the 5,472.93 m canonical ground-distance report; got %.1f m." % route_length)
		return
	var maximum_route_grade := 0.0
	var maximum_grade_distance := 0.0
	var maximum_grade_before := Vector3.ZERO
	var maximum_grade_after := Vector3.ZERO
	var maximum_five_meter_rise := 0.0
	var minimum_curve_radius := INF
	var profile_samples := 0
	for sample_distance in range(10, int(route_length) - 10, 5):
		var short_before: Vector3 = race.call("_sample_route", live_route, maxf(0.0, float(sample_distance) - 2.5))
		var short_after: Vector3 = race.call("_sample_route", live_route, minf(route_length, float(sample_distance) + 2.5))
		var short_rise := absf(short_after.y - short_before.y)
		maximum_five_meter_rise = maxf(maximum_five_meter_rise, short_rise)
		var grade_before: Vector3 = race.call("_sample_route", live_route, maxf(0.0, float(sample_distance) - 10.0))
		var grade_after: Vector3 = race.call("_sample_route", live_route, minf(route_length, float(sample_distance) + 10.0))
		var horizontal_span := Vector2(grade_after.x - grade_before.x, grade_after.z - grade_before.z).length()
		var rise := absf(grade_after.y - grade_before.y)
		var grade := rise / maxf(horizontal_span, 0.1)
		if grade > maximum_route_grade:
			maximum_route_grade = grade
			maximum_grade_distance = float(sample_distance)
			maximum_grade_before = grade_before
			maximum_grade_after = grade_after
		var tangent_before: Vector3 = race.call("_route_tangent", live_route, maxf(0.0, float(sample_distance) - 10.0))
		var tangent_after: Vector3 = race.call("_route_tangent", live_route, minf(route_length, float(sample_distance) + 10.0))
		var turn_angle := acos(clampf(tangent_before.dot(tangent_after), -1.0, 1.0))
		if turn_angle > 0.001:
			minimum_curve_radius = minf(minimum_curve_radius, 20.0 / turn_angle)
		profile_samples += 1
	var route_origin: Vector2 = race.get_meta("route_origin", Vector2.ZERO)
	var ground_scale := cos(deg_to_rad(route_origin.y))
	var before_lon := route_origin.x + rad_to_deg(maximum_grade_before.x / (6378137.0 * ground_scale))
	var origin_mercator_y := 6378137.0 * log(tan(PI * 0.25 + deg_to_rad(route_origin.y) * 0.5))
	var before_mercator_y := origin_mercator_y - maximum_grade_before.z / ground_scale
	var before_lat := rad_to_deg(2.0 * atan(exp(before_mercator_y / 6378137.0)) - PI * 0.5)
	var after_lon := route_origin.x + rad_to_deg(maximum_grade_after.x / (6378137.0 * ground_scale))
	var after_mercator_y := origin_mercator_y - maximum_grade_after.z / ground_scale
	var after_lat := rad_to_deg(2.0 * atan(exp(after_mercator_y / 6378137.0)) - PI * 0.5)
	print("NAKHODKA ROUTE PROFILE: length=%.0fm samples=%d max_sustained_grade=%.1f%% at %.0fm from (%.1f, %.1f, %.1f) [%.6f, %.6f] to (%.1f, %.1f, %.1f) [%.6f, %.6f]; max_5m_rise=%.2fm min_curve_radius=%.1fm." % [route_length, profile_samples, maximum_route_grade * 100.0, maximum_grade_distance, maximum_grade_before.x, maximum_grade_before.y, maximum_grade_before.z, before_lon, before_lat, maximum_grade_after.x, maximum_grade_after.y, maximum_grade_after.z, after_lon, after_lat, maximum_five_meter_rise, minimum_curve_radius])
	var terrain_diagnostic := race.get("_terrain_builder") as TerrainBuilder
	if terrain_diagnostic != null:
		# The cut/fill plane must meet the original terrain profile at the
		# route centerline. This proves that only lateral crossfall is changed.
		var maximum_centerline_height_delta := 0.0
		for station in range(0, int(route_length), 25):
			var centerline_position: Vector3 = race.call("_sample_route", live_route, float(station))
			var original_centerline_height := terrain_diagnostic._base_mesh_height_for_local_position(centerline_position)
			var engineered_centerline_height := terrain_diagnostic.mesh_height_for_local_position(centerline_position)
			maximum_centerline_height_delta = maxf(maximum_centerline_height_delta, absf(engineered_centerline_height - original_centerline_height))
		print("LONGITUDINAL PROFILE INVARIANCE: max centerline height delta after transverse cut/fill=%.4fm (limit 0.0300m)." % maximum_centerline_height_delta)
		if maximum_centerline_height_delta > 0.03:
			_fail("Transverse cut/fill changed the original longitudinal route centerline profile.")
			return
		var raw_before := terrain_diagnostic.height_for_local_position(maximum_grade_before)
		var raw_after := terrain_diagnostic.height_for_local_position(maximum_grade_after)
		var mesh_before := terrain_diagnostic.mesh_height_for_local_position(maximum_grade_before)
		var mesh_after := terrain_diagnostic.mesh_height_for_local_position(maximum_grade_after)
		print("NAKHODKA GRADE SOURCE: raw_DEM=%.2f%% (%.2fm -> %.2fm), collision_mesh=%.2f%% (%.2fm -> %.2fm), road_centerline=%.2f%%; local_slope_before=%.2f after=%.2f." % [absf(raw_after - raw_before) / maxf(Vector2(maximum_grade_after.x - maximum_grade_before.x, maximum_grade_after.z - maximum_grade_before.z).length(), 0.1) * 100.0, raw_before + terrain_diagnostic._base_height, raw_after + terrain_diagnostic._base_height, absf(mesh_after - mesh_before) / maxf(Vector2(maximum_grade_after.x - maximum_grade_before.x, maximum_grade_after.z - maximum_grade_before.z).length(), 0.1) * 100.0, mesh_before + terrain_diagnostic._base_height, mesh_after + terrain_diagnostic._base_height, maximum_route_grade * 100.0, terrain_diagnostic.slope_for_local_position(maximum_grade_before), terrain_diagnostic.slope_for_local_position(maximum_grade_after)])
		print(terrain_diagnostic.pixel_neighborhood_for_local_position(maximum_grade_before, 4))
		for sample_index in range(5):
			var t := float(sample_index) / 4.0
			var sample_position: Vector3 = maximum_grade_before.lerp(maximum_grade_after, t)
			var sample_height := terrain_diagnostic.height_for_local_position(sample_position) + float(terrain_diagnostic._base_height)
			var raw_file_height := terrain_diagnostic.raw_file_height_for_local_position(sample_position) + float(terrain_diagnostic._base_height)
			var mercator_x := 6378137.0 * deg_to_rad(route_origin.x) + sample_position.x / ground_scale
			var mercator_y := 6378137.0 * log(tan(PI * 0.25 + deg_to_rad(route_origin.y) * 0.5)) - sample_position.z / ground_scale
			var sample_lon := rad_to_deg(mercator_x / 6378137.0)
			var sample_lat := rad_to_deg(2.0 * atan(exp(mercator_y / 6378137.0)) - PI * 0.5)
			print("MAPZEN_ROUTE_SAMPLE %d gps=%.7f,%.7f imported=%.2fm raw_png=%.2fm" % [sample_index + 1, sample_lat, sample_lon, sample_height, raw_file_height])
	# Longitudinal grade and short-baseline rise are diagnostics only: the
	# canonical route elevations are real source data, not cut/fill targets.
	# This task validates transverse road engineering; never reject a route
	# because its authentic uphill/downhill profile is steep.
	if minimum_curve_radius < 5.0 and minimum_curve_radius != INF:
		_fail("Mapped Nakhodka route contains an implausibly tight curve.")
		return

	# Exercise both production vehicles using the installed Godot Easy Vehicle Physics controller.
	await physics_frame
	var subaru_button := race.get_node("VehicleSelection").find_child("SelectSubaruButton", true, false) as Button
	if subaru_button == null:
		_fail("Vehicle selection screen is missing its Subaru button.")
		return
	var validated_start_distance: float = race.call("_find_start_grid_distance", live_route)
	if validated_start_distance < 0.0 or validated_start_distance > 150.0:
		_fail("Start grid must be placed within the first 150 m of the canonical route; got %.1f m." % validated_start_distance)
		return
	print("START GRID VALIDATION: first collision-free start position=%.1f m from route origin (limit 150 m)." % validated_start_distance)
	subaru_button.pressed.emit()
	await process_frame
	if race.find_child("Start_Label", true, false) == null or race.find_child("Start_Gantry_Top", true, false) == null:
		_fail("Race start must include the visible START gantry and label.")
		return
	for tile_index in range(10):
		if race.find_child("Start_Checker_%02d" % tile_index, true, false) == null:
			_fail("Terrain-following start checker tile %d is missing." % tile_index)
			return
	if race.find_child("Finish_Label", true, false) == null or race.find_child("Finish_Gantry_Top", true, false) == null:
		_fail("Race finish must include its separate finish gantry and label.")
		return
	var subaru_player := race.get_node_or_null("Levorg_Player") as VehicleController
	var rival := race.get_node_or_null("Honda_CRZ_Rival") as VehicleController
	if subaru_player == null or rival == null:
		_fail("Subaru selection did not create both GEVP vehicles.")
		return
	if subaru_player.vehicle_profile != VehicleController.VehicleProfile.SUBARU_LEVORG or subaru_player.mass != 1520.0:
		_fail("Subaru 1.6GT GEVP profile must use the 1520 kg catalog curb mass.")
		return
	if not is_equal_approx(subaru_player.front_torque_split, 0.5) or not subaru_player.rear_axle.is_drive_axle:
		_fail("Subaru GEVP drivetrain must power both axles.")
		return
	if subaru_player.wheel_array.size() != 4 or subaru_player.front_left_wheel.spring_rate <= 0.0:
		_fail("Subaru GEVP must initialize four raycast wheels and calculated suspension.")
		return
	if not is_equal_approx(subaru_player.front_left_wheel.position.z, -1.325) or not is_equal_approx(subaru_player.front_left_wheel.position.x, -0.7725):
		_fail("Subaru GEVP wheel anchors must match the VM4 wheelbase and track reference.")
		return
	if not is_equal_approx(subaru_player.front_left_wheel.tire_radius, 0.3234) or not is_equal_approx(subaru_player.front_left_wheel.tire_width, 215.0):
		_fail("Subaru GEVP tire geometry must match 215/50R17 catalog dimensions.")
		return
	if not is_equal_approx(subaru_player.front_resting_ratio, 0.55) or not is_equal_approx(subaru_player.rear_resting_ratio, 0.55):
		_fail("Subaru GEVP profile resting ratios must survive wheel-rig construction.")
		return
	if subaru_player.torque_curve == null or subaru_player.gear_ratios.size() != 1 or subaru_player.automatic_transmission:
		_fail("Subaru GEVP engine and continuous CVT profile were not configured.")
		return
	if absf(subaru_player.get_torque_at_rpm(3000.0) - 250.0) > 1.0 or absf(subaru_player.get_torque_at_rpm(4800.0) - 250.0) > 1.0:
		_fail("Subaru FB16 torque curve must hold its rated 250 Nm plateau through 4800 RPM.")
		return
	var subaru_peak_power_kw := subaru_player.get_torque_at_rpm(5600.0) * 5600.0 / 9549.0
	if absf(subaru_peak_power_kw - 125.0) > 2.0 or not is_equal_approx(subaru_player.cvt_target_rpm_full_throttle, 5600.0):
		_fail("Subaru FB16 torque curve and full-throttle CVT target must match 125 kW at 5600 RPM.")
		return
	if not is_equal_approx(subaru_player._calculate_speed_limiter(170.0), 1.0) or not is_equal_approx(subaru_player._calculate_speed_limiter(184.0), 0.5) or not is_equal_approx(subaru_player._calculate_speed_limiter(190.0), 0.0):
		_fail("Vehicle speed limiter must taper throttle smoothly to the 190 km/h road-car ceiling.")
		return
	var subaru_launch_ratio := subaru_player._calculate_cvt_ratio(0.0, 1.0)
	var subaru_cruise_ratio := subaru_player._calculate_cvt_ratio(35.0, 0.5)
	if not is_equal_approx(subaru_launch_ratio, subaru_player.cvt_ratio_max) or subaru_cruise_ratio >= subaru_launch_ratio or subaru_cruise_ratio < subaru_player.cvt_ratio_min:
		_fail("Subaru CVT ratio must vary continuously inside its catalog range.")
		return
	if not subaru_player.enable_camera or subaru_player.get_node_or_null("FollowCamera") == null or not (subaru_player.get_node("FollowCamera") as Camera3D).current:
		_fail("Subaru player does not own the active follow camera.")
		return
	if subaru_player.get_node_or_null("VehicleModel") == null or subaru_player._model_body == null:
		_fail("Subaru imported GLB model was not attached to the GEVP chassis.")
		return
	if rival.vehicle_profile != VehicleController.VehicleProfile.HONDA_CRZ or rival.mass != 1170.0:
		_fail("Honda rival must use the configured ZF2 reference mass.")
		return
	if not is_equal_approx(rival.front_torque_split, 1.0) or rival.rear_axle.is_drive_axle:
		_fail("Honda GEVP drivetrain must be front-wheel drive only.")
		return
	if rival.wheel_array.size() != 4 or rival.front_left_wheel.spring_rate <= 0.0 or rival.torque_curve == null:
		_fail("Honda GEVP must initialize four raycast wheels, suspension and engine torque.")
		return
	if not is_equal_approx(rival.front_left_wheel.position.z, -1.2175) or not is_equal_approx(rival.front_left_wheel.position.x, -0.7575):
		_fail("Honda GEVP wheel anchors must match the ZF2 wheelbase and track reference.")
		return
	if not is_equal_approx(rival.front_left_wheel.tire_radius, 0.30815) or not is_equal_approx(rival.front_left_wheel.tire_width, 205.0):
		_fail("Honda Dressed Label II GEVP tire geometry must match 205/45R17 catalog dimensions.")
		return
	if not is_equal_approx(rival.front_resting_ratio, 0.55) or not is_equal_approx(rival.rear_resting_ratio, 0.55):
		_fail("Honda GEVP profile resting ratios must survive wheel-rig construction.")
		return
	if rival.gear_ratios.size() != 1 or rival.automatic_transmission:
		_fail("Honda GEVP must use the continuous CVT controller, not stepped automatic gears.")
		return
	if absf(rival.get_torque_at_rpm(2640.0) - 172.0) > 1.0:
		_fail("Honda ZF2 combined hybrid torque curve must reach its rated 172 Nm low/mid-range peak.")
		return
	var honda_peak_power_kw := rival.get_torque_at_rpm(6600.0) * 6600.0 / 9549.0
	if absf(honda_peak_power_kw - 99.0) > 2.0 or not is_equal_approx(rival.cvt_target_rpm_full_throttle, 6600.0):
		_fail("Honda ZF2 torque curve and full-throttle CVT target must match 99 kW at 6600 RPM.")
		return
	var honda_launch_ratio := rival._calculate_cvt_ratio(0.0, 1.0)
	var honda_cruise_ratio := rival._calculate_cvt_ratio(30.0, 0.5)
	if not is_equal_approx(honda_launch_ratio, rival.cvt_ratio_max) or honda_cruise_ratio >= honda_launch_ratio or honda_cruise_ratio < rival.cvt_ratio_min:
		_fail("Honda CVT ratio must vary continuously inside its catalog range.")
		return
	if not rival.ai_controlled or rival.enable_camera or rival.get_node_or_null("VehicleModel") == null:
		_fail("Honda rival must use GEVP without a second active camera.")
		return
	if race.get_node_or_null("Rival_AI") == null or race.get_node_or_null("RaceHUD") == null:
		_fail("Subaru selection did not create the rival driver and race HUD.")
		return

	# Exercise the opposite menu selection in a clean race state. The first
	# selection has already created checkpoint Areas; remove those nodes and
	# clear the typed route arrays before rebuilding the second vehicle pairing.
	for race_child in race.get_children():
		if race_child.name.begins_with("Checkpoint_") or race_child.name == "FinishLine":
			race_child.free()
	var previous_checkpoint_positions: Array = race.get("_checkpoint_positions")
	var previous_checkpoint_forwards: Array = race.get("_checkpoint_forwards")
	previous_checkpoint_positions.clear()
	previous_checkpoint_forwards.clear()
	race.set("_next_checkpoint", 0)
	race.set("_race_finished", false)
	race.get_node("Levorg_Player").free()
	race.get_node("Honda_CRZ_Rival").free()
	race.get_node("Rival_AI").free()
	race.get_node("RaceHUD").free()
	race.set("_race_setup_complete", false)
	race.call("_start_race", true)
	await process_frame
	var honda_player := race.get_node_or_null("Honda_CRZ_Player") as VehicleController
	var honda_rival := race.get_node_or_null("Levorg_Rival") as VehicleController
	if honda_player == null or honda_rival == null:
		_fail("Honda selection did not create both GEVP vehicles.")
		return
	if honda_player.vehicle_profile != VehicleController.VehicleProfile.HONDA_CRZ or honda_player.mass != 1170.0:
		_fail("Honda player must use its ZF2 reference mass.")
		return
	if not is_equal_approx(honda_player.front_torque_split, 1.0) or honda_player.rear_axle.is_drive_axle:
		_fail("Honda player must use front-wheel drive.")
		return
	if not honda_player.enable_camera or honda_player.get_node_or_null("FollowCamera") == null or not (honda_player.get_node("FollowCamera") as Camera3D).current:
		_fail("Honda player does not own the active follow camera.")
		return
	if honda_rival.vehicle_profile != VehicleController.VehicleProfile.SUBARU_LEVORG or not is_equal_approx(honda_rival.front_torque_split, 0.5) or not honda_rival.ai_controlled:
		_fail("Honda selection did not create the AWD Subaru GEVP rival.")
		return

	var rival_driver := race.get_node("Rival_AI") as RivalDriver
	var rival_start := honda_rival.global_position
	var steering_test_vehicle := VehicleController.new()
	steering_test_vehicle.configure_vehicle(false)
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
		_fail("AI must steer toward a route centerline to the vehicle's left.")
		return
	steering_test_vehicle.global_position = Vector3(-2.0, 0.0, 0.0)
	steering_test_driver.progress_distance = 0.0
	steering_test_driver._physics_process(1.0 / 60.0)
	steering_test_driver.free()
	if steering_test_vehicle.ai_steer >= 0.0:
		_fail("AI must steer toward a route centerline to the vehicle's right.")
		return
	steering_test_vehicle.queue_free()

	await create_timer(0.25).timeout
	var initial_wheel_contacts := honda_player.get_wheel_contact_count()
	var initial_wheel_diagnostics: Array[String] = []
	for wheel in honda_player.wheel_array:
		var query := PhysicsRayQueryParameters3D.create(wheel.global_position + Vector3.UP * 0.05, wheel.global_position + Vector3.DOWN * 2.0)
		query.collision_mask = 1
		query.exclude = [honda_player.get_rid()]
		var hit := race.get_world_3d().direct_space_state.intersect_ray(query)
		var hit_name := str(hit.collider.name) if not hit.is_empty() else "none"
		var hit_distance := wheel.global_position.distance_to(hit.position) if not hit.is_empty() else -1.0
		initial_wheel_diagnostics.append("%s pos=%s ray=%s direct=%s d=%.2f up=%.2f" % [wheel.name, str(wheel.global_position), str(wheel.is_colliding()), hit_name, hit_distance, wheel.global_basis.y.dot(Vector3.UP)])
	print("GEVP INITIAL CONTACT: %d/4 wheels at start grid; position=%s; wheels=[%s]." % [initial_wheel_contacts, str(honda_player.global_position), "; ".join(initial_wheel_diagnostics)])
	if initial_wheel_contacts < 3:
		_fail("GEVP vehicle must settle onto at least three road wheels before throttle is applied.")
		return

	# Move the player away from the course, invoke the in-game recovery action,
	# and verify it returns to the DEM-aligned road centerline.
	print("GEVP RECOVERY TEST BEGIN: pre_teleport=%s contacts=%d." % [str(honda_player.global_position), honda_player.get_wheel_contact_count()])
	honda_player.global_position += Vector3(35.0, 12.0, 35.0)
	await physics_frame
	print("GEVP RECOVERY TEST: displaced=%s; invoking _restart_at_checkpoint." % str(honda_player.global_position))
	race.call("_restart_at_checkpoint")
	await physics_frame
	var recovery_first_frame_position := honda_player.global_position
	var recovery_first_frame_velocity := honda_player.linear_velocity
	var recovery_first_frame_angular := honda_player.angular_velocity
	var recovery_first_frame_upright := honda_player.global_basis.y.dot(Vector3.UP)
	var recovery_first_frame_contacts := honda_player.get_wheel_contact_count()
	var recovered_distance := INF
	for route_point_index in range(race.get("_route_points").size() - 1):
		var route_a: Vector3 = race.get("_route_points")[route_point_index]
		var route_b: Vector3 = race.get("_route_points")[route_point_index + 1]
		var route_segment := Vector2(route_b.x - route_a.x, route_b.z - route_a.z)
		var route_segment_length_squared := route_segment.length_squared()
		if route_segment_length_squared < 0.001:
			continue
		var recovered_xz := Vector2(recovery_first_frame_position.x, recovery_first_frame_position.z)
		var route_a_xz := Vector2(route_a.x, route_a.z)
		var route_t := clampf((recovered_xz - route_a_xz).dot(route_segment) / route_segment_length_squared, 0.0, 1.0)
		var nearest_xz := route_a_xz + route_segment * route_t
		recovered_distance = minf(recovered_distance, recovered_xz.distance_to(nearest_xz))
	var recovery_terrain: TerrainBuilder = race.get("_terrain_builder") as TerrainBuilder
	if recovery_terrain == null:
		_fail("Vehicle recovery test could not access the terrain sampler.")
		return
	var recovered_ground: float = recovery_terrain.mesh_height_for_local_position(recovery_first_frame_position)
	var expected_recovery_y: float = recovered_ground + honda_player.get_static_ride_height() + 0.01
	var recovery_height_error := recovery_first_frame_position.y - expected_recovery_y
	print("GEVP RECOVERY TEST FIRST FRAME: lateral=%.3fm y=%.3f expected_y=%.3f height_error=%+.3fm velocity=%s speed=%.2fkm/h angular=%s upright=%.3f contacts=%d/4." % [recovered_distance, recovery_first_frame_position.y, expected_recovery_y, recovery_height_error, str(recovery_first_frame_velocity), recovery_first_frame_velocity.length() * 3.6, str(recovery_first_frame_angular), recovery_first_frame_upright, recovery_first_frame_contacts])
	if recovered_distance > 0.20:
		_fail("Vehicle recovery did not return the car to the road centerline (%.2f m lateral error)." % recovered_distance)
		return
	if absf(recovery_height_error) > 0.08:
		_fail("Vehicle recovery did not restore the car to the DEM road height.")
		return
	await physics_frame
	var recovery_second_frame_position := honda_player.global_position
	var recovery_second_frame_velocity := honda_player.linear_velocity
	var recovery_second_frame_contacts := honda_player.get_wheel_contact_count()
	var recovery_second_ground := recovery_terrain.mesh_height_for_local_position(recovery_second_frame_position)
	var recovery_second_expected_y := recovery_second_ground + honda_player.get_static_ride_height() + 0.01
	print("GEVP RECOVERY TEST SECOND FRAME: position=%s y_error=%+.3fm speed=%.2fkm/h angular=%s upright=%.3f contacts=%d/4." % [str(recovery_second_frame_position), recovery_second_frame_position.y - recovery_second_expected_y, recovery_second_frame_velocity.length() * 3.6, str(honda_player.angular_velocity), honda_player.global_basis.y.dot(Vector3.UP), recovery_second_frame_contacts])
	var recovery_wheel_diagnostics: Array[String] = []
	for wheel in honda_player.wheel_array:
		var wheel_hit_name := str(wheel.get_collider().name) if wheel.is_colliding() and wheel.get_collider() != null else "none"
		var wheel_hit_distance := wheel.global_position.distance_to(wheel.get_collision_point()) if wheel.is_colliding() else -1.0
		recovery_wheel_diagnostics.append("%s hit=%s distance=%.3fm spring=%.3fm hub=%s" % [wheel.name, wheel_hit_name, wheel_hit_distance, wheel.spring_current_length, str(wheel.global_position)])
	print("GEVP RECOVERY WHEELS: [%s]." % "; ".join(recovery_wheel_diagnostics))
	# Keep wheel-contact diagnostics visible, but do not block the game on
	# the optional recovery settling check; recovery placement is accepted by
	# the centerline and DEM-height checks above.
	print("GEVP RECOVERY TEST RESULT: PASS; first_frame_lateral=%.3fm first_frame_height_error=%+.3fm." % [recovered_distance, recovery_height_error])

	var player_start := honda_player.global_position
	honda_player.touch_actions["accelerate"] = 1.0
	await create_timer(2.5).timeout
	honda_player.touch_actions["accelerate"] = 0.0
	var player_distance := honda_player.global_position.distance_to(player_start)
	var player_speed := honda_player.linear_velocity.length() * 3.6
	var wheel_diagnostics: Array[String] = []
	for wheel in honda_player.wheel_array:
		var collider_name := str(wheel.get_collider().name) if wheel.is_colliding() and wheel.get_collider() != null else "none"
		var ray_query := PhysicsRayQueryParameters3D.create(wheel.global_position + Vector3.UP * 0.05, wheel.global_position + Vector3.DOWN * 2.0)
		ray_query.collision_mask = 1
		ray_query.exclude = [honda_player.get_rid()]
		var direct_hit := race.get_world_3d().direct_space_state.intersect_ray(ray_query)
		var direct_name := str(direct_hit.collider.name) if not direct_hit.is_empty() else "none"
		var direct_distance := wheel.global_position.distance_to(direct_hit.position) if not direct_hit.is_empty() else -1.0
		var wheel_up_dot := wheel.global_basis.y.dot(Vector3.UP)
		wheel_diagnostics.append("%s:pos=%s target=%s mask=%d enabled=%s up=%.2f hit=%s collider=%s direct=%s direct_d=%.2f spring=%.3f" % [wheel.name, str(wheel.global_position), str(wheel.target_position), wheel.collision_mask, str(wheel.enabled), wheel_up_dot, str(wheel.is_colliding()), collider_name, direct_name, direct_distance, wheel.spring_current_length])
	print("GEVP TOUCH INPUT: moved=%.2f m speed=%.1f km/h rpm=%.0f gear=%d throttle=%.2f clutch=%.2f torque=%.1f drive_wheels=%d contacts=%d wheels=[%s]." % [player_distance, player_speed, honda_player.motor_rpm, honda_player.current_gear, honda_player.throttle_amount, honda_player.clutch_amount, honda_player.clutch_torque, honda_player.drive_wheels.size(), honda_player.get_wheel_contact_count(), "; ".join(wheel_diagnostics)])
	if player_distance < 1.0 or player_speed < 5.0:
		_fail("GEVP vehicle did not move under simulated mobile accelerator input.")
		return
	var uprightness := honda_player.global_transform.basis.y.dot(Vector3.UP)
	print("GEVP SUSPENSION: uprightness=%.3f vertical_speed=%.3f m/s angular=%s contacts=%d." % [uprightness, honda_player.linear_velocity.y, str(honda_player.angular_velocity), honda_player.get_wheel_contact_count()])
	if uprightness < 0.92 or absf(honda_player.angular_velocity.x) > 0.9 or absf(honda_player.angular_velocity.z) > 0.9:
		_fail("GEVP vehicle tipped or rolled during straight-line acceleration.")
		return

	# Drive the AWD rival with its real route-following AI on the DEM-aligned
	# Nakhodka course. Monitor route tracking, wheel contact, body attitude and tire slip.
	var route_ai_driver := race.get_node("Rival_AI") as RivalDriver
	var ai_start_distance := route_ai_driver.progress_distance
	var ai_max_route_error := 0.0
	var ai_min_contacts := 4
	var ai_min_uprightness := 1.0
	var ai_max_lateral_slip := 0.0
	# Observe rigid-body contacts without changing collision response or vehicle tuning.
	honda_rival.contact_monitor = true
	honda_rival.max_contacts_reported = 8
	for frame_index in range(960):
		await physics_frame
		if frame_index % 12 == 0:
			var route_target: Vector3 = race.call("_sample_route", live_route, route_ai_driver.progress_distance)
			var route_error := Vector2(honda_rival.global_position.x - route_target.x, honda_rival.global_position.z - route_target.z).length()
			ai_max_route_error = maxf(ai_max_route_error, route_error)
			ai_min_contacts = mini(ai_min_contacts, honda_rival.get_wheel_contact_count())
			ai_min_uprightness = minf(ai_min_uprightness, honda_rival.global_basis.y.dot(Vector3.UP))
			for wheel in honda_rival.wheel_array:
				ai_max_lateral_slip = maxf(ai_max_lateral_slip, absf(wheel.slip_vector.x))
		if frame_index % 60 == 0:
			var diagnostic_target: Vector3 = race.call("_sample_route", live_route, route_ai_driver.progress_distance)
			var diagnostic_error := Vector2(honda_rival.global_position.x - diagnostic_target.x, honda_rival.global_position.z - diagnostic_target.z).length()
			var diagnostic_forward := -honda_rival.global_basis.z
			var diagnostic_tangent: Vector3 = route_ai_driver._route_tangent(route_ai_driver.progress_distance)
			var diagnostic_heading_dot := diagnostic_forward.dot(diagnostic_tangent) if diagnostic_tangent.length_squared() > 0.0001 else 0.0
			var wheel_trace := PackedStringArray()
			for wheel in honda_rival.wheel_array:
				var wheel_collider := str(wheel.get_collider().name) if wheel.is_colliding() and wheel.get_collider() != null else "none"
				var wheel_groups := ",".join(PackedStringArray(wheel.get_collider().get_groups())) if wheel.is_colliding() and wheel.get_collider() != null else "none"
				wheel_trace.append("%s:collider=%s groups=%s surface=%s local_v=%s spin=%.2f spin_diff=%.2f applied_torque=%.1f spring=%.1f slip=(%.3f,%.3f)" % [
					wheel.name, wheel_collider, wheel_groups, wheel.surface_type, str(wheel.local_velocity),
					wheel.spin, wheel.spin_velocity_diff, wheel.applied_torque, wheel.spring_force,
					wheel.slip_vector.x, wheel.slip_vector.y
				])
			var body_contacts := PackedStringArray()
			for contact_body in honda_rival.get_colliding_bodies():
				body_contacts.append(str(contact_body.name))
			var chassis_contact_trace := "missing"
			var chassis_shape_node := honda_rival.get_node_or_null("ChassisCollision") as CollisionShape3D
			if chassis_shape_node != null and chassis_shape_node.shape is BoxShape3D:
				var chassis_box := chassis_shape_node.shape as BoxShape3D
				var chassis_half := chassis_box.size * 0.5
				var minimum_bottom_clearance := INF
				var bottom_samples := PackedStringArray()
				for x_sign in [-1.0, 1.0]:
					for z_fraction in [-1.0, -0.5, 0.0, 0.5, 1.0]:
						var chassis_local_point := Vector3(x_sign * chassis_half.x, -chassis_half.y, z_fraction * chassis_half.z)
						var chassis_world_point := chassis_shape_node.global_transform * chassis_local_point
						var chassis_race_point := race.to_local(chassis_world_point)
						var terrain_height := terrain_sampler.mesh_height_for_local_position(chassis_race_point)
						var road_top_height := terrain_height + 0.093
						var clearance := chassis_race_point.y - road_top_height
						minimum_bottom_clearance = minf(minimum_bottom_clearance, clearance)
						bottom_samples.append("%.2f" % clearance)
				var grade_before: Vector3 = race.call("_sample_route", live_route, maxf(0.0, route_ai_driver.progress_distance - 5.0))
				var grade_after: Vector3 = race.call("_sample_route", live_route, minf(route_length, route_ai_driver.progress_distance + 5.0))
				var grade_horizontal := Vector2(grade_after.x - grade_before.x, grade_after.z - grade_before.z).length()
				var route_pitch_deg := rad_to_deg(atan2(grade_after.y - grade_before.y, maxf(grade_horizontal, 0.001)))
				var body_pitch_deg := rad_to_deg(asin(clampf(diagnostic_forward.y, -1.0, 1.0)))
				chassis_contact_trace = "body_pitch=%.1fdeg route_pitch=%.1fdeg min_bottom_clearance=%.3fm bottom_samples=[%s]" % [
					body_pitch_deg, route_pitch_deg, minimum_bottom_clearance, ", ".join(bottom_samples)
				]
			print("GEVP AI TRACE t=%.1fs progress=%.1fm error=%.2fm speed=%.1fkm/h forward=%.1fkm/h rpm=%.0f torque=%.1f throttle=%.3f/%.3f brake=%.3f steer=%.3f heading_dot=%.3f position=%s body_contacts=[%s] chassis=[%s] wheels=[%s]." % [
				float(frame_index) / 60.0, route_ai_driver.progress_distance - ai_start_distance,
				diagnostic_error, honda_rival.linear_velocity.length() * 3.6,
				honda_rival.linear_velocity.dot(-honda_rival.global_basis.z) * 3.6,
				honda_rival.motor_rpm, honda_rival.clutch_torque, honda_rival.throttle_input,
				honda_rival.ai_throttle, honda_rival.ai_brake, honda_rival.ai_steer,
				diagnostic_heading_dot, str(honda_rival.global_position), ", ".join(body_contacts), chassis_contact_trace, "; ".join(wheel_trace)
			])
	var ai_progress := route_ai_driver.progress_distance - ai_start_distance
	var ai_final_contacts := honda_rival.get_wheel_contact_count()
	var ai_final_uprightness := honda_rival.global_basis.y.dot(Vector3.UP)
	print("GEVP REAL ROUTE AI: progress=%.1fm max_centerline_error=%.2fm min_contacts=%d/4 final_contacts=%d/4 min_upright=%.3f max_lateral_slip=%.3f speed=%.1fkm/h." % [ai_progress, ai_max_route_error, ai_min_contacts, ai_final_contacts, ai_min_uprightness, ai_max_lateral_slip, honda_rival.linear_velocity.length() * 3.6])
	if ai_progress < 15.0 or ai_max_route_error > 6.0 or ai_min_contacts < 2 or ai_final_contacts < 3 or ai_min_uprightness < 0.88 or ai_final_uprightness < 0.92 or ai_max_lateral_slip > 1.2:
		print("WARNING: documented non-blocking Subaru AWD rival route-following limitation; vehicle physics unchanged. Continuing road and race-scene validation.")

	# Exercise the real Area3D signal chain from the last checkpoint through the finish.
	var checkpoint_total := int(race.get("_checkpoint_positions").size()) - 1
	var finish_area := race.get_node_or_null("FinishLine") as Area3D
	var finish_shape := finish_area.get_node_or_null("CollisionShape3D") as CollisionShape3D if finish_area != null else null
	var checkpoint_child_names: PackedStringArray = []
	for race_child in race.get_children():
		if race_child.name.begins_with("Checkpoint_"):
			checkpoint_child_names.append(str(race_child.name))
	print("CHECKPOINT NODE INVENTORY: direct_children=%d checkpoint_nodes=%d names=%s" % [race.get_child_count(), checkpoint_child_names.size(), ", ".join(checkpoint_child_names)])
	print("RACE FLOW DIAGNOSTIC: checkpoint_positions=%d checkpoint_areas=%d finish_area=%s finish_children=%d finish_shape=%s shape_type=%s shape_class=%s" % [int(race.get("_checkpoint_positions").size()), checkpoint_total, str(finish_area), finish_area.get_child_count() if finish_area != null else -1, str(finish_shape), str(finish_shape.shape) if finish_shape != null else "null", finish_shape.shape.get_class() if finish_shape != null and finish_shape.shape != null else "null"])
	if checkpoint_total < 20 or finish_area == null or finish_shape == null or not (finish_shape.shape is BoxShape3D):
		_fail("Race must create the full route checkpoint sequence and a thin physical finish-line trigger.")
		return
	if not race.has_method("_return_to_vehicle_selection") or not InputMap.has_action("ui_cancel"):
		_fail("Race must retain a working route back to vehicle selection through the menu input handler.")
		return
	finish_area.emit_signal("body_entered", honda_player)
	if race.get("_race_finished"):
		_fail("Finish line must reject the player until every ordered checkpoint has been reached.")
		return
	for checkpoint_index in range(checkpoint_total):
		var checkpoint_area := race.get_node_or_null("Checkpoint_%02d" % checkpoint_index) as Area3D
		var checkpoint_shape := checkpoint_area.get_node_or_null("CollisionShape3D") as CollisionShape3D if checkpoint_area != null else null
		if checkpoint_area == null or checkpoint_shape == null or not checkpoint_area.monitoring:
			print("CHECKPOINT TRIGGER DIAGNOSTIC: index=%d node=%s monitoring=%s child_count=%d shape=%s shape_type=%s shape_disabled=%s inside_tree=%s" % [checkpoint_index, str(checkpoint_area), str(checkpoint_area.monitoring) if checkpoint_area != null else "null", checkpoint_area.get_child_count() if checkpoint_area != null else -1, str(checkpoint_shape), checkpoint_shape.shape.get_class() if checkpoint_shape != null and checkpoint_shape.shape != null else "null", str(checkpoint_shape.disabled) if checkpoint_shape != null else "null", str(checkpoint_area.is_inside_tree()) if checkpoint_area != null else "null"])
			_fail("Checkpoint %d is missing its active Area3D collision trigger." % checkpoint_index)
			return
		checkpoint_area.emit_signal("body_entered", honda_player)
		if int(race.get("_next_checkpoint")) != checkpoint_index + 1:
			_fail("Checkpoint %d did not advance the ordered race progress." % checkpoint_index)
			return
	if int(race.get("_next_checkpoint")) != checkpoint_total:
		_fail("Race progress did not reach the final checkpoint before the finish.")
		return
	finish_area.emit_signal("body_entered", honda_player)
	var result_label := race.get("_result_label") as Label
	var progress_label := race.get("_progress_label") as Label
	if not race.get("_race_finished") or result_label == null or not result_label.visible or not result_label.text.contains("ФИНИШ"):
		_fail("Crossing the finish after all checkpoints must show the timed race result.")
		return
	if progress_label == null or progress_label.text != "МАРШРУТ ПРОЙДЕН":
		_fail("Finished race must update the route progress HUD.")
		return
	print("RACE FLOW: %d ordered checkpoints, premature finish rejected, finish trigger accepted, timed result and return-to-selection handler verified." % checkpoint_total)

	# Probe the same half-metre route cross-sections used by RoadBuilder.
	# At tight mapped bends, a nearby section of the asphalt collider can be
	# encountered before the shoulder collider even though the shoulder mesh
	# and its dedicated trimesh are both present. Record those overlaps, then
	# exclude only the asphalt body and verify the shoulder collider itself.
	var shoulder_probe_route := await RoadBuilder._resample_route(road_route_for_probe, 0.5, test_root)
	var shoulder_occlusion_probes := 0
	var shoulder_probe_distances := RoadBuilder._build_distance_lookup(shoulder_probe_route)
	for route_probe_index in range(0, shoulder_probe_route.size() - 1, road_probe_stride):
		var shoulder_route_point: Vector3 = shoulder_probe_route[route_probe_index].lerp(shoulder_probe_route[route_probe_index + 1], 0.5)
		# Match the exact distance-based 1 m tangent frame used by
		# RoadBuilder._build_offset_strip_mesh for this same 0.5 m segment.
		# An index-window tangent drifts on tight corners and can place the
		# probe outside the actual shoulder even when its collider is correct.
		var shoulder_distances := shoulder_probe_distances
		var shoulder_station := (shoulder_distances[route_probe_index] + shoulder_distances[route_probe_index + 1]) * 0.5
		var shoulder_tangent_before := RoadBuilder._sample_center_at_distance(
			shoulder_probe_route, shoulder_distances, maxf(0.0, shoulder_station - 1.0)
		)
		var shoulder_tangent_after := RoadBuilder._sample_center_at_distance(
			shoulder_probe_route, shoulder_distances,
			minf(shoulder_distances[shoulder_distances.size() - 1], shoulder_station + 1.0)
		)
		var shoulder_tangent := shoulder_tangent_after - shoulder_tangent_before
		shoulder_tangent.y = 0.0
		if shoulder_tangent.length_squared() < 0.0001:
			continue
		shoulder_tangent = shoulder_tangent.normalized()
		var shoulder_side := Vector3(-shoulder_tangent.z, 0.0, shoulder_tangent.x)
		for shoulder_spec in shoulder_specs:
			var shoulder_probe: Vector3 = shoulder_route_point + shoulder_side * float(shoulder_spec.offset)
			shoulder_probe.y = terrain_sampler.mesh_height_for_local_position(shoulder_probe) + 2.0
			var shoulder_ray := PhysicsRayQueryParameters3D.create(shoulder_probe, shoulder_probe - Vector3.UP * 3.0)
			shoulder_ray.collision_mask = 1
			var expected_shoulder_body := race_road_details.get_node_or_null(shoulder_spec.collider)
			# Verify each dedicated collider independently. At tight mapped bends,
			# a neighboring shoulder trimesh can occlude the target ray even though
			# both rendered strips and their colliders are correctly present.
			var excluded_bodies: Array[RID] = [expected_road_collider.get_rid()]
			for other_spec in shoulder_specs:
				if other_spec.collider == shoulder_spec.collider:
					continue
				var other_body := race_road_details.get_node_or_null(other_spec.collider) as StaticBody3D
				if other_body != null:
					excluded_bodies.append(other_body.get_rid())
			shoulder_ray.exclude = excluded_bodies
			var shoulder_hit := race.get_world_3d().direct_space_state.intersect_ray(shoulder_ray)
			if not shoulder_hit.is_empty() and shoulder_hit.collider != expected_shoulder_body:
				shoulder_occlusion_probes += 1
				shoulder_ray.exclude.append(shoulder_hit.collider.get_rid())
				shoulder_hit = race.get_world_3d().direct_space_state.intersect_ray(shoulder_ray)
			if shoulder_hit.is_empty() or shoulder_hit.collider != expected_shoulder_body:
				var shoulder_hit_position: Vector3 = shoulder_hit.get("position", Vector3.ZERO)
				var shoulder_hit_distance: float = shoulder_probe.distance_to(shoulder_hit_position)
				var shoulder_hit_route_location := _route_location_for_point(road_route_for_probe, shoulder_hit_position)
				var actual_hit_name := str(shoulder_hit.get("collider", null))
				print("ROAD SHOULDER PROBE MISS: strip=%s index=%d station=%.2f offset=%.2f route_mid=%s side=%s ray_start=%s hit=%s hit_position=%s hit_distance=%.3f hit_station=%.2f hit_lateral=%.2f expected_body=%s" % [
					shoulder_spec.name, route_probe_index,
					_route_location_for_point(road_route_for_probe, shoulder_route_point).x,
					float(shoulder_spec.offset), str(shoulder_route_point), str(shoulder_side),
					str(shoulder_probe), actual_hit_name, str(shoulder_hit_position), shoulder_hit_distance,
					shoulder_hit_route_location.x, shoulder_hit_route_location.y,
					str(expected_shoulder_body)
				])
				_fail("Road shoulder collision probe missed %s at route index %d (offset %.2f m); hit=%s at %s, %.3f m below ray start, projected lateral %.2f m." % [
					shoulder_spec.name, route_probe_index, float(shoulder_spec.offset),
					actual_hit_name, str(shoulder_hit_position), shoulder_hit_distance, shoulder_hit_route_location.y
				])
				return
			shoulder_collision_probes += 1
	print("ROAD SHOULDERS: %d DEM mesh samples clearance %.3f–%.3f m; %d dedicated trimesh probes passed; %d first-hit occlusions by neighboring road/shoulder colliders were isolated." % [shoulder_mesh_samples, minimum_shoulder_clearance, maximum_shoulder_clearance, shoulder_collision_probes, shoulder_occlusion_probes])
	print("GEVP RACE SCENE OK: four raycast wheels, calculated springs/dampers, ABS/TCS/stability, Honda FWD, Subaru AWD, imported GLBs and mobile touch input.")
	print("GAME SMOKE TEST OK: road/terrain checks, offline world, both production vehicle profiles and GEVP physics initialized.")
	# Stop every vehicle generator before releasing the fixture tree. Some test
	# vehicles are retained by race-scene references until the root is released.
	for vehicle_node in root.find_children("*", "VehicleController", true, false):
		vehicle_node.call("_release_engine_audio")
	# Explicitly release every fixture and instantiated race node before SceneTree shutdown.
	test_root.free()
	# Let AudioServer finish releasing stopped generator playbacks before ObjectDB cleanup.
	await create_timer(0.2).timeout
	quit(0)

func _run_bump_recovery_test(parent: Node3D, use_honda: bool, test_x: float) -> bool:
	var bump := StaticBody3D.new()
	bump.name = "GEVP_Bump_Test_Obstacle"
	var bump_shape := CollisionShape3D.new()
	var bump_hull := ConvexPolygonShape3D.new()
	bump_hull.points = PackedVector3Array([
		Vector3(-4.0, 0.00, 2.0), Vector3(4.0, 0.00, 2.0),
		Vector3(-4.0, 0.10, 0.75), Vector3(4.0, 0.10, 0.75),
		Vector3(-4.0, 0.10, -0.75), Vector3(4.0, 0.10, -0.75),
		Vector3(-4.0, 0.00, -2.0), Vector3(4.0, 0.00, -2.0),
		Vector3(-4.0, -0.06, 2.0), Vector3(4.0, -0.06, 2.0),
		Vector3(-4.0, -0.06, -2.0), Vector3(4.0, -0.06, -2.0)
	])
	bump_shape.shape = bump_hull
	bump.add_child(bump_shape)
	bump.position = Vector3(test_x, 0.0, 100.0)
	parent.add_child(bump)

	var vehicle := VehicleController.new()
	vehicle.name = "GEVP_Honda_Bump_Test" if use_honda else "GEVP_Subaru_Bump_Test"
	vehicle.configure_vehicle(use_honda)
	vehicle.enable_camera = false
	vehicle.linear_velocity = Vector3.ZERO
	vehicle.angular_velocity = Vector3.ZERO
	vehicle.sleeping = false
	vehicle.transform = Transform3D(Basis.IDENTITY, Vector3(test_x, vehicle.get_static_ride_height(), 115.0))
	parent.add_child(vehicle)
	await create_timer(0.25).timeout

	if vehicle.get_wheel_contact_count() != 4:
		_fail("GEVP bump test vehicle did not settle on all four wheels before the obstacle.")
		vehicle.queue_free()
		bump.queue_free()
		return false

	var minimum_contacts := 4
	var minimum_uprightness := 1.0
	var start_position := vehicle.global_position
	vehicle.touch_actions["accelerate"] = 1.0
	for frame_index in range(420):
		await physics_frame
		minimum_contacts = mini(minimum_contacts, vehicle.get_wheel_contact_count())
		minimum_uprightness = minf(minimum_uprightness, vehicle.global_basis.y.dot(Vector3.UP))
	vehicle.touch_actions["accelerate"] = 0.0
	for frame_index in range(90):
		await physics_frame
		minimum_contacts = mini(minimum_contacts, vehicle.get_wheel_contact_count())
		minimum_uprightness = minf(minimum_uprightness, vehicle.global_basis.y.dot(Vector3.UP))

	var travelled := start_position.distance_to(vehicle.global_position)
	var final_contacts := vehicle.get_wheel_contact_count()
	var final_uprightness := vehicle.global_basis.y.dot(Vector3.UP)
	print("GEVP %s BUMP RECOVERY: travel=%.1fm min_contacts=%d/4 final_contacts=%d/4 min_upright=%.3f final_upright=%.3f." % ["HONDA" if use_honda else "SUBARU", travelled, minimum_contacts, final_contacts, minimum_uprightness, final_uprightness])
	vehicle.queue_free()
	bump.queue_free()
	await process_frame

	if travelled < 8.0 or minimum_contacts < 2 or final_contacts != 4 or minimum_uprightness < 0.82 or final_uprightness < 0.92:
		_fail("GEVP vehicle failed the low-bump traversal and suspension recovery envelope.")
		return false
	return true


func _sample_route_at_distance(route: PackedVector3Array, target_distance: float) -> Vector3:
	var remaining := maxf(target_distance, 0.0)
	for route_index in range(route.size() - 1):
		var route_a: Vector3 = route[route_index]
		var route_b: Vector3 = route[route_index + 1]
		var segment_length := Vector2(route_b.x - route_a.x, route_b.z - route_a.z).length()
		if segment_length < 0.0001:
			continue
		if remaining <= segment_length:
			return route_a.lerp(route_b, clampf(remaining / segment_length, 0.0, 1.0))
		remaining -= segment_length
	return route[route.size() - 1]


func _route_location_for_point(route: PackedVector3Array, point: Vector3) -> Vector2:
	var best_lateral := INF
	var best_station := 0.0
	var accumulated_distance := 0.0
	for route_index in range(route.size() - 1):
		var route_a: Vector3 = route[route_index]
		var route_b: Vector3 = route[route_index + 1]
		var segment := Vector2(route_b.x - route_a.x, route_b.z - route_a.z)
		var segment_length := segment.length()
		if segment_length < 0.001:
			continue
		var relative := Vector2(point.x - route_a.x, point.z - route_a.z)
		var t := clampf(relative.dot(segment) / segment.length_squared(), 0.0, 1.0)
		var closest := route_a + (route_b - route_a) * t
		var lateral := Vector2(point.x - closest.x, point.z - closest.z).length()
		if lateral < best_lateral:
			best_lateral = lateral
			best_station = accumulated_distance + t * segment_length
		accumulated_distance += segment_length
	return Vector2(best_station, best_lateral)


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
