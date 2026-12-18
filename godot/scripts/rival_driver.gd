extends Node
class_name RivalDriver
## Lightweight offline waypoint driver for whichever vehicle is assigned as the AI rival.

var vehicle: VehicleController
var route: PackedVector3Array = PackedVector3Array()
var progress_index := 0
var lane_offset := 2.25
var cruise_speed_kmh := 105.0

func setup(target_vehicle: VehicleController, route_points: PackedVector3Array) -> void:
	vehicle = target_vehicle
	route = route_points
	progress_index = 0

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(vehicle) or route.size() < 3:
		return

	# Search only forward along the route to avoid snapping to a nearby hairpin.
	var best_index := progress_index
	var best_distance := INF
	var search_end := mini(progress_index + 12, route.size())
	for i in range(progress_index, search_end):
		var dx := vehicle.global_position.x - route[i].x
		var dz := vehicle.global_position.z - route[i].z
		var distance_squared := dx * dx + dz * dz
		if distance_squared < best_distance:
			best_distance = distance_squared
			best_index = i
	progress_index = maxi(progress_index, best_index)

	# Pick a look-ahead point roughly 18–28 m ahead, depending on source spacing.
	var target_index := progress_index
	var lookahead_distance := 0.0
	while target_index < route.size() - 1 and lookahead_distance < 22.0:
		lookahead_distance += route[target_index].distance_to(route[target_index + 1])
		target_index += 1
	if target_index <= progress_index:
		target_index = mini(progress_index + 1, route.size() - 1)

	var before := route[maxi(target_index - 1, 0)]
	var after := route[mini(target_index + 1, route.size() - 1)]
	var tangent := after - before
	tangent.y = 0.0
	if tangent.length_squared() < 0.0001:
		tangent = -vehicle.global_basis.z
	tangent = tangent.normalized()
	var side := Vector3(-tangent.z, 0.0, tangent.x)
	var target := route[target_index] + side * lane_offset
	var local_target := vehicle.global_transform.affine_inverse() * target
	var forward_distance := maxf(absf(local_target.z), 2.0)
	vehicle.ai_steer = clampf(local_target.x / forward_distance * 1.35, -1.0, 1.0)

	var previous_tangent := route[target_index] - route[maxi(target_index - 1, 0)]
	var next_tangent := route[mini(target_index + 1, route.size() - 1)] - route[target_index]
	previous_tangent.y = 0.0
	next_tangent.y = 0.0
	var turn_angle := 0.0
	if previous_tangent.length_squared() > 0.0001 and next_tangent.length_squared() > 0.0001:
		turn_angle = acos(clampf(previous_tangent.normalized().dot(next_tangent.normalized()), -1.0, 1.0))
	var target_speed := lerpf(cruise_speed_kmh, 62.0, clampf(turn_angle / 0.9, 0.0, 1.0))
	var speed_kmh := vehicle.linear_velocity.length() * 3.6
	vehicle.ai_brake = clampf((speed_kmh - target_speed) / 28.0, 0.0, 0.85)
	vehicle.ai_throttle = 0.95 if speed_kmh < target_speed - 5.0 else 0.38
	if progress_index >= route.size() - 3:
		vehicle.ai_throttle = 0.0
		vehicle.ai_brake = 0.45
