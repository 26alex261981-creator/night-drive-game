extends SceneTree

const ROUTE_PATH := "res://tracks/nakhodka/route.geojson"
const ROUTE_ORIGIN_LON := 132.851921
const ROUTE_ORIGIN_LAT := 42.782296
const ROAD_WIDTH_M := 6.0
const SAMPLE_STEP_M := 2.5
const CROSS_SECTION_HALF_WIDTH_M := ROAD_WIDTH_M * 0.5
const REVIEW_START_M := 2400.0
const REVIEW_END_M := 3200.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var parent := Node3D.new()
	parent.name = "RouteCrossfallValidation"
	root.add_child(parent)
	var route := RouteLoader.load_route(ROUTE_PATH)
	if route.size() < 100:
		_fail("Canonical route is unavailable.")
		return
	var terrain := TerrainBuilder.new()
	# Verify that a drainage reversal remains continuous when the strongest
	# overlapping correction envelope changes from zone 1 to zone 2.
	var zone_1 := {"zone_id": 1, "drainage_sign": 1.0}
	var zone_2 := {"zone_id": 2, "drainage_sign": -1.0}
	for transition_sample in [
		{"station": 1422.5, "expected": 1.0},
		{"station": 1432.59, "expected": 0.0},
		{"station": 1442.68, "expected": -1.0}
	]:
		var station_value := float(transition_sample.station)
		var from_zone_1 := terrain._scheduled_cut_fill_direction(station_value, zone_1)
		var from_zone_2 := terrain._scheduled_cut_fill_direction(station_value, zone_2)
		if absf(from_zone_1 - from_zone_2) > 0.0001 or absf(from_zone_1 - float(transition_sample.expected)) > 0.001:
			_fail("North drainage reversal is not station-continuous at %.2f m (zone1 %.3f, zone2 %.3f)." % [station_value, from_zone_1, from_zone_2])
			return
	var zone_3 := {"zone_id": 3, "drainage_sign": -1.0}
	if absf(terrain._scheduled_cut_fill_direction(1590.0, zone_3) + 1.0) > 0.001 or absf(terrain._scheduled_cut_fill_direction(1620.0, zone_3) - 1.0) > 0.001:
		_fail("Serpentine drainage reversal endpoints do not match the surveyed schedule.")
		return
	var terrain_result: Dictionary = await terrain.build(ROUTE_ORIGIN_LON, ROUTE_ORIGIN_LAT, parent, route)
	if not terrain_result.get("ok", false):
		_fail("DEM build failed: " + str(terrain_result.get("error", "unknown")))
		return

	var total := _route_length(route)
	var target_sections: Array[Dictionary] = [
		{"start": 1320.0, "end": 1422.5, "label": "north approach"},
		{"start": 1452.5, "end": 1452.5, "label": "isolated DEM peak"},
		{"start": 1857.5, "end": 1960.0, "label": "upper descent"},
		{"start": 1995.0, "end": 2065.0, "label": "middle descent"},
		{"start": 2165.0, "end": 2257.5, "label": "lower descent"},
		{"start": 2405.0, "end": 2412.5, "label": "short ridge"},
		{"start": 2452.5, "end": 2487.5, "label": "ridge approach"},
		{"start": 2542.5, "end": 2677.5, "label": "factory approach"},
		{"start": 2895.0, "end": 3377.5, "label": "factory exit"},
		{"start": 4551.4, "end": 4592.5, "label": "southern descent and tie-in"},
		{"start": 5418.0, "end": 5438.0, "label": "finish approach local smoothing"},
		{"start": 2685.0, "end": 2885.0, "label": "factory 200 m reference"}
	]
	var target_maximum_final := 0.0
	for section in target_sections:
		var raw_maximum := 0.0
		var final_maximum := 0.0
		var sample_station := float(section.start)
		while sample_station <= float(section.end) + 0.001:
			var center := _sample_route_at_distance(route, sample_station)
			var tangent := _route_tangent(route, sample_station)
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			var left := center - side * CROSS_SECTION_HALF_WIDTH_M
			var right := center + side * CROSS_SECTION_HALF_WIDTH_M
			var raw_delta := absf(terrain._base_mesh_height_for_local_position(left) - terrain._base_mesh_height_for_local_position(right))
			var final_delta := absf(terrain.mesh_height_for_local_position(left) - terrain.mesh_height_for_local_position(right))
			raw_maximum = maxf(raw_maximum, rad_to_deg(atan(raw_delta / ROAD_WIDTH_M)))
			final_maximum = maxf(final_maximum, rad_to_deg(atan(final_delta / ROAD_WIDTH_M)))
			sample_station += SAMPLE_STEP_M
		target_maximum_final = maxf(target_maximum_final, final_maximum)
		print("CUT-FILL VERIFY %s %.1f-%.1f m: raw max %.2f deg -> final max %.2f deg." % [section.label, section.start, section.end, raw_maximum, final_maximum])
		if final_maximum > 10.0:
			_fail("Target section %s still exceeds the 10 degree crossfall limit (%.2f deg)." % [section.label, final_maximum])
			return
	print("FULL-ROUTE CUT-FILL SECTIONS PASSED: max final crossfall %.2f deg (10 degree limit); factory 200 m core included." % target_maximum_final)

	var counts := [0, 0, 0]
	var distances := [0.0, 0.0, 0.0]
	var raw_maximum_angle := 0.0
	var raw_maximum_station := 0.0
	var final_maximum_angle := 0.0
	var final_maximum_station := 0.0
	var current_run_start := -1.0
	var current_run_peak := 0.0
	var current_run_peak_station := 0.0
	var current_run_final_peak := 0.0
	var current_run_final_peak_station := 0.0
	var runs: Array[Dictionary] = []
	var focus: Array[Dictionary] = []
	var sampled_stations := PackedFloat32Array()
	var sampled_raw_angles := PackedFloat32Array()
	var sampled_final_angles := PackedFloat32Array()
	var sampled_signed_raw := PackedFloat32Array()
	var station := 0.0
	while station <= total:
		var center := _sample_route_at_distance(route, station)
		var tangent := _route_tangent(route, station)
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var left := center - side * CROSS_SECTION_HALF_WIDTH_M
		var right := center + side * CROSS_SECTION_HALF_WIDTH_M
		var raw_signed_delta := terrain._base_mesh_height_for_local_position(right) - terrain._base_mesh_height_for_local_position(left)
		var final_signed_delta := terrain.mesh_height_for_local_position(right) - terrain.mesh_height_for_local_position(left)
		var raw_delta := absf(raw_signed_delta)
		var final_delta := absf(final_signed_delta)
		var raw_angle := rad_to_deg(atan(raw_delta / ROAD_WIDTH_M))
		var final_angle := rad_to_deg(atan(final_delta / ROAD_WIDTH_M))
		sampled_stations.append(station)
		sampled_raw_angles.append(raw_angle)
		sampled_final_angles.append(final_angle)
		sampled_signed_raw.append(raw_signed_delta)
		var category := 0
		if raw_angle > 10.0:
			category = 2
		elif raw_angle > 5.0:
			category = 1
		counts[category] += 1
		distances[category] += SAMPLE_STEP_M
		if raw_angle > raw_maximum_angle:
			raw_maximum_angle = raw_angle
			raw_maximum_station = station
		if final_angle > final_maximum_angle:
			final_maximum_angle = final_angle
			final_maximum_station = station
		if raw_angle > 10.0:
			if current_run_start < 0.0:
				current_run_start = station
				current_run_peak = raw_angle
				current_run_peak_station = station
				current_run_final_peak = final_angle
				current_run_final_peak_station = station
			elif raw_angle > current_run_peak:
				current_run_peak = raw_angle
				current_run_peak_station = station
			if final_angle > current_run_final_peak:
				current_run_final_peak = final_angle
				current_run_final_peak_station = station
		else:
			if current_run_start >= 0.0:
				runs.append({"start": current_run_start, "end": station - SAMPLE_STEP_M, "peak": current_run_peak, "peak_station": current_run_peak_station, "final_peak": current_run_final_peak, "final_peak_station": current_run_final_peak_station})
				current_run_start = -1.0
		if station >= REVIEW_START_M and station <= REVIEW_END_M:
			focus.append({"station": station, "raw": raw_angle, "final": final_angle})
		station += SAMPLE_STEP_M
	if current_run_start >= 0.0:
		runs.append({"start": current_run_start, "end": total, "peak": current_run_peak, "peak_station": current_run_peak_station, "final_peak": current_run_final_peak, "final_peak_station": current_run_final_peak_station})

	print("CROSSFALL SUMMARY: route=%.1f m; samples=%.0f; width=%.1f m; sample_step=%.1f m." % [total, float(counts[0] + counts[1] + counts[2]), ROAD_WIDTH_M, SAMPLE_STEP_M])
	print("RAW CROSSFALL CLASS 1 (0-5 deg): %.1f m (%.1f%%)." % [distances[0], 100.0 * distances[0] / maxf(total, 1.0)])
	print("RAW CROSSFALL CLASS 2 (>5-10 deg): %.1f m (%.1f%%)." % [distances[1], 100.0 * distances[1] / maxf(total, 1.0)])
	print("RAW CROSSFALL CLASS 3 (>10 deg): %.1f m (%.1f%%)." % [distances[2], 100.0 * distances[2] / maxf(total, 1.0)])
	print("RAW CROSSFALL MAX: %.2f deg at station %.1f m." % [raw_maximum_angle, raw_maximum_station])
	print("FINAL CROSSFALL MAX: %.2f deg at station %.1f m." % [final_maximum_angle, final_maximum_station])
	if final_maximum_angle > 10.0:
		_fail("Full-route edge-to-edge crossfall remains above 10 degrees: %.2f deg at %.1f m." % [final_maximum_angle, final_maximum_station])
		return
	print("RAW CROSSFALL OVER-10 RUNS: %d." % runs.size())
	for run in runs:
		var length := float(run.end) - float(run.start) + SAMPLE_STEP_M
		print("RAW CROSSFALL OVER-10: %.1f-%.1f m (length %.1f m), raw peak %.2f deg at %.1f m; final peak %.2f deg at %.1f m." % [run.start, run.end, length, run.peak, run.peak_station, run.final_peak, run.final_peak_station])

	# Interpolate the 10-degree crossings between samples. Keep these exact
	# engineering boundaries separate from the legacy sample-bin classification.
	var exact_runs: Array[Dictionary] = []
	var exact_start := -1.0
	var exact_total := 0.0
	for i in range(1, sampled_stations.size()):
		var was_over := sampled_raw_angles[i - 1] > 10.0
		var is_over := sampled_raw_angles[i] > 10.0
		if not was_over and is_over:
			var fraction := (10.0 - sampled_raw_angles[i - 1]) / maxf(sampled_raw_angles[i] - sampled_raw_angles[i - 1], 0.0001)
			exact_start = lerpf(sampled_stations[i - 1], sampled_stations[i], clampf(fraction, 0.0, 1.0))
		elif was_over and not is_over:
			var fraction := (10.0 - sampled_raw_angles[i - 1]) / minf(sampled_raw_angles[i] - sampled_raw_angles[i - 1], -0.0001)
			var exact_end := lerpf(sampled_stations[i - 1], sampled_stations[i], clampf(fraction, 0.0, 1.0))
			if exact_start >= 0.0:
				exact_runs.append({"start": exact_start, "end": exact_end})
				exact_total += exact_end - exact_start
				exact_start = -1.0
	if exact_start >= 0.0:
		var exact_end := sampled_stations[sampled_stations.size() - 1]
		exact_runs.append({"start": exact_start, "end": exact_end})
		exact_total += exact_end - exact_start
	print("CROSSFALL EXACT OVER-10: %d interpolated intervals; total %.2f m." % [exact_runs.size(), exact_total])
	for exact_run in exact_runs:
		print("CROSSFALL EXACT INTERVAL: %.2f-%.2f m (%.2f m)." % [exact_run.start, exact_run.end, exact_run.end - exact_run.start])

	# Inspect the actual cross-section at 1 m lateral spacing. An edge-to-edge
	# average can hide a crown, hinge or local face steeper than the road average.
	for run in runs:
		var local_raw_max := 0.0
		var local_final_max := 0.0
		var local_raw_station := float(run.start)
		var local_final_station := float(run.start)
		var local_raw_offset := -3.0
		var local_final_offset := -3.0
		var previous_direction := 0
		var direction_reversals := 0
		var reversal_stations: Array[float] = []
		var profile_station := float(run.start)
		while profile_station <= float(run.end) + 0.001:
			var center := _sample_route_at_distance(route, profile_station)
			var tangent := _route_tangent(route, profile_station)
			var side := Vector3(-tangent.z, 0.0, tangent.x)
			var raw_heights := PackedFloat32Array()
			var final_heights := PackedFloat32Array()
			for lateral_step in range(7):
				var lateral_offset := -3.0 + float(lateral_step)
				var sample_position := center + side * lateral_offset
				raw_heights.append(terrain._base_mesh_height_for_local_position(sample_position))
				final_heights.append(terrain.mesh_height_for_local_position(sample_position))
			for lateral_step in range(6):
				var raw_local_angle := rad_to_deg(atan(absf(raw_heights[lateral_step + 1] - raw_heights[lateral_step])))
				var final_local_angle := rad_to_deg(atan(absf(final_heights[lateral_step + 1] - final_heights[lateral_step])))
				if raw_local_angle > local_raw_max:
					local_raw_max = raw_local_angle
					local_raw_station = profile_station
					local_raw_offset = -3.0 + float(lateral_step)
				if final_local_angle > local_final_max:
					local_final_max = final_local_angle
					local_final_station = profile_station
					local_final_offset = -3.0 + float(lateral_step)
			var signed_delta := raw_heights[6] - raw_heights[0]
			var direction := 1 if signed_delta > 0.25 else (-1 if signed_delta < -0.25 else 0)
			if direction != 0:
				if previous_direction != 0 and direction != previous_direction:
					direction_reversals += 1
					reversal_stations.append(profile_station)
				previous_direction = direction
			profile_station += SAMPLE_STEP_M
		print("CROSSFALL PROFILE: %.1f-%.1f m; max adjacent raw %.2f deg at %.1f m offset %.1f m; final %.2f deg at %.1f m offset %.1f m; drainage-direction reversals=%d at %s." % [
			run.start, run.end, local_raw_max, local_raw_station, local_raw_offset,
			local_final_max, local_final_station, local_final_offset,
			direction_reversals, str(reversal_stations)
		])

	print("CROSSFALL FOCUS 2400-3200 m:")
	for sample in focus:
		if int(round((float(sample.station) - REVIEW_START_M) / 10.0)) == (int(round((float(sample.station) - REVIEW_START_M) / SAMPLE_STEP_M)) / 4):
			print("CROSSFALL FOCUS: station %.1f m raw %.2f deg final %.2f deg." % [sample.station, sample.raw, sample.final])
	print("ROUTE CROSSFALL VALIDATION PASSED.")
	quit(0)

func _route_length(route: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(route.size() - 1):
		total += Vector2(route[i + 1].x - route[i].x, route[i + 1].z - route[i].z).length()
	return total

func _sample_route_at_distance(route: PackedVector3Array, target_distance: float) -> Vector3:
	var remaining := maxf(target_distance, 0.0)
	for i in range(route.size() - 1):
		var a := route[i]
		var b := route[i + 1]
		var length := Vector2(b.x - a.x, b.z - a.z).length()
		if length < 0.0001:
			continue
		if remaining <= length:
			return a.lerp(b, clampf(remaining / length, 0.0, 1.0))
		remaining -= length
	return route[route.size() - 1]

func _route_tangent(route: PackedVector3Array, distance: float) -> Vector3:
	var before := _sample_route_at_distance(route, maxf(distance - 1.0, 0.0))
	var after := _sample_route_at_distance(route, distance + 1.0)
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized() if tangent.length_squared() > 0.0001 else Vector3.FORWARD

func _fail(message: String) -> void:
	push_error("ROUTE CROSSFALL VALIDATION FAILED: " + message)
	quit(1)
