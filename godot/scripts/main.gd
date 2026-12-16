extends Node3D

const ROUTE_PATH := "res://data/route-centerline.geojson"
const ROAD_WIDTH := 6.5

func _ready() -> void:
	_setup_environment()
	var route_points := RouteLoader.load_route(ROUTE_PATH)
	if route_points.size() < 2:
		return

	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.105, 0.115, 0.125)
	asphalt.roughness = 0.94
	var road := RoadBuilder.build_road(route_points, ROAD_WIDTH, 0.08, asphalt)
	road.name = "CanonicalRoadCenterline"
	add_child(road)

	_add_ground(route_points)
	_add_start_car(route_points[0])

	var direction := (route_points[1] - route_points[0]).normalized()
	var camera := Camera3D.new()
	camera.name = "PreviewCamera"
	camera.position = route_points[0] - direction * 18.0 + Vector3.UP * 8.0
	camera.look_at(route_points[0] + direction * 12.0, Vector3.UP)
	camera.current = true
	camera.fov = 70.0
	add_child(camera)

	print("Loaded canonical Nakhodka route: ", route_points.size(), " vertices.")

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

func _add_ground(points: PackedVector3Array) -> void:
	var center := (points[0] + points[points.size() - 1]) * 0.5
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8500.0, 8500.0)
	ground.mesh = plane
	ground.position = Vector3(center.x, -0.65, center.z)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.19, 0.28, 0.16)
	material.roughness = 1.0
	ground.material_override = material
	add_child(ground)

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
