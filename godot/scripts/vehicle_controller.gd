extends Vehicle
class_name VehicleController

enum VehicleProfile { SUBARU_LEVORG, HONDA_CRZ }

var vehicle_profile: VehicleProfile = VehicleProfile.SUBARU_LEVORG
var _profile_configured := false
var cvt_ratio_min := 0.570
var cvt_ratio_max := 3.581
var cvt_target_rpm_cruise := 2200.0
var cvt_target_rpm_full_throttle := 4800.0
var max_speed_kmh := 190.0
var vehicle_model_scene: PackedScene
@export var model_yaw_offset := 0.0
@export var enable_camera := true
var ai_controlled := false
var ai_steer := 0.0
var ai_throttle := 0.0
var ai_brake := 0.0
var ai_handbrake := false
var touch_actions: Dictionary = {}
var _reverse_requested := false
var _engine_audio_player: AudioStreamPlayer3D
var _engine_audio_global_player: AudioStreamPlayer
var _engine_audio_smoothed_rpm := 0.0
var _engine_audio_base_volume_db := -7.0
var _engine_audio_restart_wait := 0.0
var _redline_pulse_phase := 0.0

var _camera: Camera3D
var _model_root: Node3D
var _model_body: Node3D
var _model_wheels: Array[Node3D] = []
var _wheel_nodes: Array[Node3D] = []
var _suspension_seeded_wheels: Array[bool] = [false, false, false, false]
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
		# Approximate initial axle split; manufacturer axle-load data was not found.
		front_weight_distribution = 0.60
		max_torque = 172.0
		max_rpm = 6600.0
		idle_rpm = 900.0
		clutch_out_rpm = 2400.0
		final_drive = 5.274
		cvt_ratio_min = 0.421
		cvt_ratio_max = 2.526
		cvt_target_rpm_cruise = 2600.0
		cvt_target_rpm_full_throttle = 6600.0
		motor_drag = 0.0015
		gear_ratios = [cvt_ratio_max]
		front_torque_split = 1.0
		# Alpha Dressed Label II CVT uses 205/45R17: 616.3 mm nominal diameter.
		front_tire_radius = 0.30815
		rear_tire_radius = 0.30815
		front_spring_length = 0.18
		rear_spring_length = 0.20
		front_resting_ratio = 0.55
		rear_resting_ratio = 0.55
		front_damping_ratio = 0.50
		rear_damping_ratio = 0.55
	else:
		# Standard 2014 1.6GT VM4 catalog curb mass; GT-S is 1550 kg.
		vehicle_mass = 1520.0
		# Approximate initial axle split; manufacturer axle-load data was not found.
		front_weight_distribution = 0.56
		max_torque = 250.0
		max_rpm = 6000.0
		idle_rpm = 750.0
		clutch_out_rpm = 2200.0
		final_drive = 3.900
		cvt_ratio_min = 0.570
		cvt_ratio_max = 3.581
		cvt_target_rpm_cruise = 2200.0
		cvt_target_rpm_full_throttle = 5600.0
		motor_drag = 0.0010
		gear_ratios = [cvt_ratio_max]
		front_torque_split = 0.5
		# 215/50R17 nominal diameter 646.8 mm.
		front_tire_radius = 0.3234
		rear_tire_radius = 0.3234
		front_spring_length = 0.18
		rear_spring_length = 0.20
		front_resting_ratio = 0.55
		rear_resting_ratio = 0.55
		front_damping_ratio = 0.50
		rear_damping_ratio = 0.55
	# Preserve the previous game design's realistic road-car speed ceiling.
	max_speed_kmh = 190.0
	# The GEVP transmission is driven as a continuously variable ratio below.
	reverse_ratio = 2.8
	automatic_transmission = false
	current_gear = 1
	requested_gear = 1
	# Match the upstream GEVP simcade reference engine inertia.
	motor_moment = 0.3
	traction_control_max_slip = 8.0
	enable_stability = true
	steering_slip_assist = 0.30
	countersteer_assist = 0.75
	stability_yaw_strength = 2.0
	stability_yaw_ground_multiplier = 4.0
	stability_upright_spring = 1.0
	stability_upright_damping = 1000.0
	center_of_gravity_height_offset = -0.14
	tire_stiffnesses = {"Road": 5.0, "Dirt": 0.5, "Grass": 0.5}
	coefficient_of_friction = {"Road": 2.0, "Dirt": 1.4, "Grass": 1.0}
	longitudinal_grip_ratio = {"Road": 0.55, "Dirt": 0.56, "Grass": 0.8}
	coefficient_of_drag = 0.35
	frontal_area = 2.0
	linear_damp = 0.04
	angular_damp = 1.4
	continuous_cd = true
	can_sleep = false
	collision_layer = 2
	collision_mask = 3
	_build_torque_curve()

func _calculate_speed_limiter(speed_kmh: float) -> float:
	return clampf((max_speed_kmh - speed_kmh) / 12.0, 0.0, 1.0)

func _calculate_cvt_ratio(forward_speed_mps: float, throttle: float) -> float:
	var target_rpm := lerpf(cvt_target_rpm_cruise, cvt_target_rpm_full_throttle, pow(clampf(throttle, 0.0, 1.0), 0.65))
	var wheel_rpm := absf(forward_speed_mps) / maxf(average_drive_wheel_radius, 0.1) * ANGULAR_VELOCITY_TO_RPM
	if wheel_rpm < 1.0:
		return cvt_ratio_max
	return clampf(target_rpm / (wheel_rpm * final_drive), cvt_ratio_min, cvt_ratio_max)

func process_transmission() -> void:
	# A single continuously-variable forward ratio plus the GEVP reverse ratio.
	if gear_ratios.is_empty():
		gear_ratios.append(cvt_ratio_max)
	gear_ratios[0] = _calculate_cvt_ratio(absf(local_velocity.z), throttle_amount)
	if _reverse_requested:
		current_gear = -1
		requested_gear = -1
	else:
		current_gear = 1
		requested_gear = 1

func _build_torque_curve() -> void:
	var curve := Curve.new()
	if vehicle_profile == VehicleProfile.HONDA_CRZ:
		# JDM ZF2 CVT combined output: peak 172 Nm at low/mid RPM and
		# 99 kW (135 PS) at 6600 RPM. The high-RPM curve is constrained to
		# the catalog power rating rather than extrapolating peak torque.
		curve.add_point(Vector2(0.0, 0.72))
		curve.add_point(Vector2(0.15, 0.98))
		curve.add_point(Vector2(0.40, 1.0))
		curve.add_point(Vector2(0.73, 0.84))
		curve.add_point(Vector2(1.0, 0.832))
	else:
		# VM4 FB16: 250 Nm plateau from 1800-4800 RPM, then taper to
		# approximately 125 kW at 5600 RPM (about 213 Nm).
		curve.add_point(Vector2(0.0, 0.55))
		curve.add_point(Vector2(0.30, 1.0))
		curve.add_point(Vector2(0.80, 1.0))
		curve.add_point(Vector2(0.933, 0.852))
		curve.add_point(Vector2(1.0, 0.78))
	torque_curve = curve

func _release_engine_audio() -> void:
	# Release either the global player-car stream or positional rival stream.
	if is_instance_valid(_engine_audio_player):
		_engine_audio_player.stop()
		_engine_audio_player.stream = null
	_engine_audio_player = null
	if is_instance_valid(_engine_audio_global_player):
		_engine_audio_global_player.stop()
		_engine_audio_global_player.stream = null
	_engine_audio_global_player = null

func _exit_tree() -> void:
	_release_engine_audio()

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
	_seed_initial_suspension_state()
	_setup_engine_audio()

func _seed_initial_suspension_state() -> bool:
	# GEVP's default Wheel.previous_compression is zero. If the car spawns already
	# sitting on the road, the first physics tick interprets static sag as an
	# instantaneous high-speed bump and can launch the chassis. Seed each damper
	# from its actual raycast contact, retrying on the first physics ticks if the
	# physics space has not registered the road collider during _ready().
	var all_seeded := true
	for wheel_index in range(_wheel_nodes.size()):
		if _suspension_seeded_wheels[wheel_index]:
			continue
		var wheel := _wheel_nodes[wheel_index] as Wheel
		if wheel == null:
			all_seeded = false
			continue
		var resting_ratio: float = front_resting_ratio if wheel_index < 2 else rear_resting_ratio
		var initial_compression: float = wheel.spring_length * resting_ratio * 1000.0
		wheel.force_raycast_update()
		if wheel.is_colliding():
			var hub_to_ground: float = wheel.get_collision_point().distance_to(wheel.global_position)
			var initial_spring_length: float = clampf(hub_to_ground - wheel.tire_radius, 0.0, wheel.spring_length)
			initial_compression = (wheel.spring_length - initial_spring_length) * 1000.0
			wheel.spring_current_length = initial_spring_length
			_suspension_seeded_wheels[wheel_index] = true
		else:
			all_seeded = false
		wheel.previous_compression = initial_compression
		wheel.previous_global_position = wheel.global_position
		wheel.local_velocity = Vector3.ZERO
	return all_seeded

func reset_suspension_after_teleport() -> void:
	# A recovery teleport invalidates each wheel's cached world-space history.
	# Re-seed damper compression and previous positions at the new location so
	# the next physics tick cannot interpret the teleport as an extreme bump.
	_suspension_seeded_wheels.fill(false)
	for wheel in _wheel_nodes:
		if wheel != null:
			wheel.local_velocity = Vector3.ZERO
	_seed_initial_suspension_state()

func _build_chassis() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "ChassisCollision"
	var shape := BoxShape3D.new()
	if vehicle_profile == VehicleProfile.HONDA_CRZ:
		shape.size = Vector3(1.74, 1.10, 4.08)
	else:
		shape.size = Vector3(1.78, 1.10, 4.69)
	collision.shape = shape
	# Keep the chassis shell above the wheel hubs, matching the GEVP reference rig.
	# A low box here would strike the road before the raycast tires and launch the car.
	collision.position = Vector3(0.0, 0.47, 0.0)
	add_child(collision)

func _make_wheel(node_name: String, position_local: Vector3) -> Wheel:
	var wheel := Wheel.new()
	wheel.name = node_name
	wheel.position = position_local
	wheel.enabled = true
	wheel.collision_mask = 1
	wheel.collide_with_bodies = true
	wheel.collide_with_areas = false
	wheel.exclude_parent = true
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
	var half_track := 0.7725 if vehicle_profile == VehicleProfile.SUBARU_LEVORG else 0.7575
	var half_wheelbase := 1.325 if vehicle_profile == VehicleProfile.SUBARU_LEVORG else 1.2175
	front_left_wheel = _make_wheel("FrontLeftWheel", Vector3(-half_track, 0.0, -half_wheelbase))
	front_right_wheel = _make_wheel("FrontRightWheel", Vector3(half_track, 0.0, -half_wheelbase))
	rear_left_wheel = _make_wheel("RearLeftWheel", Vector3(-half_track, 0.0, half_wheelbase))
	rear_right_wheel = _make_wheel("RearRightWheel", Vector3(half_track, 0.0, half_wheelbase))
	front_steering_ratio = 1.0
	rear_steering_ratio = 0.0
	front_tire_width = 215.0 if vehicle_profile == VehicleProfile.SUBARU_LEVORG else 205.0
	rear_tire_width = front_tire_width
	front_arb_ratio = 0.25
	rear_arb_ratio = 0.22

func _attach_vehicle_model() -> void:
	if vehicle_model_scene == null:
		return
	_model_root = Node3D.new()
	_model_root.name = "VehicleModel"
	# Align the lowest point of the imported model (including its visible tires)
	# with the actual static tire contact height. This corrects GLB origin differences
	# without moving the GEVP chassis, raycasts, springs or collision geometry.
	_model_root.rotation.y = model_yaw_offset
	add_child(_model_root)
	var instance := vehicle_model_scene.instantiate()
	if instance is Node3D:
		_model_root.add_child(instance)
		_model_body = instance
		_setup_vehicle_lighting(instance)
		var combined_bounds := AABB()
		var has_bounds := false
		for mesh_node in instance.find_children("*", "MeshInstance3D", true, false):
			var mesh_instance := mesh_node as MeshInstance3D
			if mesh_instance == null or mesh_instance.mesh == null:
				continue
			var relative_transform := _model_root.global_transform.affine_inverse() * mesh_instance.global_transform
			var mesh_bounds: AABB = mesh_instance.get_aabb()
			for corner_index in range(8):
				var corner := relative_transform * mesh_bounds.get_endpoint(corner_index)
				if not has_bounds:
					combined_bounds = AABB(corner, Vector3.ZERO)
					has_bounds = true
				else:
					combined_bounds = combined_bounds.expand(corner)
		if has_bounds:
			_model_root.position.y = -get_static_ride_height() - combined_bounds.position.y + 0.015
			print("VEHICLE VISUAL ALIGN: %s bounds_min_y=%.3f target_min_y=%.3f model_offset_y=%.3f" % [instance.name, combined_bounds.position.y, -get_static_ride_height(), _model_root.position.y])
		else:
			_model_root.position.y = -0.05
			push_warning("Vehicle visual bounds unavailable; using fallback model offset.")
		print("GEVP: attached imported vehicle model: ", instance.name)

func _setup_vehicle_lighting(candidate: Node3D) -> void:
	_tail_lamp_materials.clear()
	_tail_lamp_shader_materials.clear()
	var red_meshes: Array[MeshInstance3D] = []
	var textured_lamp_meshes: Array[MeshInstance3D] = []
	# Match imported source materials, not FBX node names: Godot replaces ':' in
	# Honda node names with '_' during GLB import.
	for node in candidate.find_children("*", "MeshInstance3D", true, false):
		var lamp_mesh := node as MeshInstance3D
		if lamp_mesh == null or lamp_mesh.mesh == null:
			continue
		for surface_index in range(lamp_mesh.mesh.get_surface_count()):
			var source_material := lamp_mesh.mesh.surface_get_material(surface_index)
			if not (source_material is StandardMaterial3D):
				continue
			var material_name := (source_material as StandardMaterial3D).resource_name
			if material_name == "red_glass":
				if not red_meshes.has(lamp_mesh):
					red_meshes.append(lamp_mesh)
			elif material_name == "Light_R" or material_name == "Rl1Mtl":
				if not textured_lamp_meshes.has(lamp_mesh):
					textured_lamp_meshes.append(lamp_mesh)

	for lamp_mesh in red_meshes:
		for surface_index in range(lamp_mesh.mesh.get_surface_count()):
			var source_material := lamp_mesh.mesh.surface_get_material(surface_index) as StandardMaterial3D
			if source_material == null or source_material.resource_name != "red_glass":
				continue
			var brake_material := source_material.duplicate() as StandardMaterial3D
			brake_material.emission_enabled = true
			brake_material.emission = Color(1.0, 0.008, 0.002, 1.0)
			brake_material.emission_energy_multiplier = 0.32 if running_lights_on else 0.0
			lamp_mesh.set_surface_override_material(surface_index, brake_material)
			_tail_lamp_materials.append(brake_material)
			print("Rear lamp surface: %s / %d / %s (red brake lens)." % [lamp_mesh.name, surface_index, source_material.resource_name])

	for lamp_mesh in textured_lamp_meshes:
		for surface_index in range(lamp_mesh.mesh.get_surface_count()):
			var source_material := lamp_mesh.mesh.surface_get_material(surface_index) as StandardMaterial3D
			if source_material == null or not ["Light_R", "Rl1Mtl"].has(source_material.resource_name):
				continue
			if source_material.albedo_texture == null:
				push_warning("Rear lamp material %s has no albedo texture." % source_material.resource_name)
				continue
			var cull_mode := "cull_disabled" if source_material.cull_mode == BaseMaterial3D.CULL_DISABLED else "cull_back"
			var shader := Shader.new()
			shader.code = """
shader_type spatial;
render_mode depth_draw_opaque, %s;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec4 base_color : source_color = vec4(1.0);
uniform float roughness_value = 0.5;
uniform float metallic_value = 0.0;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;
uniform bool has_normal_tex = false;
uniform float normal_scale = 1.0;
uniform sampler2D emission_tex : source_color, filter_linear_mipmap;
uniform bool has_emission_tex = false;
uniform vec4 emission_color : source_color = vec4(1.0);
uniform float source_emission_energy = 0.0;
uniform float running_level = 0.32;
uniform float brake_level = 0.0;
uniform float reverse_level = 0.0;
void fragment() {
	vec4 texel = texture(albedo_tex, UV) * base_color;
	ALBEDO = texel.rgb;
	ROUGHNESS = roughness_value;
	METALLIC = metallic_value;
	if (has_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	float red_mask = step(texel.g * 1.35, texel.r) * step(texel.b * 1.35, texel.r) * step(0.16, texel.r);
	float white_mask = step(0.52, min(texel.r, min(texel.g, texel.b))) *
		(1.0 - step(0.22, abs(texel.r - texel.g))) *
		(1.0 - step(0.22, abs(texel.g - texel.b)));
	vec3 original_emission = vec3(0.0);
	if (has_emission_tex) {
		original_emission = texture(emission_tex, UV).rgb * emission_color.rgb * source_emission_energy;
	} else {
		original_emission = emission_color.rgb * source_emission_energy;
	}
	EMISSION = original_emission +
		texel.rgb * red_mask * (running_level + brake_level) +
		vec3(0.82, 0.90, 1.0) * white_mask * reverse_level;
}
""" % cull_mode
			var shader_material := ShaderMaterial.new()
			shader_material.shader = shader
			shader_material.set_shader_parameter("albedo_tex", source_material.albedo_texture)
			shader_material.set_shader_parameter("base_color", source_material.albedo_color)
			shader_material.set_shader_parameter("roughness_value", source_material.roughness)
			shader_material.set_shader_parameter("metallic_value", source_material.metallic)
			shader_material.set_shader_parameter("has_normal_tex", source_material.normal_enabled and source_material.normal_texture != null)
			if source_material.normal_texture != null:
				shader_material.set_shader_parameter("normal_tex", source_material.normal_texture)
			shader_material.set_shader_parameter("normal_scale", source_material.normal_scale)
			shader_material.set_shader_parameter("has_emission_tex", source_material.emission_enabled and source_material.emission_texture != null)
			if source_material.emission_texture != null:
				shader_material.set_shader_parameter("emission_tex", source_material.emission_texture)
			shader_material.set_shader_parameter("emission_color", source_material.emission)
			shader_material.set_shader_parameter("source_emission_energy", source_material.emission_energy_multiplier if source_material.emission_enabled else 0.0)
			shader_material.set_shader_parameter("running_level", 0.32 if running_lights_on else 0.0)
			shader_material.set_shader_parameter("brake_level", 0.0)
			shader_material.set_shader_parameter("reverse_level", 0.0)
			lamp_mesh.set_surface_override_material(surface_index, shader_material)
			_tail_lamp_shader_materials.append(shader_material)
			print("Rear lamp surface: %s / %d / %s (UV-masked red/clear sections)." % [lamp_mesh.name, surface_index, source_material.resource_name])

	if _tail_lamp_materials.is_empty() and _tail_lamp_shader_materials.is_empty():
		push_warning("No original rear lamp materials found for imported vehicle.")
	_apply_lighting_state(false, false)
	print("In-lamp lighting ready: %d red surface(s), %d textured lamp surface(s)." % [_tail_lamp_materials.size(), _tail_lamp_shader_materials.size()])

func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "FollowCamera"
	_camera.position = Vector3(0.0, 3.0, 7.0)
	_camera.rotation_degrees = Vector3(-18.0, 0.0, 0.0)
	_camera.fov = 60.0
	_camera.far = 6500.0
	_camera.current = true
	add_child(_camera)

	# Godot uses the active Camera3D as the default 3D audio listener.

func _physics_process(delta: float) -> void:
	var all_suspension_seeded := true
	for seeded in _suspension_seeded_wheels:
		if not seeded:
			all_suspension_seeded = false
			break
	if not all_suspension_seeded:
		_seed_initial_suspension_state()
	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	var handbrake := 0.0
	var reverse_strength := 0.0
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
		reverse_strength = maxf(Input.get_action_strength("reverse"), float(touch_actions.get("reverse", 0.0)))
	steering_input = clampf(steer, -1.0, 1.0)
	var signed_forward_speed := linear_velocity.dot(-global_basis.z)
	# Holding reverse first brakes a car that is still moving forward. Reverse
	# engages only below walking speed, avoiding an abrupt drivetrain direction swap.
	_reverse_requested = not ai_controlled and reverse_strength > 0.05 and signed_forward_speed <= 1.2
	if reverse_strength > 0.05:
		if signed_forward_speed > 1.2:
			throttle = 0.0
			brake = maxf(brake, reverse_strength)
		else:
			throttle = reverse_strength
	var forward_speed_kmh := absf(signed_forward_speed) * 3.6
	throttle_input = clampf(throttle, 0.0, 1.0) * _calculate_speed_limiter(forward_speed_kmh)
	brake_input = clampf(brake, 0.0, 1.0)
	handbrake_input = clampf(handbrake, 0.0, 1.0)
	_update_lighting_for_drive_state(brake_input, throttle_input, forward_speed_kmh)
	super._physics_process(delta)

func _setup_engine_audio() -> void:
	# Use a steady idle recording as the continuous loop. The previous full-length
	# recordings contained several throttle blips, so looping them made a parked
	# vehicle periodically sound as if it was hitting the rev limiter.
	var engine_path := "res://audio/engines/honda_crz_idle_loop.wav" if vehicle_profile == VehicleProfile.HONDA_CRZ else "res://audio/engines/subaru_levorg_idle_loop.wav"
	if not ResourceLoader.exists(engine_path):
		push_warning("Vehicle-specific idle engine loop is missing: " + engine_path)
		return
	var engine_stream := load(engine_path) as AudioStreamWAV
	if engine_stream == null:
		push_warning("Vehicle-specific idle engine loop could not be loaded: " + engine_path)
		return
	engine_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	engine_stream.loop_begin = 0
	engine_stream.loop_end = 0
	_engine_audio_restart_wait = 0.0

	# Explicitly unmute the master output on mobile. Android devices may restore
	# an app audio session with its master bus muted after background/resume.
	var master_bus_index := AudioServer.get_bus_index("Master")
	if master_bus_index >= 0:
		AudioServer.set_bus_mute(master_bus_index, false)
		AudioServer.set_bus_volume_db(master_bus_index, 0.0)

	# Generated idle loops target about -14.9 dBFS RMS with peaks capped
	# below -0.9 dBFS. Give the player enough phone-speaker headroom while
	# keeping positional AI engines slightly quieter.
	_engine_audio_base_volume_db = 0.0 if not ai_controlled else -4.0
	if ai_controlled:
		# Rivals retain positional audio so their engines can be located on track.
		_engine_audio_player = AudioStreamPlayer3D.new()
		_engine_audio_player.name = "RecordedEngineAudio"
		_engine_audio_player.stream = engine_stream
		_engine_audio_player.bus = "Master"
		_engine_audio_player.volume_db = _engine_audio_base_volume_db
		_engine_audio_player.unit_size = 12.0
		_engine_audio_player.max_distance = 180.0
		_engine_audio_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(_engine_audio_player)
		_engine_audio_player.play()
	else:
		# The player's own engine must never disappear because of spatial
		# attenuation or camera/listener placement on mobile devices.
		_engine_audio_global_player = AudioStreamPlayer.new()
		_engine_audio_global_player.name = "RecordedEngineAudio"
		_engine_audio_global_player.stream = engine_stream
		_engine_audio_global_player.bus = "Master"
		_engine_audio_global_player.volume_db = _engine_audio_base_volume_db
		add_child(_engine_audio_global_player)
		_engine_audio_global_player.play()
	_engine_audio_smoothed_rpm = idle_rpm
	print("RECORDED IDLE ENGINE LOOP READY: %s (%s, %s, %.2fs, loop=%d)" % [
		name,
		"Honda CR-Z" if vehicle_profile == VehicleProfile.HONDA_CRZ else "Subaru Levorg",
		"spatial" if ai_controlled else "global player audio",
		engine_stream.get_length(),
		engine_stream.loop_mode
	])

func _get_engine_audio_target_rpm() -> float:
	# A stationary car with no driver input must remain at idle even if small
	# drivetrain/physics oscillations push the simulated motor RPM upward.
	# Preserve wheel-coupled RPM while rolling and allow deliberate stationary revs.
	if linear_velocity.length() * 3.6 < 1.0 and throttle_input <= 0.03:
		return idle_rpm
	return maxf(motor_rpm, idle_rpm)

func _process(delta: float) -> void:
	if not is_instance_valid(_engine_audio_player) and not is_instance_valid(_engine_audio_global_player):
		return
	# Smooth the physical motor RPM so pitch follows acceleration without jitter.
	_engine_audio_smoothed_rpm = lerpf(_engine_audio_smoothed_rpm, _get_engine_audio_target_rpm(), 1.0 - exp(-delta * 8.0))
	var rpm_factor := clampf((_engine_audio_smoothed_rpm - idle_rpm) / maxf(max_rpm - idle_rpm, 1.0), 0.0, 1.0)
	var engine_pitch := lerpf(0.95, 1.55, rpm_factor)

	# Engine load adds a modest volume rise; it does not alter the loop position.
	var load_gain_db := 2.5 * clampf(throttle_amount, 0.0, 1.0)
	var redline_active := motor_is_redline and throttle_input > 0.15
	if redline_active:
		# The limiter pulse is deliberately gated by the real drivetrain redline
		# flag. It can never pulse while idling or merely because the sample loops.
		_redline_pulse_phase = fmod(_redline_pulse_phase + delta * 12.0, 1.0)
		if _redline_pulse_phase >= 0.55:
			load_gain_db -= 18.0
	else:
		_redline_pulse_phase = 0.0
	var engine_volume := _engine_audio_base_volume_db + load_gain_db
	var engine_is_playing := false
	if is_instance_valid(_engine_audio_player):
		engine_is_playing = _engine_audio_player.is_playing()
		_engine_audio_player.pitch_scale = engine_pitch
		_engine_audio_player.volume_db = engine_volume
	if is_instance_valid(_engine_audio_global_player):
		engine_is_playing = _engine_audio_global_player.is_playing()
		_engine_audio_global_player.pitch_scale = engine_pitch
		_engine_audio_global_player.volume_db = engine_volume

	# Do not call play() every frame when the mobile audio backend briefly
	# reports a stopped stream: that can retrigger the first waveform transient
	# repeatedly and sound like clicks. Recover only after a sustained stop.
	if engine_is_playing:
		_engine_audio_restart_wait = 0.0
	else:
		_engine_audio_restart_wait += delta
		if _engine_audio_restart_wait >= 1.0:
			if is_instance_valid(_engine_audio_player):
				_engine_audio_player.play()
			elif is_instance_valid(_engine_audio_global_player):
				_engine_audio_global_player.play()
			push_warning("Engine audio playback stopped unexpectedly; restarting once after 1 second.")
			_engine_audio_restart_wait = 0.0

func _update_lighting_for_drive_state(braking_input: float, throttle: float, _signed_speed_kmh: float) -> void:
	# Negative drive input remains the playable reverse gear. It must never
	# illuminate the white reverse-lamp sections of the imported rear lights.
	reverse_gear_engaged = false
	_apply_lighting_state(braking_input > 0.05, false)

func set_running_lights_enabled(enabled: bool) -> void:
	running_lights_on = enabled
	_apply_lighting_state(brake_lights_active, reverse_lights_active)

func _apply_lighting_state(brake_pressed: bool, reverse_selected: bool) -> void:
	brake_lights_active = brake_pressed
	reverse_lights_active = false
	var red_emission := 12.0 if brake_pressed else (0.32 if running_lights_on else 0.0)
	for material in _tail_lamp_materials:
		if is_instance_valid(material):
			material.emission_energy_multiplier = red_emission
	for material in _tail_lamp_shader_materials:
		if is_instance_valid(material):
			material.set_shader_parameter("running_level", 0.32 if running_lights_on else 0.0)
			material.set_shader_parameter("brake_level", 12.0 if brake_pressed else 0.0)
			material.set_shader_parameter("reverse_level", 0.0)

func get_static_ride_height() -> float:
	return front_tire_radius + (front_spring_length * front_resting_ratio)

func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6
