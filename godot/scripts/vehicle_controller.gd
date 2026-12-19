extends RigidBody3D
class_name VehicleController

enum VehicleProfile { SUBARU_LEVORG, HONDA_CRZ }

var vehicle_profile: VehicleProfile = VehicleProfile.SUBARU_LEVORG
var _profile_configured := false
const SUBARU_CVT_MIN_RATIO := 0.570
const SUBARU_CVT_MAX_RATIO := 3.581
const SUBARU_FINAL_DRIVE := 3.900
const SUBARU_TIRE_RADIUS := 0.325
const HONDA_CVT_MIN_RATIO := 0.421
const HONDA_CVT_MAX_RATIO := 2.526
const HONDA_FINAL_DRIVE := 5.274
const HONDA_TIRE_RADIUS := 0.300
const DRIVETRAIN_EFFICIENCY := 0.86

@export var brake_force := 15000.0
@export var max_steer_angle := 0.48
@export var high_speed_steer_angle := 0.19
@export var steering_speed_reference_kmh := 130.0
@export var steering_response := 2.8
@export var suspension_rest_length := 0.20
@export_range(0.45, 0.65, 0.01) var front_weight_distribution := 0.56
@export var target_static_compression := 0.13
@export_range(0.5, 1.2, 0.05) var suspension_damping_ratio := 0.85
@export var anti_roll_stiffness := 6000.0
@export var tire_grip := 7.5
@export var tire_friction_coefficient := 1.15
@export var handbrake_friction_coefficient := 0.72
@export var handbrake_grip := 2.2
@export var max_speed_kmh := 190.0
@export var vehicle_model_scene: PackedScene
@export var model_yaw_offset := 0.0
@export var enable_camera := true
var ai_controlled := false
var ai_steer := 0.0
var ai_throttle := 0.0
var ai_brake := 0.0
var ai_handbrake := false
var touch_actions: Dictionary = {}

const WHEEL_X := 0.79
const WHEEL_Z_FRONT := -1.38
const WHEEL_Z_REAR := 1.38
const RAY_LENGTH := 1.25

var _steer_angle := 0.0
var _wheel_nodes: Array[Node3D] = []
var _wheel_anchors: Array[Vector3] = []
var _camera: Camera3D
var _rear_smoke: Array[CPUParticles3D] = []
var _engine_audio: AudioStreamPlayer3D
var _skid_audio: AudioStreamPlayer3D
var _model_root: Node3D
var _model_body: Node3D
var _model_wheels: Array[Node3D] = []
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
		mass = 1170.0
		front_weight_distribution = 0.60
		max_speed_kmh = 190.0
	else:
		mass = 1550.0
		front_weight_distribution = 0.56
		max_speed_kmh = 190.0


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
	build_visual_rig()
	_build_audio()

func build_visual_rig() -> void:
	if get_node_or_null("ChassisCollision") == null:
		_build_chassis()
	if _wheel_nodes.is_empty():
		_build_wheels()
	if enable_camera and not is_instance_valid(_camera):
		_build_camera()
	_attach_vehicle_model()

func _get_player_steer_input() -> float:
	return maxf(Input.get_action_strength("steer_left"), float(touch_actions.get("steer_left", 0.0))) - maxf(Input.get_action_strength("steer_right"), float(touch_actions.get("steer_right", 0.0)))

func _physics_process(delta: float) -> void:
	var speed_kmh := linear_velocity.length() * 3.6
	var space := get_world_3d().direct_space_state
	var wheel_hits: Array[Dictionary] = []
	var wheel_distances: Array[float] = []
	var wheel_contact_flags: Array[bool] = []
	var wheel_compressions: Array[float] = []
	var contact_count := 0

	# Probe all four wheels first. Steering and tire forces are gated by the
	# complete contact state, so a single remaining contact patch cannot steer
	# or spin the chassis while the vehicle is airborne.
	for anchor in _wheel_anchors:
		var wheel_world := global_transform * anchor
		var ray_start := wheel_world + global_transform.basis.y * 0.57
		var ray_end := wheel_world - global_transform.basis.y * RAY_LENGTH
		var query := PhysicsRayQueryParameters3D.create(ray_start, ray_end)
		query.exclude = [get_rid()]
		query.collision_mask = 1
		var hit := space.intersect_ray(query)
		var distance := INF
		var in_contact := false
		var compression := 0.0
		if not hit.is_empty():
			# The ray measures from the wheel hub to the road. Remove tire radius
			# first so suspension_rest_length represents suspension travel,
			# not the full hub-to-ground distance.
			distance = _get_suspension_travel_distance(wheel_world.distance_to(hit.position))
			in_contact = _is_wheel_in_contact(distance)
			if in_contact:
				contact_count += 1
				compression = clampf(suspension_rest_length - distance, 0.0, 0.18)
		wheel_hits.append(hit)
		wheel_distances.append(distance)
		wheel_contact_flags.append(in_contact)
		wheel_compressions.append(compression)

	var tire_forces_enabled := _can_apply_tire_forces(contact_count)
	var drive_forces_enabled := _can_apply_drive_forces(wheel_contact_flags)
	var steer_input := ai_steer if ai_controlled else _get_player_steer_input()
	var speed_steer_ratio := clampf(speed_kmh / maxf(steering_speed_reference_kmh, 1.0), 0.0, 1.0)
	var speed_steer_limit := lerpf(max_steer_angle, high_speed_steer_angle, speed_steer_ratio)
	var steering_target := steer_input * speed_steer_limit if tire_forces_enabled else 0.0
	_steer_angle = move_toward(_steer_angle, steering_target, steering_response * delta)

	var throttle := ai_throttle if ai_controlled else maxf(Input.get_action_strength("accelerate"), float(touch_actions.get("accelerate", 0.0))) - maxf(Input.get_action_strength("reverse"), float(touch_actions.get("reverse", 0.0)))
	var braking_input := ai_brake if ai_controlled else maxf(Input.get_action_strength("brake"), float(touch_actions.get("brake", 0.0)))
	var handbrake := ai_handbrake if ai_controlled else (Input.is_action_pressed("handbrake") or float(touch_actions.get("handbrake", 0.0)) > 0.5)
	var signed_speed_kmh := linear_velocity.dot(-global_transform.basis.z) * 3.6
	_update_lighting_for_drive_state(braking_input, throttle, signed_speed_kmh)
	var is_skidding := false
	var drive_throttle := throttle if drive_forces_enabled else 0.0
	if speed_kmh >= max_speed_kmh and drive_throttle > 0.0:
		drive_throttle = 0.0
	var total_drive_force := _calculate_cvt_drive_force(drive_throttle, speed_kmh)

	# Anti-roll bars transfer load between the left and right wheel springs
	# on each axle. They act only when both wheels on that axle are grounded.
	var anti_roll_adjustments := [0.0, 0.0, 0.0, 0.0]
	for axle_start in [0, 2]:
		if wheel_contact_flags[axle_start] and wheel_contact_flags[axle_start + 1]:
			var roll_adjustment := _calculate_anti_roll_adjustment(wheel_compressions[axle_start], wheel_compressions[axle_start + 1])
			anti_roll_adjustments[axle_start] = roll_adjustment.x
			anti_roll_adjustments[axle_start + 1] = roll_adjustment.y

	for i in range(_wheel_anchors.size()):
		var wheel_world := global_transform * _wheel_anchors[i]
		var wheel_node := _wheel_nodes[i]
		var hit: Dictionary = wheel_hits[i]
		if not wheel_contact_flags[i]:
			wheel_node.visible = false
			if _model_wheels.size() == 4:
				_model_wheels[i].visible = false
			if i >= 2 and _rear_smoke.size() == 2:
				_rear_smoke[i - 2].emitting = false
			continue

		wheel_node.visible = true
		if _model_wheels.size() == 4:
			_model_wheels[i].visible = true
		var hit_position: Vector3 = hit.position
		var point_offset := hit_position - global_position
		var point_velocity := linear_velocity + angular_velocity.cross(point_offset)
		var spring_velocity := point_velocity.dot(global_transform.basis.y)
		var spring := _calculate_suspension_force(wheel_distances[i], spring_velocity, i)
		spring = maxf(0.0, spring + anti_roll_adjustments[i])
		var surface_normal: Vector3 = hit.normal.normalized()
		if surface_normal.dot(global_transform.basis.y) < 0.35:
			surface_normal = global_transform.basis.y
		apply_force(surface_normal * spring, point_offset)

		# Do not apply steering, propulsion, braking or lateral tire forces if
		# fewer than three wheels have contact. Suspension remains active.
		if not tire_forces_enabled and not drive_forces_enabled:
			wheel_node.global_position = hit_position + global_transform.basis.y * _get_tire_radius()
			if _model_wheels.size() == 4:
				_model_wheels[i].global_position = wheel_node.global_position
				_model_wheels[i].global_rotation = wheel_node.global_rotation
			if i >= 2 and _rear_smoke.size() == 2:
				_rear_smoke[i - 2].emitting = false
			continue

		var wheel_basis := global_transform.basis
		if i < 2:
			wheel_basis = wheel_basis * Basis(Vector3.UP, _steer_angle)
		var wheel_forward := -wheel_basis.z.normalized()
		var wheel_right := wheel_basis.x.normalized()
		var lateral_speed := point_velocity.dot(wheel_right)
		var longitudinal_speed := point_velocity.dot(wheel_forward)
		var grip := handbrake_grip if handbrake and i >= 2 else tire_grip
		if i >= 2 and absf(lateral_speed) > 2.3 and speed_kmh > 18.0:
			is_skidding = true
		var lateral_force := -lateral_speed * mass * grip * 0.25 if tire_forces_enabled else 0.0
		var longitudinal_force := total_drive_force * _get_driven_wheel_share(i)
		if braking_input > 0.0 or (absf(throttle) < 0.05 and absf(longitudinal_speed) > 0.4):
			var brake := brake_force * maxf(braking_input, 0.18)
			longitudinal_force -= signf(longitudinal_speed) * minf(brake, absf(longitudinal_speed) * mass * 2.0) * (1.0 if braking_input > 0.0 else 0.35)
		if handbrake and i >= 2:
			longitudinal_force -= signf(longitudinal_speed) * minf(brake_force * 0.8, absf(longitudinal_speed) * mass * 2.0)
		var friction_limit := spring * (handbrake_friction_coefficient if handbrake and i >= 2 else tire_friction_coefficient)
		var requested_force := Vector2(lateral_force, longitudinal_force)
		if requested_force.length() > friction_limit:
			requested_force = requested_force.normalized() * friction_limit
		var tire_force := wheel_right * requested_force.x + wheel_forward * requested_force.y
		apply_force(tire_force, point_offset)
		wheel_node.global_position = hit_position + global_transform.basis.y * 0.34
		wheel_node.rotation.y = _steer_angle if i < 2 else 0.0
		if _model_wheels.size() == 4:
			_model_wheels[i].global_position = wheel_node.global_position
			_model_wheels[i].global_rotation = wheel_node.global_rotation
		if i >= 2 and _rear_smoke.size() == 2:
			var smoke := _rear_smoke[i - 2]
			smoke.global_position = wheel_node.global_position
			var sliding := absf(lateral_speed) > 1.8 and speed_kmh > 12.0
			smoke.emitting = handbrake and sliding
	_update_audio(speed_kmh, throttle if drive_forces_enabled else 0.0, is_skidding)


func _get_tire_radius() -> float:
	return HONDA_TIRE_RADIUS if vehicle_profile == VehicleProfile.HONDA_CRZ else SUBARU_TIRE_RADIUS


func _get_suspension_travel_distance(hub_to_road_distance: float) -> float:
	return maxf(0.0, hub_to_road_distance - _get_tire_radius())


func _get_driven_wheel_share(wheel_index: int) -> float:
	if vehicle_profile == VehicleProfile.HONDA_CRZ:
		return 0.5 if wheel_index < 2 else 0.0
	return 0.25


func _can_apply_drive_forces(contact_flags: Array[bool]) -> bool:
	var driven_contacts := 0
	for wheel_index in range(contact_flags.size()):
		if contact_flags[wheel_index] and _get_driven_wheel_share(wheel_index) > 0.0:
			driven_contacts += 1
	return driven_contacts >= 2


func _calculate_cvt_drive_force(throttle: float, speed_kmh: float) -> float:
	if absf(throttle) < 0.001:
		return 0.0
	var is_honda := vehicle_profile == VehicleProfile.HONDA_CRZ
	var final_drive := HONDA_FINAL_DRIVE if is_honda else SUBARU_FINAL_DRIVE
	var tire_radius := HONDA_TIRE_RADIUS if is_honda else SUBARU_TIRE_RADIUS
	var minimum_ratio := HONDA_CVT_MIN_RATIO if is_honda else SUBARU_CVT_MIN_RATIO
	var maximum_ratio := HONDA_CVT_MAX_RATIO if is_honda else SUBARU_CVT_MAX_RATIO
	var target_rpm := lerpf(1500.0, 6000.0 if is_honda else 5400.0, clampf(absf(throttle), 0.0, 1.0))
	var wheel_rpm := maxf(speed_kmh, 0.5) / 3.6 / (TAU * tire_radius) * 60.0
	var cvt_ratio := clampf(target_rpm / maxf(wheel_rpm * final_drive, 1.0), minimum_ratio, maximum_ratio)
	var engine_rpm := clampf(wheel_rpm * cvt_ratio * final_drive, 900.0, 6600.0 if is_honda else 5600.0)
	var engine_torque := _get_engine_torque(engine_rpm, is_honda)
	var maximum_power_kw := 99.0 if is_honda else 125.0
	var power_limited_torque := maximum_power_kw * 9550.0 / maxf(engine_rpm, 1.0)
	engine_torque = minf(engine_torque, power_limited_torque)
	var wheel_force := engine_torque * cvt_ratio * final_drive * DRIVETRAIN_EFFICIENCY / tire_radius
	return wheel_force * signf(throttle) * clampf(absf(throttle), 0.0, 1.0)


func _get_engine_torque(engine_rpm: float, is_honda: bool) -> float:
	if is_honda:
		# Japanese ZF2 CVT combined engine/IMA system output: 172 Nm
		# in the low-to-mid range. This already includes IMA contribution.
		if engine_rpm <= 3000.0:
			return 172.0
		return lerpf(172.0, 143.0, clampf((engine_rpm - 3000.0) / 3600.0, 0.0, 1.0))
	# VM4 1.6 DIT: 250 Nm plateau from 1,800 to 4,800 rpm.
	if engine_rpm < 1800.0:
		return lerpf(185.0, 250.0, clampf((engine_rpm - 900.0) / 900.0, 0.0, 1.0))
	if engine_rpm <= 4800.0:
		return 250.0
	return lerpf(250.0, 213.0, clampf((engine_rpm - 4800.0) / 800.0, 0.0, 1.0))


func _is_wheel_in_contact(distance: float) -> bool:
	return distance < suspension_rest_length


func _can_apply_tire_forces(contact_count: int) -> bool:
	return contact_count >= 3


func _calculate_anti_roll_adjustment(left_compression: float, right_compression: float) -> Vector2:
	# The more-compressed side receives extra upward chassis support; the
	# opposite side is unloaded. This resists body roll rather than amplifying it.
	var roll_force := (left_compression - right_compression) * anti_roll_stiffness
	return Vector2(roll_force, -roll_force)


func _get_wheel_sprung_mass(wheel_index: int) -> float:
	var axle_weight_fraction := front_weight_distribution if wheel_index < 2 else (1.0 - front_weight_distribution)
	return mass * axle_weight_fraction * 0.5


func _calculate_spring_rate(wheel_index: int) -> float:
	var target_compression := maxf(target_static_compression, 0.02)
	return (_get_wheel_sprung_mass(wheel_index) * 9.81) / target_compression


func _calculate_damper_coefficient(wheel_index: int) -> float:
	var sprung_mass := _get_wheel_sprung_mass(wheel_index)
	var spring_rate := _calculate_spring_rate(wheel_index)
	return 2.0 * suspension_damping_ratio * sqrt(spring_rate * sprung_mass)


func _calculate_suspension_force(distance: float, spring_velocity: float, wheel_index: int = 0) -> float:
	# A fully extended suspension cannot generate spring or damper force.
	if not _is_wheel_in_contact(distance):
		return 0.0
	var compression := clampf(suspension_rest_length - distance, 0.0, 0.18)
	if compression <= 0.0:
		return 0.0
	var spring_force := compression * _calculate_spring_rate(wheel_index)
	var damper_force := spring_velocity * _calculate_damper_coefficient(wheel_index)
	var maximum_force := _get_wheel_sprung_mass(wheel_index) * 9.81 * 3.0
	return clampf(spring_force - damper_force, 0.0, maximum_force)


func _build_chassis() -> void:
	# Collision-only chassis. Production visuals come exclusively from the
	# approved imported GLB; no hidden procedural body/cabin meshes are created.
	var collision := CollisionShape3D.new()
	collision.name = "ChassisCollision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.82, 0.62, 4.45)
	collision.shape = shape
	collision.position.y = 0.62
	add_child(collision)

func _build_wheels() -> void:
	_wheel_anchors = [
		Vector3(-WHEEL_X, -0.31, WHEEL_Z_FRONT),
		Vector3(WHEEL_X, -0.31, WHEEL_Z_FRONT),
		Vector3(-WHEEL_X, -0.31, WHEEL_Z_REAR),
		Vector3(WHEEL_X, -0.31, WHEEL_Z_REAR)
	]
	for i in range(_wheel_anchors.size()):
		var anchor: Vector3 = _wheel_anchors[i]
		# Invisible transform markers are used only to track the four physics
		# contact points; imported GLB wheels remain part of the source assembly.
		var wheel := Node3D.new()
		wheel.name = "WheelContact_%d" % i
		wheel.position = anchor
		add_child(wheel)
		_wheel_nodes.append(wheel)
		if i >= 2:
			var smoke := _make_skid_smoke()
			smoke.name = "RearSkidSmoke_%d" % (i - 2)
			smoke.position = anchor + Vector3(0.0, -0.02, 0.0)
			add_child(smoke)
			_rear_smoke.append(smoke)

func _build_camera() -> void:
	_camera = Camera3D.new()
	_camera.name = "FollowCamera"
	# Local +Z is behind the car (vehicle forward is -Z). Keep the camera facing -Z,
	# toward the bonnet and the road ahead; the previous 180-degree yaw looked away.
	# Roughly half the previous follow distance: make both approved cars much larger on screen.
	_camera.position = Vector3(0.0, 2.0, 3.65)
	_camera.rotation_degrees = Vector3(-22.5, 0.0, 0.0)
	_camera.current = true
	_camera.fov = 64.0
	# The canonical Nakhodka route is about 5.47 km; keep distant asphalt
	# inside the camera frustum instead of clipping it at the default 4 km.
	_camera.far = 6500.0
	add_child(_camera)


func _make_skid_smoke() -> CPUParticles3D:
	# Lightweight Kenney-inspired skid presentation, implemented natively for Godot Mobile.
	var particles := CPUParticles3D.new()
	particles.amount = 18
	particles.lifetime = 0.55
	particles.explosiveness = 0.0
	particles.emitting = false
	particles.local_coords = false
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.11
	particles.direction = Vector3(0.0, 1.0, 0.0)
	particles.spread = 34.0
	particles.initial_velocity_min = 0.25
	particles.initial_velocity_max = 0.85
	particles.gravity = Vector3(0.0, 0.65, 0.0)
	particles.scale_amount_min = 0.10
	particles.scale_amount_max = 0.22
	particles.color = Color(0.58, 0.60, 0.62, 0.38)
	var puff := SphereMesh.new()
	puff.radius = 0.12
	puff.height = 0.24
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.72, 0.74, 0.76, 0.42)
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.no_depth_test = false
	puff.material = material
	particles.mesh = puff
	return particles


func _build_audio() -> void:
	var engine_path := "res://audio/kenney/engine.ogg"
	if ResourceLoader.exists(engine_path):
		var engine_stream := load(engine_path) as AudioStreamOggVorbis
		if engine_stream != null:
			engine_stream.loop = true
			_engine_audio = AudioStreamPlayer3D.new()
			_engine_audio.name = "EngineAudio"
			_engine_audio.stream = engine_stream
			_engine_audio.volume_db = -9.0
			_engine_audio.max_distance = 90.0
			_engine_audio.unit_size = 8.0
			add_child(_engine_audio)
			_engine_audio.play()

	var skid_path := "res://audio/kenney/skid.ogg"
	if ResourceLoader.exists(skid_path):
		var skid_stream := load(skid_path) as AudioStreamOggVorbis
		if skid_stream != null:
			skid_stream.loop = true
			_skid_audio = AudioStreamPlayer3D.new()
			_skid_audio.name = "SkidAudio"
			_skid_audio.stream = skid_stream
			_skid_audio.volume_db = -12.0
			_skid_audio.max_distance = 55.0
			_skid_audio.unit_size = 6.0
			add_child(_skid_audio)

func _update_audio(speed_kmh: float, throttle: float, is_skidding: bool) -> void:
	if is_instance_valid(_engine_audio):
		var speed_ratio := clampf(speed_kmh / max_speed_kmh, 0.0, 1.0)
		_engine_audio.pitch_scale = 0.82 + speed_ratio * 0.78 + maxf(throttle, 0.0) * 0.12
	if is_instance_valid(_skid_audio):
		if is_skidding and not _skid_audio.playing:
			_skid_audio.play()
		elif not is_skidding and _skid_audio.playing:
			_skid_audio.stop()




func _update_lighting_for_drive_state(braking_input: float, throttle: float, _signed_speed_kmh: float) -> void:
	# Negative drive input remains the playable reverse gear. It must never
	# illuminate the white reverse-lamp sections of the imported rear lights.
	reverse_gear_engaged = throttle < -0.05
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

func _attach_vehicle_model() -> void:
	if vehicle_model_scene == null or is_instance_valid(_model_root):
		return
	var instance := vehicle_model_scene.instantiate()
	if not (instance is Node3D):
		push_warning("Vehicle model scene root must inherit Node3D; keeping procedural fallback.")
		instance.queue_free()
		return
	_model_root = Node3D.new()
	_model_root.name = "VehicleModel"
	_model_root.rotation.y = model_yaw_offset
	add_child(_model_root)
	var candidate := instance as Node3D
	_model_root.add_child(candidate)
	_setup_vehicle_lighting(candidate)

	var body := candidate.find_child("body", true, false) as Node3D
	var required_wheels := ["wheel-front-left", "wheel-front-right", "wheel-back-left", "wheel-back-right"]
	var found_wheels: Array[Node3D] = []
	for wheel_name in required_wheels:
		var wheel := candidate.find_child(wheel_name, true, false) as Node3D
		if wheel != null:
			found_wheels.append(wheel)

	# Approved production GLBs are complete static vehicle assemblies. Their
	# wheel meshes are merged into the source geometry, unlike the old procedural
	# models which expose four animated wheel pivots. Accept the whole imported
	# scene as the visual body; physics wheels, suspension, collision and controls
	# remain owned by this controller and are deliberately unchanged.
	var has_animated_wheel_rig := body != null and found_wheels.size() == 4
	if has_animated_wheel_rig:
		_model_body = body
		_model_wheels = found_wheels
	else:
		var imported_meshes := candidate.find_children("*", "MeshInstance3D", true, false)
		if imported_meshes.is_empty():
			push_warning("Vehicle model contains no MeshInstance3D nodes; keeping procedural fallback.")
			_model_root.queue_free()
			_model_root = null
			return
		_model_body = candidate
		_model_wheels.clear()
		print("Attached complete imported GLB vehicle assembly; source wheels are static.")

	# Contact markers are not renderable; all vehicle appearance is provided
	# by the approved imported GLB.
	for wheel in _wheel_nodes:
		wheel.visible = false
	if has_animated_wheel_rig:
		print("Attached custom vehicle model using body + four-wheel naming contract.")
