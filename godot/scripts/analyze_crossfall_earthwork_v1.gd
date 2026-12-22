extends SceneTree

# Read-only earthwork survey for all scheduled correction intervals on the unified route surface.
# It estimates where a 2% planning plane would require cut or fill and where
# the blended terrain face becomes steep. It never changes project geometry.
const ROUTE_PATH := "res://tracks/nakhodka/route.geojson"
const ROUTE_ORIGIN_LON := 132.851921
const ROUTE_ORIGIN_LAT := 42.782296
const ROAD_HALF_WIDTH_M := 3.0
const OUTER_BLEND_WIDTH_M := 18.0
const LATERAL_STEP_M := 0.5
const STATION_STEP_M := 5.0
const TARGET_CROSS_SLOPE := 0.02 # planning reference only, not a final curve design
const ROCK_CANDIDATE_SLOPE_DEG := 32.0
const MIN_CUT_FOR_FACE_M := 0.75
const REPORT_PATH := "res://crossfall_earthwork_report.json"
const ZONES := [
	{"id": 1, "start": 1320.0, "end": 1422.5, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": 1, "direction_transition": {"start": 1422.5, "end": 1442.68, "from_sign": 1, "to_sign": -1}},
	{"id": 2, "start": 1442.68, "end": 1482.12, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 3, "start": 1503.46, "end": 1680.0, "transition_in": 50.0, "transition_out": 50.0, "direction_sign": -1, "direction_transition": {"start": 1590.0, "end": 1620.0, "from_sign": -1, "to_sign": 1}},
	{"id": 4, "start": 1835.38, "end": 1850.28, "transition_in": 45.0, "transition_out": 45.0, "direction_sign": -1},
	{"id": 5, "start": 1857.5, "end": 1960.0, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 6, "start": 1967.38, "end": 2348.89, "transition_in": 60.0, "transition_out": 60.0, "direction_sign": -1},
	{"id": 7, "start": 2355.12, "end": 2403.93, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 8, "start": 2405.0, "end": 2412.5, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 9, "start": 2413.60, "end": 2447.57, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 10, "start": 2452.5, "end": 2487.5, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 11, "start": 2492.67, "end": 2541.19, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": -1},
	{"id": 12, "start": 2542.5, "end": 2668.0, "transition_in": 5.0, "transition_out": 5.0, "direction_sign": -1},
	{"id": 13, "start": 2685.0, "end": 2885.0, "transition_in": 60.0, "transition_out": 60.0, "direction_sign": -1},
	{"id": 14, "start": 2902.0, "end": 3377.5, "transition_in": 5.0, "transition_out": 5.0, "direction_sign": -1},
	{"id": 15, "start": 3380.36, "end": 3429.28, "transition_in": 65.0, "transition_out": 65.0, "direction_sign": -1},
	{"id": 16, "start": 4071.59, "end": 4089.30, "transition_in": 45.0, "transition_out": 45.0, "direction_sign": 1},
	{"id": 17, "start": 4097.01, "end": 4129.46, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": 1},
	{"id": 18, "start": 4255.34, "end": 4330.61, "transition_in": 65.0, "transition_out": 65.0, "direction_sign": 1},
	{"id": 19, "start": 4551.40, "end": 4592.5, "transition_in": 35.0, "transition_out": 35.0, "direction_sign": 1},
	{"id": 21, "start": 5418.0, "end": 5438.0, "transition_in": 15.0, "transition_out": 15.0, "direction_sign": 1}
]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	print("EARTHWORK SURVEY: read-only cut/fill and exposed-face assessment started.")
	var parent := Node3D.new()
	root.add_child(parent)
	var route := RouteLoader.load_route(ROUTE_PATH)
	if route.size() < 100:
		_fail("Canonical route unavailable.")
		return
	var terrain := TerrainBuilder.new()
	var build_result: Dictionary = await terrain.build(ROUTE_ORIGIN_LON, ROUTE_ORIGIN_LAT, parent, route)
	if not build_result.get("ok", false):
		_fail("Offline DEM build failed: " + str(build_result.get("error", "unknown")))
		return

	if not _validate_schedule_against_production(terrain, _route_length(route)):
		return

	var station_rows: Array[Dictionary] = []
	var zone_summaries: Array[Dictionary] = []
	var total_cut_volume_proxy := 0.0
	var total_fill_volume_proxy := 0.0
	var counted_volume_stations: Dictionary = {}
	for zone in ZONES:
		var zone_rows: Array[Dictionary] = []
		var station := float(zone.start) - float(zone.transition_in)
		var zone_envelope_end := float(zone.end) + float(zone.transition_out)
		var previous_sign := 0
		var sign_changes := 0
		var max_cut := 0.0
		var max_fill := 0.0
		var max_face := 0.0
		var rock_candidate_stations: Array[float] = []
		while station <= zone_envelope_end + 0.001:
			var row := _sample_station(route, terrain, station, zone)
			zone_rows.append(row)
			station_rows.append(row)
			# Count the scheduled design direction, not the terrain's raw downhill sign.
			# Ignore the near-zero midpoint of a smooth reversal so one transition counts once.
			var scheduled_sign_value := float(row.scheduled_drainage_sign)
			var sign := 1 if scheduled_sign_value > 0.05 else (-1 if scheduled_sign_value < -0.05 else 0)
			if sign != 0:
				if previous_sign != 0 and sign != previous_sign:
					sign_changes += 1
				previous_sign = sign
			max_cut = maxf(max_cut, float(row.max_cut_m))
			max_fill = maxf(max_fill, float(row.max_fill_m))
			max_face = maxf(max_face, float(row.max_face_slope_deg))
			if bool(row.left_rock_face_candidate) or bool(row.right_rock_face_candidate):
				rock_candidate_stations.append(station)
			# Adjacent section envelopes overlap by design; count each station once
			# in route-wide proxies while retaining per-zone diagnostics above.
			var volume_station_key := str(roundi(station / STATION_STEP_M))
			if not counted_volume_stations.has(volume_station_key):
				total_cut_volume_proxy += float(row.cut_area_m2) * STATION_STEP_M
				total_fill_volume_proxy += float(row.fill_area_m2) * STATION_STEP_M
				counted_volume_stations[volume_station_key] = true
			station += STATION_STEP_M
		zone_summaries.append({
			"zone_id": int(zone.id),
			"start_m": float(zone.start),
			"end_m": float(zone.end),
			"transition_start_m": float(zone.start) - float(zone.transition_in),
			"transition_end_m": float(zone.end) + float(zone.transition_out),
			"sample_count": zone_rows.size(),
			"max_cut_depth_m": max_cut,
			"max_fill_depth_m": max_fill,
			"max_blended_face_slope_deg": max_face,
			"drainage_direction_changes": sign_changes,
			"rock_face_candidate_station_count": rock_candidate_stations.size(),
			"rock_face_candidate_stations_m": rock_candidate_stations,
			"cut_volume_proxy_m3": _sum_metric(zone_rows, "cut_area_m2") * STATION_STEP_M,
			"fill_volume_proxy_m3": _sum_metric(zone_rows, "fill_area_m2") * STATION_STEP_M,
			"interpretation": "screening estimate only; not a geology determination or construction quantity"
		})
		print("EARTHWORK ZONE %d: cut max %.2fm; fill max %.2fm; face max %.1fdeg; drainage switches %d; steep-cut candidates %d." % [
			int(zone.id), max_cut, max_fill, max_face, sign_changes, rock_candidate_stations.size()
		])

	var report := {
		"schema": "nakhodka-crossfall-earthwork-screen-v1",
		"geometry_modified": false,
		"route_profile_modified": false,
		"station_step_m": STATION_STEP_M,
		"lateral_step_m": LATERAL_STEP_M,
		"road_half_width_m": ROAD_HALF_WIDTH_M,
		"outer_blend_width_m": OUTER_BLEND_WIDTH_M,
		"planning_cross_slope_ratio": TARGET_CROSS_SLOPE,
		"face_candidate_slope_threshold_deg": ROCK_CANDIDATE_SLOPE_DEG,
		"minimum_cut_depth_for_face_candidate_m": MIN_CUT_FOR_FACE_M,
		"method": "Preserve current terrain-mesh centerline elevation; use explicit survey-derived drainage directions per zone; ease reversals continuously; apply a signed 2% screening plane over the 6m road width; quintic blend back to current terrain mesh between 3m and 18m lateral distance.",
		"drainage_direction_policy": "Explicit station-based schedule independent of local terrain sign and active overlapping zone. Zone 1-to-zone 2 reverses from left-draining to right-draining across 1422.5-1442.68m; the serpentine reverses from right-draining to left-draining across 1590-1620m. Survey transition widths match production fades.",
		"limitations": [
			"2% is only a screening reference; final curve crossfall and drainage direction require engineering review.",
			"Steep-cut candidates identify geometry only; DEM cannot prove exposed bedrock or soil type.",
			"Volume values are cross-section area proxies integrated at 5m station spacing, not surveyed earthwork quantities.",
			"The zone 1-to-zone 2 drainage reversal is a continuous station-based transition shared by production and this survey."
		],
		"zone_summaries": zone_summaries,
		"total_cut_volume_proxy_m3": total_cut_volume_proxy,
		"total_fill_volume_proxy_m3": total_fill_volume_proxy,
		"station_cross_sections": station_rows
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file == null:
		_fail("Could not write report.")
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	print("EARTHWORK SURVEY PASS: %d station cross-sections; read-only; report %s." % [station_rows.size(), REPORT_PATH])
	quit(0)

func _validate_schedule_against_production(terrain: TerrainBuilder, route_length: float) -> bool:
	if ZONES.size() != terrain._factory_cut_fill_sections.size():
		_fail("Earthwork survey zone count does not match the production correction schedule.")
		return false
	for zone in ZONES:
		var matching_section: Dictionary = {}
		for section in terrain._factory_cut_fill_sections:
			if int(section.get("zone_id", 0)) == int(zone.id):
				matching_section = section
				break
		if matching_section.is_empty():
			_fail("Production correction zone %d is missing from the earthwork survey." % int(zone.id))
			return false
		if (
			absf(float(matching_section.start) - float(zone.start)) > 0.02 or
			absf(float(matching_section.end) - float(zone.end)) > 0.02 or
			absf(float(matching_section.fade) - float(zone.transition_in)) > 0.02 or
			absf(float(matching_section.fade) - float(zone.transition_out)) > 0.02 or
			absf(float(matching_section.drainage_sign) - float(zone.direction_sign)) > 0.001
		):
			_fail("Survey bounds, fade or drainage sign differ from production for zone %d." % int(zone.id))
			return false

	# Compare active-zone choice and fade strength at 5 m intervals along the
	# entire route, including every overlap and both drainage-reversal tie-ins.
	var sample_count := int(floor(route_length / STATION_STEP_M))
	for sample_index in range(sample_count + 1):
		var station := float(sample_index) * STATION_STEP_M
		var survey_selection := _active_zone_schedule(station)
		var production_section: Dictionary = {}
		var production_weight := 0.0
		for section in terrain._factory_cut_fill_sections:
			var section_start := float(section.start)
			var section_end := float(section.end)
			var section_fade := float(section.fade)
			if station < section_start - section_fade or station > section_end + section_fade:
				continue
			var start_weight := _smooth5(clampf(
				(station - (section_start - section_fade)) / maxf(section_fade, 0.001), 0.0, 1.0
			))
			var end_weight := _smooth5(clampf(
				((section_end + section_fade) - station) / maxf(section_fade, 0.001), 0.0, 1.0
			))
			var weight := minf(start_weight, end_weight)
			if weight > production_weight:
				production_weight = weight
				production_section = section
		var survey_section: Dictionary = survey_selection.section
		if (
			absf(float(survey_selection.weight) - production_weight) > 0.0001 or
			int(survey_section.get("zone_id", 0)) != int(production_section.get("zone_id", 0))
		):
			_fail("Earthwork survey active-zone selection differs from production at %.1f m." % station)
			return false
		if not production_section.is_empty():
			var survey_direction := _scheduled_direction_sign(station, survey_section)
			var production_direction := terrain._scheduled_cut_fill_direction(station, production_section)
			if absf(survey_direction - production_direction) > 0.0001:
				_fail("Earthwork survey drainage direction differs from production at %.1f m." % station)
				return false
	print("EARTHWORK SCHEDULE MATCH: %d zones and %d full-route station checks match production bounds, fades, overlap selection and drainage signs." % [ZONES.size(), sample_count + 1])
	return true


func _sample_station(route: PackedVector3Array, terrain: TerrainBuilder, station: float, zone: Dictionary) -> Dictionary:
	var center := _sample_route_at_distance(route, station)
	var tangent := _route_tangent(route, station)
	var side := Vector3(-tangent.z, 0.0, tangent.x)
	var center_height := terrain.mesh_height_for_local_position(center)
	var left_right_delta := 0.0
	for offset in [-3.0, 3.0]:
		var h := terrain.mesh_height_for_local_position(center + side * float(offset))
		if offset < 0.0:
			left_right_delta -= h
		else:
			left_right_delta += h
	var raw_signed_slope := left_right_delta / 6.0
	var sign := 1 if raw_signed_slope > 0.0005 else (-1 if raw_signed_slope < -0.0005 else 0)
	var active_schedule := _active_zone_schedule(station)
	var transition_weight := float(active_schedule.weight)
	var active_zone: Dictionary = active_schedule.section
	var corner_relief_weight := terrain._crossfall_corner_relief_weight(station, active_zone)
	transition_weight *= corner_relief_weight
	var scheduled_direction := _scheduled_direction_sign(station, active_zone)
	var target_slope := scheduled_direction * TARGET_CROSS_SLOPE * transition_weight
	var max_cut_left := 0.0
	var max_cut_right := 0.0
	var max_fill_left := 0.0
	var max_fill_right := 0.0
	var max_face_left := 0.0
	var max_face_right := 0.0
	var left_cut_offset := 0.0
	var right_cut_offset := 0.0
	var cut_area := 0.0
	var fill_area := 0.0
	var previous_proposed := 0.0
	var previous_delta := 0.0
	var previous_offset := -OUTER_BLEND_WIDTH_M
	var have_previous := false
	for i in range(int(round((OUTER_BLEND_WIDTH_M * 2.0) / LATERAL_STEP_M)) + 1):
		var offset := -OUTER_BLEND_WIDTH_M + float(i) * LATERAL_STEP_M
		var point := center + side * offset
		var current_height := terrain.mesh_height_for_local_position(point)
		var road_plane := center_height + target_slope * offset
		var distance_from_center := absf(offset)
		var blend := _smooth5(clampf((distance_from_center - ROAD_HALF_WIDTH_M) / (OUTER_BLEND_WIDTH_M - ROAD_HALF_WIDTH_M), 0.0, 1.0))
		var proposed := lerpf(road_plane, current_height, blend)
		var delta := current_height - proposed
		if offset < 0.0:
			if delta > max_cut_left:
				max_cut_left = delta
				left_cut_offset = offset
			max_fill_left = maxf(max_fill_left, -delta)
		else:
			if delta > max_cut_right:
				max_cut_right = delta
				right_cut_offset = offset
			max_fill_right = maxf(max_fill_right, -delta)
		if delta > 0.0:
			cut_area += delta * LATERAL_STEP_M
		else:
			fill_area += -delta * LATERAL_STEP_M
		if have_previous and (delta > 0.05 or previous_delta > 0.05):
			var face_angle := rad_to_deg(atan(absf(proposed - previous_proposed) / LATERAL_STEP_M))
			if offset <= 0.0:
				max_face_left = maxf(max_face_left, face_angle)
			else:
				max_face_right = maxf(max_face_right, face_angle)
		previous_proposed = proposed
		previous_delta = delta
		previous_offset = offset
		have_previous = true
	var left_rock := max_cut_left >= MIN_CUT_FOR_FACE_M and max_face_left >= ROCK_CANDIDATE_SLOPE_DEG
	var right_rock := max_cut_right >= MIN_CUT_FOR_FACE_M and max_face_right >= ROCK_CANDIDATE_SLOPE_DEG
	return {
		"zone_id": int(zone.id),
		"active_zone_id": int(active_zone.get("id", 0)),
		"corner_relief_weight": corner_relief_weight,
		"station_m": station,
		"centerline_height_m": center_height,
		"raw_signed_crossfall_ratio": raw_signed_slope,
		"drainage_sign": sign,
		"scheduled_drainage_sign": scheduled_direction,
		"target_crossfall_ratio_at_station": target_slope,
		"left_max_cut_m": max_cut_left,
		"right_max_cut_m": max_cut_right,
		"left_max_fill_m": max_fill_left,
		"right_max_fill_m": max_fill_right,
		"max_cut_m": maxf(max_cut_left, max_cut_right),
		"max_fill_m": maxf(max_fill_left, max_fill_right),
		"left_cut_offset_m": left_cut_offset,
		"right_cut_offset_m": right_cut_offset,
		"left_max_face_slope_deg": max_face_left,
		"right_max_face_slope_deg": max_face_right,
		"max_face_slope_deg": maxf(max_face_left, max_face_right),
		"left_rock_face_candidate": left_rock,
		"right_rock_face_candidate": right_rock,
		"cut_area_m2": cut_area,
		"fill_area_m2": fill_area
	}

func _active_zone_schedule(station: float) -> Dictionary:
	# Mirror production selection exactly: correction fades outside each core,
	# and overlapping envelopes resolve to the section with the strongest weight.
	var selected_section: Dictionary = {}
	var selected_weight := 0.0
	for candidate in ZONES:
		var transition_in := float(candidate.get("transition_in", 0.0))
		var transition_out := float(candidate.get("transition_out", 0.0))
		var section_start := float(candidate.start)
		var section_end := float(candidate.end)
		if station < section_start - transition_in or station > section_end + transition_out:
			continue
		var start_weight := _smooth5(clampf(
			(station - (section_start - transition_in)) / maxf(transition_in, 0.001), 0.0, 1.0
		))
		var end_weight := _smooth5(clampf(
			((section_end + transition_out) - station) / maxf(transition_out, 0.001), 0.0, 1.0
		))
		var weight := minf(start_weight, end_weight)
		if weight > selected_weight:
			selected_weight = weight
			selected_section = candidate
	return {"section": selected_section, "weight": selected_weight}

func _scheduled_direction_sign(station: float, zone: Dictionary) -> float:
	# +1 drains left; -1 drains right. These reversals are global route-station
	# rules and must remain identical even when overlapping zone weights change.
	if station >= 1422.5 and station <= 1442.68:
		var north_t := clampf((station - 1422.5) / (1442.68 - 1422.5), 0.0, 1.0)
		return lerpf(1.0, -1.0, _smooth5(north_t))
	if station >= 1590.0 and station <= 1620.0:
		var serpentine_t := clampf((station - 1590.0) / 30.0, 0.0, 1.0)
		return lerpf(-1.0, 1.0, _smooth5(serpentine_t))
	if zone.has("direction_segments"):
		for segment in zone.direction_segments:
			if station >= float(segment.start) and station < float(segment.end):
				return float(segment.sign)
	return float(zone.get("direction_sign", 0.0))

func _smooth5(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

func _sum_metric(rows: Array[Dictionary], key: String) -> float:
	var total := 0.0
	for row in rows:
		total += float(row[key])
	return total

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
	push_error("EARTHWORK SURVEY FAILED: " + message)
	quit(1)
