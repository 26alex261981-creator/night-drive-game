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
		{"start": 4567.5, "end": 4582.5, "label": "southern descent"}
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
		if final_maximum > 15.0:
			_fail("Target section %s still exceeds the 15 degree crossfall limit (%.2f deg)." % [section.label, final_maximum])
			return
	print("NON-FACTORY CUT-FILL SECTIONS PASSED: max final crossfall %.2f deg (15 degree limit)." % target_maximum_final)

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
	var station := 0.0
	while station <= total:
		var center := _sample_route_at_distance(route, station)
		var tangent := _route_tangent(route, station)
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var left := center - side * CROSS_SECTION_HALF_WIDTH_M
		var right := center + side * CROSS_SECTION_HALF_WIDTH_M
		var raw_delta := absf(terrain._base_mesh_height_for_local_position(right) - terrain._base_mesh_height_for_local_position(left))
		var final_delta := absf(terrain.mesh_height_for_local_position(right) - terrain.mesh_height_for_local_position(left))
		var raw_angle := rad_to_deg(atan(raw_delta / ROAD_WIDTH_M))
		var final_angle := rad_to_deg(atan(final_delta / ROAD_WIDTH_M))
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
	print("RAW CROSSFALL OVER-10 RUNS: %d." % runs.size())
	for run in runs:
		var length := float(run.end) - float(run.start) + SAMPLE_STEP_M
		print("RAW CROSSFALL OVER-10: %.1f-%.1f m (length %.1f m), raw peak %.2f deg at %.1f m; final peak %.2f deg at %.1f m." % [run.start, run.end, length, run.peak, run.peak_station, run.final_peak, run.final_peak_station])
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
