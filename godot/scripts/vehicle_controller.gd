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
var _engine_audio_layer_players: Array[Node] = []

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
	for player in _engine_audio_layer_players:
		if is_instance_valid(player):
			player.call("stop")
			player.set("stream", null)
	_engine_audio_layer_players.clear()
	_engine_audio_player = null
	_engine_audio_global_player = null

func _exit_tree() -> void:
	_release_engine_audio()

func _setup_engine_audio() -> void:
	var engine_paths: Array[String] = [
		"res://audio/engines/library/shared/idle.ogg",
		"res://audio/engines/library/shared/cruise.ogg",
		"res://audio/engines/library/shared/high_revs.ogg"
	]
	if vehicle_profile == VehicleProfile.SUBARU_LEVORG:
		engine_paths.append("res://audio/engines/library/subaru/turbo.ogg")
	_engine_audio_base_volume_db = -6.0 if ai_controlled else -3.0
	for engine_path in engine_paths:
		if not ResourceLoader.exists(engine_path):
			push_error("Required engine audio layer is missing: " + engine_path)
			_release_engine_audio()
			return
		var loaded_stream := load(engine_path)
		if not (loaded_stream is AudioStreamOggVorbis):
			push_error("Engine audio layer is not OGG Vorbis: " + engine_path)
			_release_engine_audio()
			return
		var stream := (loaded_stream as AudioStreamOggVorbis).duplicate() as AudioStreamOggVorbis
		if stream == null or stream.get_length() < 1.0:
			push_error("Engine audio layer is empty or too short: " + engine_path)
			_release_engine_audio()
			return
		stream.resource_name = engine_path.get_file()
		stream.loop = true
		stream.loop_offset = 0.0
		var player: Node
		if ai_controlled:
			var positional := AudioStreamPlayer3D.new()
			positional.position = Vector3(0.0, 0.45, -0.65)
			positional.unit_size = 12.0
			positional.max_distance = 80.0
			positional.max_db = 0.0
			positional.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			positional.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
			player = positional
		else:
			player = AudioStreamPlayer.new()
		player.name = "RecordedEngineAudio_" + engine_path.get_file().get_basename()
		player.set("stream", stream)
		player.set("bus", "Master")
		player.set("volume_db", -80.0)
		player.set("max_polyphony", 1)
		add_child(player)
		player.call("play")
		_engine_audio_layer_players.append(player)
	_engine_audio_player = _engine_audio_layer_players[0] as AudioStreamPlayer3D if ai_controlled else null
	_engine_audio_global_player = _engine_audio_layer_players[0] as AudioStreamPlayer if not ai_controlled else null
	_engine_audio_smoothed_rpm = idle_rpm
	print("ENGINE AUDIO LAYERS READY: %s (%d layers)" % [name, _engine_audio_layer_players.size()])

func _get_engine_audio_target_rpm() -> float:
	if linear_velocity.length() * 3.6 < 1.0 and throttle_input <= 0.03:
		return idle_rpm
	return maxf(motor_rpm, idle_rpm)

func _process(delta: float) -> void:
	if _engine_audio_layer_players.is_empty():
		return
	_engine_audio_smoothed_rpm = lerpf(_engine_audio_smoothed_rpm, _get_engine_audio_target_rpm(), 1.0 - exp(-delta * 8.0))
	var rpm_factor := clampf((_engine_audio_smoothed_rpm - idle_rpm) / maxf(max_rpm - idle_rpm, 1.0), 0.0, 1.0)
	var load := clampf(throttle_input, 0.0, 1.0)
	var weights: Array[float] = [
		clampf(1.0 - rpm_factor * 2.2, 0.0, 1.0),
		clampf(1.0 - absf(rpm_factor - 0.43) * 2.4, 0.0, 1.0),
		clampf((rpm_factor - 0.48) * 2.2, 0.0, 1.0)
	]
	if vehicle_profile == VehicleProfile.SUBARU_LEVORG:
		weights.append(clampf((rpm_factor * 0.65 + load * 0.85 - 0.45) * 1.8, 0.0, 1.0))
	for index in range(_engine_audio_layer_players.size()):
		var player: Node = _engine_audio_layer_players[index]
		var weight: float = weights[index]
		var layer_volume := _engine_audio_base_volume_db + 20.0 * log(maxf(weight, 0.0001)) / log(10.0)
		player.set("volume_db", maxf(layer_volume, -80.0))
		player.set("pitch_scale", lerpf(0.94, 1.18, rpm_factor))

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
