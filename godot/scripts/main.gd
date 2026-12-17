extends Node3D

const ROUTE_PATH := "res://data/route-centerline.geojson"
const ROAD_WIDTH := 6.5

func _ready() -> void:
	_setup_environment()
	_build_touch_controls()
	_build_performance_overlay()
	var route_points := RouteLoader.load_route(ROUTE_PATH)
	if route_points.size() < 2:
		return

	var route_data := _load_route_origin()
	var terrain_builder := TerrainBuilder.new()
	var terrain_result: Dictionary = await terrain_builder.build(
		float(route_data.x), float(route_data.y), self
	)
	if not terrain_result.get("ok", false):
		push_error("DEM terrain unavailable: " + str(terrain_result.get("error", "unknown error")))
		_add_flat_fallback(route_points)
		return

	for i in range(route_points.size()):
		route_points[i].y = terrain_builder.height_for_local_position(route_points[i]) + 0.14

	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.105, 0.115, 0.125)
	asphalt.roughness = 0.94
	var road := RoadBuilder.build_road(route_points, ROAD_WIDTH, 0.0, asphalt)
	road.name = "CanonicalRoadCenterline"
	add_child(road)
	RoadBuilder.add_mesh_collision(road, self)

	_add_start_car(route_points[0], route_points[1])
	print("Loaded canonical route: %d vertices. DEM elevation range: %.1f–%.1f m." % [
		route_points.size(),
		float(terrain_result.min_height),
		float(terrain_result.max_height)
	])

func _build_performance_overlay() -> void:
	# Keep the telemetry visible in debug APKs so device performance can be measured.
	if not OS.is_debug_build():
		return
	var layer := CanvasLayer.new()
	layer.name = "PerformanceTelemetry"
	layer.layer = 20
	add_child(layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(12.0, 12.0)
	panel.custom_minimum_size = Vector2(220.0, 74.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.015, 0.025, 0.035, 0.76)
	style.set_corner_radius_all(7)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	var label := Label.new()
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.86, 1.0, 0.88))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)

	var timer := Timer.new()
	timer.wait_time = 0.5
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		label.text = _get_performance_text()
	)
	layer.add_child(timer)
	label.text = _get_performance_text()

func _get_performance_text() -> String:
	var fps := Engine.get_frames_per_second()
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var video_mb := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	return "FPS: %d\nDraw calls: %d\nTriangles/indices: %d\nVRAM: %.0f MB" % [
		fps, draw_calls, primitives, video_mb
	]

func _load_route_origin() -> Vector2:
	var file := FileAccess.open(ROUTE_PATH, FileAccess.READ)
	if file == null:
		return Vector2.ZERO
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return Vector2.ZERO
	for feature in parsed.get("features", []):
		if feature.get("properties", {}).get("kind", "") == "route_centerline":
			var first = feature.get("geometry", {}).get("coordinates", [])[0]
			return Vector2(float(first[0]), float(first[1]))
	return Vector2.ZERO

func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.18, 0.42, 0.72)
	sky_material.sky_horizon_color = Color(0.72, 0.82, 0.9)
	sky_material.ground_bottom_color = Color(0.12, 0.16, 0.12)
	sky_material.ground_horizon_color = Color(0.55, 0.62, 0.58)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)

func _add_flat_fallback(points: PackedVector3Array) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.19, 0.28, 0.16)
	var plane := MeshInstance3D.new()
	var plane_mesh := PlaneMesh.new()
	plane_mesh.size = Vector2(8500.0, 8500.0)
	plane.mesh = plane_mesh
	plane.material_override = material
	plane.position = Vector3.ZERO
	add_child(plane)
	RoadBuilder.add_flat_ground_collision(self, plane_mesh.size, 0.0)
	var road_material := StandardMaterial3D.new()
	road_material.albedo_color = Color(0.105, 0.115, 0.125)
	var road := RoadBuilder.build_road(points, ROAD_WIDTH, 0.0, road_material)
	add_child(road)
	RoadBuilder.add_mesh_collision(road, self)
	_add_start_car(points[0], points[1])

func _add_start_car(start: Vector3, next_point: Vector3) -> void:
	var car := VehicleController.new()
	car.name = "Levorg_Player"
	add_child(car)
	car.global_position = start + Vector3.UP * 0.37
	var forward := (next_point - start).normalized()
	car.global_basis = Basis.looking_at(forward, Vector3.UP)

func _build_touch_controls() -> void:
	if not OS.has_feature("mobile"):
		return
	var layer := CanvasLayer.new()
	layer.name = "TouchControls"
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(root)
	_add_hold_button(root, "◀", "steer_left", Vector2(24, -112), Vector2(82, 82), false)
	_add_hold_button(root, "▶", "steer_right", Vector2(116, -112), Vector2(82, 82), false)
	_add_hold_button(root, "ГАЗ", "accelerate", Vector2(-112, -208), Vector2(94, 94), true)
	_add_hold_button(root, "ТОРМОЗ", "brake", Vector2(-216, -112), Vector2(94, 82), true)
	_add_hold_button(root, "РУЧНИК", "handbrake", Vector2(-112, -104), Vector2(94, 72), true)

func _add_hold_button(root: Control, caption: String, action: String, offset: Vector2, button_size: Vector2, right_side: bool) -> void:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = button_size
	button.size = button_size
	button.add_theme_font_size_override("font_size", 18)
	button.modulate = Color(1.0, 1.0, 1.0, 0.78)
	if right_side:
		button.anchor_left = 1.0
		button.anchor_right = 1.0
	else:
		button.anchor_left = 0.0
		button.anchor_right = 0.0
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = offset.x
	button.offset_right = offset.x + button_size.x
	button.offset_top = offset.y
	button.offset_bottom = offset.y + button_size.y
	button.button_down.connect(func(): Input.action_press(action))
	button.button_up.connect(func(): Input.action_release(action))
	root.add_child(button)

