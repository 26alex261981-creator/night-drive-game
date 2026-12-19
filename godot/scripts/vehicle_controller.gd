extends Vehicle
class_name VehicleController

enum VehicleProfile { SUBARU_LEVORG, HONDA_CRZ }

var vehicle_profile: VehicleProfile = VehicleProfile.SUBARU_LEVORG
var _profile_configured := false
var vehicle_model_scene: PackedScene
@export var model_yaw_offset := 0.0
@export var enable_camera := true
var ai_controlled := false
var ai_steer := 0.0
var ai_throttle := 0.0
var ai_brake := 0.0
var ai_handbrake := false
var touch_actions: Dictionary = {}

var _camera: Camera3D
var _model_root: Node3D
var _model_body: Node3D
var _model_wheels: Array[Node3D] = []
var _wheel_nodes: Array[Node3D] = []
var _tail_lamp_materials: Array[StandardMaterial3D] = []
var _tail_lamp_shader_materials: Array[ShaderMaterial] = []
var running_lights_on := true
var brake_lights_active := false
var reverse_lights_active := false
var reverse_gear_engaged := false

func configure_vehicle(use_honda: bool) -> void:
	vehicle_profile = VehicleProfile.HONDA_CRZ if use_honda else VehicleProfile.SUBARU_LEVORG
	_profile_configured = true
	if use_honda:
		vehicle_mass = 1170.0
		front_weight_distribution = 0.60
		max_torque = 172.0
		max_rpm = 6600.0
		idle_rpm = 900.0
		clutch_out_rpm = 2400.0
		final_drive = 5.274
		gear_ratios = [2.526, 1.95, 1.55, 1.22, 0.96, 0.72, 0.421]
		front_torque_split = 1.0
		front_tire_radius = 0.300
		rear_tire_radius = 0.300
		front_spring_length = 0.20
		rear_spring_length = 0.20
		front_damping_ratio = 0.75
		rear_damping_ratio = 0.75
	else:
		vehicle_mass = 1550.0
		front_weight_distribution = 0.56
		max_torque = 250.0
		max_rpm = 6000.0
		idle_rpm = 750.0
		clutch_out_rpm = 2200.0
		final_drive = 3.900
		gear_ratios = [3.581, 2.75, 2.15, 1.68, 1.30, 0.98, 0.75, 0.570]
		front_torque_split = 0.5
		front_tire_radius = 0.325
		rear_tire_radius = 0.325
		front_spring_length = 0.20
		rear_spring_length = 0.20
		front_damping_ratio = 0.82
		rear_damping_ratio = 0.82
	automatic_transmission = true
	traction_control_max_slip = 8.0
	enable_stability = true
	stability_upright_spring = 1.0
	stability_upright_damping = 1000.0
	center_of_gravity_height_offset = -0.20
	linear_damp = 0.04
	angular_damp = 1.4
	continuous_cd = true
	can_sleep = false
	collision_layer = 2
	collision_mask = 3
	_build_torque_curve()

func _build_torque_curve() -> void:
	var curve := Curve.new()
	if vehicle_profile == VehicleProfile.HONDA_CRZ:
		curve.add_point(Vector2(0.0, 0.58))
		curve.add_point(Vector2(0.15, 0.78))
		curve.add_point(Vector2(0.40, 1.0))
		curve.add_point(Vector2(0.72, 0.88))
		curve.add_point(Vector2(1.0, 0.62))
	else:
		curve.add_point(Vector2(0.0, 0.55))
		curve.add_point(Vector2(0.22, 0.92))
		curve.add_point(Vector2(0.55, 1.0))
		curve.add_point(Vector2(0.80, 0.88))
		curve.add_point(Vector2(1.0, 0.68))
	torque_curve = curve

func _ready() -> void:
	if not _profile_configured:
		configure_vehicle(false)
	collision_layer = 2
	collision_mask = 3
	gravity_scale = 1.0
	linear_damp = 0.04
	angular_damp = 1.4
	can_sleep = false
	continuous_cd = true
	_build_chassis()
	_build_wheels()
	_attach_vehicle_model()
	if enable_camera:
		_build_camera()
	# Vehicle.initialize() configures the four Wheel raycasts, spring/damper
	# rates, axle coupling, differential and brake distribution.
	super._ready()

func _build_chassis() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "ChassisCollision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.82, 0.62, 4.45)
	collision.shape = shape
	collision.position = Vector3(0.0, -0.16, 0.0)
	add_child(collision)

func _make_wheel(node_name: String, position_local: Vector3) -> Wheel:
	var wheel := Wheel.new()
	wheel.name = node_name
	wheel.position = position_local
	var wheel_visual := Node3D.new()
	wheel_visual.name = "WheelVisualPivot"
	wheel.add_child(wheel_visual)
	wheel.wheel_node = wheel_visual
	add_child(wheel)
	_wheel_nodes.append(wheel)
	return wheel

func _build_wheels() -> void:
	# Vehicle origin is at wheel-hub height; the imported body is lowered
	# separately so suspension geometry is independent from the visual mesh.
	front_left_wheel = _make_wheel("FrontLeftWheel", Vector3(-0.79, 0.0, -1.38))
	front_right_wheel = _make_wheel("FrontRightWheel", Vector3(0.79, 0.0, -1.38))
	rear_left_wheel = _make_wheel("RearLeftWheel", Vector3(-0.79, 0.0, 1.38))
	rear_right_wheel = _make_wheel("RearRightWheel", Vector3(0.79, 0.0, 1.38))
	front_steering_ratio = 1.0
	rear_steering_ratio = 0.0
	front_tire_width = 215.0 if vehicle_profile == VehicleProfile.SUBARU_LEVORG else 195.0
	rear_tire_width = front_tire_width
	front_resting_ratio = 0.50
	rear_resting_ratio = 0.50
	front_arb_ratio = 0.25
	rear_arb_ratio = 0.22

func _attach_vehicle_model() -> void:
	if vehicle_model_scene == null:
		return
	_model_root = Node3D.new()
	_model_root.name = "VehicleModel"
	_model_root.position.y = -0.35
	_model_root.rotation.y = model_yaw_offset
	add_child(_model_root)
	var instance := vehicle_model_scene.instantiate()
	if instance is Node3D:
		_model_root.add_child(instance)
		_model_body = instance
		_setup_vehicle_lighting(instance)
		print("GEVP: attached imported vehicle model: ", instance.name)

func _setup_vehicle_lighting(candidate: Node3D) -> void:
	_tail_lamp_materials.clear()
	_tail_lamp_shader_materials.clear()
	for node in candidate.find_children("*", "MeshInstance3D", true, false):
		var mesh_node := node as MeshInstance3D
		if mesh_node == null or mesh_node.mesh == null:
			continue
		for surface_index in range(mesh_node.mesh.get_surface_count()):
			var source := mesh_node.mesh.surface_get_material(surface_index)
			if source is StandardMaterial3D:
				var material := (source as StandardMaterial3D).duplicate() as StandardMaterial3D
				if material.resource_name == "red_glass" or material.resource_name == "Rl1Mtl":
					material.emission_enabled = true
					material.emission = material.albedo_color
					material.emission_energy_multiplier = 0.32
					mesh_node.set_surface_override_material(surface_index, material)
					_tail_lamp_materials.append(material)

func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "FollowCamera"
	_camera.position = Vector3(0.0, 2.0, 3.65)
	_camera.rotation_degrees = Vector3(-22.5, 0.0, 0.0)
	_camera.fov = 64.0
	_camera.far = 6500.0
	_camera.current = true
	add_child(_camera)

func _physics_process(delta: float) -> void:
	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	var handbrake := 0.0
	if ai_controlled:
		steer = ai_steer
		throttle = ai_throttle
		brake = ai_brake
		handbrake = 1.0 if ai_handbrake else 0.0
	else:
		steer = maxf(Input.get_action_strength("steer_left"), float(touch_actions.get("steer_left", 0.0))) - maxf(Input.get_action_strength("steer_right"), float(touch_actions.get("steer_right", 0.0)))
		throttle = maxf(Input.get_action_strength("accelerate"), float(touch_actions.get("accelerate", 0.0)))
		brake = maxf(Input.get_action_strength("brake"), float(touch_actions.get("brake", 0.0)))
		handbrake = maxf(Input.get_action_strength("handbrake"), float(touch_actions.get("handbrake", 0.0)))
	steering_input = clampf(steer, -1.0, 1.0)
	throttle_input = clampf(throttle, 0.0, 1.0)
	brake_input = clampf(brake, 0.0, 1.0)
	handbrake_input = clampf(handbrake, 0.0, 1.0)
	_update_lighting_for_drive_state(brake_input, throttle_input, linear_velocity.dot(-global_basis.z) * 3.6)
	super._physics_process(delta)

func _update_lighting_for_drive_state(braking_input: float, _throttle: float, _signed_speed_kmh: float) -> void:
	reverse_gear_engaged = false
	_apply_lighting_state(braking_input > 0.05, false)

func set_running_lights_enabled(enabled: bool) -> void:
	running_lights_on = enabled
	_apply_lighting_state(brake_lights_active, false)

func _apply_lighting_state(brake_pressed: bool, _reverse_selected: bool) -> void:
	brake_lights_active = brake_pressed
	reverse_lights_active = false
	for material in _tail_lamp_materials:
		if is_instance_valid(material):
			material.emission_energy_multiplier = 12.0 if brake_pressed else (0.32 if running_lights_on else 0.0)

func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6
