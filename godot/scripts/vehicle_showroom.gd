extends Node3D
## Static inspection showroom for the two project-owned procedural car models.
## Run this scene directly in the Godot editor; it does not replace the race main scene.

const LEVORG_SCENE: PackedScene = preload("res://scenes/vehicles/levorg_vm4_procedural.tscn")
const HONDA_SCENE: PackedScene = preload("res://scenes/vehicles/honda_crz_zf2_procedural.tscn")

func _ready() -> void:
	_build_stage()
	_spawn_vehicle(LEVORG_SCENE, "Subaru Levorg VM4 2014", "Р490ОК 125", Vector3(-2.65, 0.0, 0.0), -7.0)
	_spawn_vehicle(HONDA_SCENE, "Honda CR-Z ZF2 2013", "Т717СЕ 125", Vector3(2.65, 0.0, 0.0), 7.0)
	_build_camera()

func _build_stage() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.035, 0.045, 0.065)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.68, 0.78)
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)

	var floor := MeshInstance3D.new()
	floor.name = "ShowroomFloor"
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(24.0, 22.0)
	floor.mesh = floor_mesh
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.075, 0.085, 0.105)
	floor_material.metallic = 0.28
	floor_material.roughness = 0.32
	floor.material_override = floor_material
	floor.position.y = -0.035
	add_child(floor)

	var key := DirectionalLight3D.new()
	key.name = "KeyLight"
	key.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	key.light_energy = 1.45
	key.shadow_enabled = true
	add_child(key)

	var fill := OmniLight3D.new()
	fill.name = "FrontFill"
	fill.position = Vector3(0.0, 4.0, -5.0)
	fill.light_color = Color(0.70, 0.82, 1.0)
	fill.light_energy = 520.0
	fill.omni_range = 15.0
	add_child(fill)

	var rim := OmniLight3D.new()
	rim.name = "RearRim"
	rim.position = Vector3(0.0, 3.5, 5.0)
	rim.light_color = Color(0.42, 0.62, 1.0)
	rim.light_energy = 650.0
	rim.omni_range = 14.0
	add_child(rim)

func _spawn_vehicle(scene: PackedScene, title: String, plate: String, at: Vector3, yaw: float) -> void:
	var vehicle := scene.instantiate() as Node3D
	vehicle.name = title.replace(" ", "_")
	vehicle.position = at
	vehicle.rotation_degrees.y = yaw
	add_child(vehicle)

	var caption := Label3D.new()
	caption.name = "VehicleCaption"
	caption.text = title + "\n" + plate
	caption.position = at + Vector3(0.0, 2.15, 0.15)
	caption.font_size = 40
	caption.pixel_size = 0.004
	caption.modulate = Color(0.92, 0.95, 1.0)
	caption.outline_size = 8
	caption.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(caption)

func _build_camera() -> void:
	var camera := Camera3D.new()
	camera.name = "ShowroomCamera"
	camera.position = Vector3(0.0, 3.15, -10.8)
	camera.fov = 48.0
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3(0.0, 0.88, 0.15), Vector3.UP)
