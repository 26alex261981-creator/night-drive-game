extends Node3D

const ROUTE_PATH := "res://data/route-centerline.geojson"
const ROAD_WIDTH := 6.5

func _ready() -> void:
	_setup_environment()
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

	_add_start_car(route_points[0])
	_add_preview_camera(route_points)
	print("Loaded canonical route: %d vertices. DEM elevation range: %.1f–%.1f m." % [
		route_points.size(),
		float(terrain_result.min_height),
		float(terrain_result.max_height)
	])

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
	var road_material := StandardMaterial3D.new()
	road_material.albedo_color = Color(0.105, 0.115, 0.125)
	var road := RoadBuilder.build_road(points, ROAD_WIDTH, 0.1, road_material)
	add_child(road)
	_add_start_car(points[0])
	_add_preview_camera(points)

func _add_start_car(start: Vector3) -> void:
	var car := MeshInstance3D.new()
	car.name = "TemporaryCarPlaceholder"
	var body := BoxMesh.new()
	body.size = Vector3(1.85, 0.62, 4.5)
	car.mesh = body
	car.position = start + Vector3(0.0, 0.72, 0.0)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.015, 0.055, 0.22)
	paint.metallic = 0.72
	paint.roughness = 0.24
	car.material_override = paint
	add_child(car)

func _add_preview_camera(points: PackedVector3Array) -> void:
	var direction := (points[1] - points[0]).normalized()
	var camera := Camera3D.new()
	camera.name = "PreviewCamera"
	camera.position = points[0] - direction * 18.0 + Vector3.UP * 8.0
	camera.look_at(points[0] + direction * 12.0, Vector3.UP)
	camera.current = true
	camera.fov = 70.0
	add_child(camera)
