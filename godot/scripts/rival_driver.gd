extends Node
class_name RivalDriver
## Offline waypoint driver that follows the canonical route centerline.

var vehicle: VehicleController
var route: PackedVector3Array = PackedVector3Array()
var cumulative_distance := PackedFloat32Array()
var progress_distance := 0.0
var lane_offset := 0.0
var cruise_speed_kmh := 58.0
var minimum_lookahead_distance := 8.0
var maximum_lookahead_distance := 16.0

func setup(target_vehicle: VehicleController, route_points: PackedVector3Array) -> void:
	vehicle = target_vehicle
	route = route_points
	progress_distance = 0.0
	cumulative_distance = PackedFloat32Array()
	cumulative_distance.resize(route.size())
	if route.is_empty():
		return
	cumulative_distance[0] = 0.0
	for i in range(1, route.size()):
		# Match main.gd route distances exactly: progress is measured in the XZ map plane.
		# 3D distance incorrectly includes elevation and shifts AI targets on steep grades.
		var previous_xz := Vector2(route[i - 1].x, route[i - 1].z)
		var current_xz := Vector2(route[i].x, route[i].z)
		cumulative_distance[i] = cumulative_distance[i - 1] + previous_xz.distance_to(current_xz)

	# The race grid is deliberately placed at a safe point partway along the
	# canonical route. Start AI progress at the vehicle's actual projected
	# position instead of zero, otherwise it targets the beginning of the road
	# and cannot follow the course from the selected grid.
	var car_position := vehicle.global_position
	var best_distance_squared := INF
	var projected_progress := 0.0
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var segment := b - a
		var horizontal_length_squared := segment.x * segment.x + segment.z * segment.z
		if horizontal_length_squared < 0.0001:
			continue
		var t := clampf(((car_position.x - a.x) * segment.x + (car_position.z - a.z) * segment.z) / horizontal_length_squared, 0.0, 1.0)
		var projected := a.lerp(b, t)
		var dx := car_position.x - projected.x
		var dz := car_position.z - projected.z
		var distance_squared := dx * dx + dz * dz
		if distance_squared < best_distance_squared:
			best_distance_squared = distance_squared
			projected_progress = lerpf(cumulative_distance[i], cumulative_distance[i + 1], t)
	progress_distance = projected_progress
	print("RIVAL AI INITIAL PROJECTION: progress=%.1fm lateral_error=%.2fm" % [progress_distance, sqrt(best_distance_squared)])

func _physics_process(delta: float) -> void:
	if not is_instance_valid(vehicle) or route.size() < 3:
		return

	# Project onto nearby forward route segments. Limit progress advance per tick
	# so a crossing road or hairpin cannot make the AI jump to another branch.
	var speed_mps := vehicle.linear_velocity.length()
	var max_advance := maxf(5.0, speed_mps * maxf(delta, 0.016) * 2.5 + 3.0)
	var search_start := maxf(progress_distance - 4.0, 0.0)
	var search_end := minf(progress_distance + max_advance, cumulative_distance[route.size() - 1])
	var best_distance_squared := INF
	var best_route_distance := progress_distance
	var car_position := vehicle.global_position

	for i in range(route.size() - 1):
		var segment_start_distance := cumulative_distance[i]
		var segment_end_distance := cumulative_distance[i + 1]
		if segment_end_distance < search_start or segment_start_distance > search_end:
			continue
		var a := route[i]
		var b := route[i + 1]
		var segment := b - a
		var segment_length_squared := segment.x * segment.x + segment.z * segment.z
		if segment_length_squared < 0.0001:
			continue
		var t := ((car_position.x - a.x) * segment.x + (car_position.z - a.z) * segment.z) / segment_length_squared
		var segment_length := sqrt(segment_length_squared)
		var min_t := clampf((search_start - segment_start_distance) / maxf(segment_length, 0.001), 0.0, 1.0)
		var max_t := clampf((search_end - segment_start_distance) / maxf(segment_length, 0.001), 0.0, 1.0)
		t = clampf(t, min_t, max_t)
		var projected := a.lerp(b, t)
		var dx := car_position.x - projected.x
		var dz := car_position.z - projected.z
		var distance_squared := dx * dx + dz * dz
		if distance_squared < best_distance_squared:
			best_distance_squared = distance_squared
			best_route_distance = lerpf(segment_start_distance, segment_end_distance, t)

	progress_distance = maxf(progress_distance, best_route_distance)
	var total_distance := cumulative_distance[route.size() - 1]
	var lookahead_distance := clampf(minimum_lookahead_distance + speed_mps * 0.45, minimum_lookahead_distance, maximum_lookahead_distance)
	var target_distance := minf(progress_distance + lookahead_distance, total_distance)
	var target := _sample_route(target_distance)
	var tangent := _route_tangent(target_distance)
	if tangent.length_squared() < 0.0001:
		tangent = -vehicle.global_basis.z
	tangent = tangent.normalized()
	var side := Vector3(-tangent.z, 0.0, tangent.x)
	target += side * lane_offset

	var local_target := vehicle.global_transform.affine_inverse() * target
	var forward_distance := maxf(absf(local_target.z), 2.0)
	# Local +X is to the vehicle's right; positive steering turns left.
	# Invert the target offset so the AI steers toward, not away from, the route.
	vehicle.ai_steer = clampf(-local_target.x / forward_distance * 1.35, -1.0, 1.0)

	var previous_tangent := _route_tangent(maxf(target_distance - 5.0, 0.0))
	var next_tangent := _route_tangent(minf(target_distance + 5.0, total_distance))
	var turn_angle := 0.0
	if previous_tangent.length_squared() > 0.0001 and next_tangent.length_squared() > 0.0001:
		turn_angle = acos(clampf(previous_tangent.normalized().dot(next_tangent.normalized()), -1.0, 1.0))
	var target_speed := lerpf(cruise_speed_kmh, 32.0, clampf(turn_angle / 0.65, 0.0, 1.0))
	var speed_kmh := speed_mps * 3.6
	vehicle.ai_brake = clampf((speed_kmh - target_speed) / 24.0, 0.0, 0.9)
	vehicle.ai_throttle = 0.9 if speed_kmh < target_speed - 4.0 else 0.3
	if progress_distance >= total_distance - 5.0:
		vehicle.ai_throttle = 0.0
		vehicle.ai_brake = 0.5

func _sample_route(distance: float) -> Vector3:
	for i in range(route.size() - 1):
		if distance <= cumulative_distance[i + 1]:
			var segment_length := cumulative_distance[i + 1] - cumulative_distance[i]
			var t := (distance - cumulative_distance[i]) / maxf(segment_length, 0.001)
			return route[i].lerp(route[i + 1], clampf(t, 0.0, 1.0))
	return route[route.size() - 1]

func _route_tangent(distance: float) -> Vector3:
	var before := _sample_route(maxf(distance - 2.0, 0.0))
	var after := _sample_route(minf(distance + 2.0, cumulative_distance[route.size() - 1]))
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized()
