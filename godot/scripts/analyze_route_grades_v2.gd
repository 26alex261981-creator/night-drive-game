extends SceneTree

# Independent route-grade survey. This script does not modify road or terrain geometry.
const ROUTE_PATH := "res://tracks/nakhodka/route.geojson"
const ROUTE_ORIGIN_LON := 132.851921
const ROUTE_ORIGIN_LAT := 42.782296
const ROAD_HALF_WIDTH_M := 3.0
const LATERAL_STEP_M := 0.5
const STATION_STEP_M := 1.0
const LONGITUDINAL_BASELINE_M := 20.0
const LONGITUDINAL_CHECK_BASELINE_M := 40.0
const LOCAL_PROFILE_MEDIAN_WINDOW_STATIONS := 5
const LOCAL_PROFILE_MIN_PERSISTENCE_M := 5.0
const CROSS_SLOPE_LIMIT_DEG := 10.0
const TARGET_CROSS_SLOPE_RATIO := 0.02
const MAX_CROSS_SLOPE_CHANGE_PERCENT_PER_M := 0.40
const MIN_TRANSITION_LENGTH_M := 25.0
const TRANSITION_ROUNDING_M := 5.0
const REPORT_PATH := "res://crossfall_v2_report.json"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	print("CROSSFALL V2: independent full-route survey started; geometry is read-only.")
	var parent := Node3D.new()
	parent.name = "CrossfallV2Survey"
	root.add_child(parent)
	var route := RouteLoader.load_route(ROUTE_PATH)
	if route.size() < 100:
		_fail("Canonical route unavailable or incomplete.")
		return
	var route_length := _route_length(route)
	var terrain := TerrainBuilder.new()
	var build_result: Dictionary = await terrain.build(ROUTE_ORIGIN_LON, ROUTE_ORIGIN_LAT, parent, route)
	if not build_result.get("ok", false):
		_fail("DEM build failed: " + str(build_result.get("error", "unknown")))
		return

	# Enforce the complete >10 degree correction contract before surveying.
	# Every sustained residual interval is scheduled on the same continuous route surface.
	# These six persistent >10 degree source intervals are the residual
	# sections scheduled for correction; labels and IDs match terrain_builder.
	var required_sections := {
		"zone 3 serpentine residual >10 deg": -1.0,
		"zone 4 residual >10 deg": -1.0,
		"zone 6 residual >10 deg": -1.0,
		"zone 15 residual >10 deg": -1.0,
		"zone 16 residual >10 deg": 1.0,
		"zone 18 residual >10 deg": 1.0
	}
	var required_bounds := {
		"zone 3 serpentine residual >10 deg": [1503.46, 1680.0, 50.0, 3],
		"zone 4 residual >10 deg": [1835.38, 1850.28, 45.0, 4],
		"zone 6 residual >10 deg": [1967.38, 2348.89, 60.0, 6],
		"zone 15 residual >10 deg": [3380.36, 3429.28, 65.0, 15],
		"zone 16 residual >10 deg": [4071.59, 4089.30, 45.0, 16],
		"zone 18 residual >10 deg": [4255.34, 4330.61, 65.0, 18]
	}
	var found_sections: Dictionary = {}
	var zone_3_section: Dictionary = {}
	for section in terrain._factory_cut_fill_sections:
		var section_label := str(section.get("label", ""))
		var section_start := float(section.get("start", -INF))
		var section_end := float(section.get("end", INF))
		var section_fade := float(section.get("fade", 0.0))
		if required_sections.has(section_label):
			var expected_sign := float(required_sections[section_label])
			var expected: Array = required_bounds[section_label]
			if not is_equal_approx(float(section.get("drainage_sign", 0.0)), expected_sign):
				_fail("Incorrect scheduled drainage direction for " + section_label)
				return
			if (
				absf(section_start - float(expected[0])) > 0.02 or
				absf(section_end - float(expected[1])) > 0.02 or
				absf(section_fade - float(expected[2])) > 0.02 or
				int(section.get("zone_id", 0)) != int(expected[3])
			):
				_fail("Incorrect station envelope, transition width or zone id for " + section_label)
				return
			found_sections[section_label] = true
			if section_label == "zone 3 serpentine residual >10 deg":
				zone_3_section = section
	if found_sections.size() != required_sections.size():
		_fail("One or more sustained >10 degree residual sections are missing from terrain correction.")
		return
	if zone_3_section.is_empty():
		_fail("Zone 3 serpentine correction envelope is missing.")
		return
	var dir_start := terrain._scheduled_cut_fill_direction(1590.0, zone_3_section)
	var dir_mid := terrain._scheduled_cut_fill_direction(1605.0, zone_3_section)
	var dir_end := terrain._scheduled_cut_fill_direction(1620.0, zone_3_section)
	if not (is_equal_approx(dir_start, -1.0) and absf(dir_mid) < 0.001 and is_equal_approx(dir_end, 1.0)):
		_fail("Zone 3 serpentine drainage reversal is not active in the actual scheduled section.")
		return
	for relief_sample in [
		{"station": 1585.0, "expected": 1.0},
		{"station": 1595.0, "expected": 0.0},
		{"station": 1608.0, "expected": 0.0},
		{"station": 1624.0, "expected": 0.0},
		{"station": 1632.0, "expected": 1.0}
	]:
		var relief_value := terrain._crossfall_corner_relief_weight(float(relief_sample.station), zone_3_section)
		if absf(relief_value - float(relief_sample.expected)) > 0.001:
			_fail("Serpentine corner relief does not follow the surveyed safe cross-section window.")
			return
	var zone_1_probe := {"zone_id": 1, "drainage_sign": 1.0}
	var zone_2_probe := {"zone_id": 2, "drainage_sign": -1.0}
	for north_relief_sample in [
		{"station": 1425.0, "expected": 1.0},
		{"station": 1430.0, "expected": 0.0},
		{"station": 1435.0, "expected": 0.0},
		{"station": 1442.0, "expected": 0.0},
		{"station": 1446.0, "expected": 1.0}
	]:
		var north_relief_station := float(north_relief_sample.station)
		var north_relief_a := terrain._crossfall_corner_relief_weight(north_relief_station, zone_1_probe)
		var north_relief_b := terrain._crossfall_corner_relief_weight(north_relief_station, zone_2_probe)
		if absf(north_relief_a - north_relief_b) > 0.001 or absf(north_relief_a - float(north_relief_sample.expected)) > 0.001:
			_fail("North tie-in relief is not consistent across overlapping zone 1 and zone 2.")
			return
	for north_sample in [{"station": 1422.5, "expected": 1.0}, {"station": 1432.59, "expected": 0.0}, {"station": 1442.68, "expected": -1.0}]:
		var north_station := float(north_sample.station)
		var north_a := terrain._scheduled_cut_fill_direction(north_station, zone_1_probe)
		var north_b := terrain._scheduled_cut_fill_direction(north_station, zone_2_probe)
		if absf(north_a - north_b) > 0.0001 or absf(north_a - float(north_sample.expected)) > 0.001:
			_fail("North approach drainage reversal is not continuous across overlapping zones at %.2f m." % north_station)
			return

	# Rock must be painted only on sufficiently deep, steep excavation faces.
	var fill_rock_mask := terrain._cut_face_stone_mask(0.0, 1.0, 1.0)
	var shallow_cut_rock_mask := terrain._cut_face_stone_mask(1.0, 0.8, 1.0)
	var gentle_cut_rock_mask := terrain._cut_face_stone_mask(1.0, 0.0, tan(deg_to_rad(20.0)))
	var deep_steep_cut_rock_mask := terrain._cut_face_stone_mask(1.0, 0.0, tan(deg_to_rad(40.0)))
	if fill_rock_mask > 0.001 or shallow_cut_rock_mask > 0.001 or gentle_cut_rock_mask > 0.001 or deep_steep_cut_rock_mask < 0.99:
		_fail("Exposed-rock mask does not distinguish fill, shallow cut and steep deep cut correctly.")
		return
	var terrain_mesh := (build_result.mesh as MeshInstance3D).mesh as ArrayMesh
	if terrain_mesh == null or terrain_mesh.get_surface_count() < 1:
		_fail("Corrected terrain mesh is missing.")
		return
	var terrain_arrays := terrain_mesh.surface_get_arrays(0)
	var terrain_colors: PackedColorArray = terrain_arrays[Mesh.ARRAY_COLOR]
	var rock_vertex_count := 0
	var ground_vertex_count := 0
	for vertex_color in terrain_colors:
		if vertex_color.a > 0.08:
			rock_vertex_count += 1
		else:
			ground_vertex_count += 1
	if rock_vertex_count == 0 or ground_vertex_count == 0:
		_fail("Terrain vertex-color rock mask is absent or incorrectly covers the entire terrain.")
		return
	var terrain_shader := TerrainBuilder._create_terrain_blend_shader()
	if terrain_shader == null or not terrain_shader.code.contains("COLOR.a"):
		_fail("Terrain shader does not consume the exposed-rock vertex mask.")
		return

	var samples: Array[Dictionary] = []
	var max_centerline_delta_m := 0.0
	# Measure road cross-sections using the same symmetric 1 m tangent window
	# as the production asphalt mesh; do not add a separate corner rotation.
	var station := 0.0
	while station <= route_length + 0.001:
		var center := _sample_route_at_distance(route, station)
		var center_base_height := terrain._base_mesh_height_for_local_position(center)
		var center_final_height := terrain.mesh_height_for_local_position(center)
		var centerline_delta := center_final_height - center_base_height
		max_centerline_delta_m = maxf(max_centerline_delta_m, absf(centerline_delta))
		var tangent := _route_tangent(route, station)
		var side := Vector3(-tangent.z, 0.0, tangent.x)
		var raw_heights := PackedFloat32Array()
		var final_heights := PackedFloat32Array()
		var offsets := PackedFloat32Array()
		var lateral_count := int(round((ROAD_HALF_WIDTH_M * 2.0) / LATERAL_STEP_M)) + 1
		for lateral_index in range(lateral_count):
			var lateral := -ROAD_HALF_WIDTH_M + float(lateral_index) * LATERAL_STEP_M
			var point := center + side * lateral
			offsets.append(lateral)
			raw_heights.append(terrain._base_mesh_height_for_local_position(point))
			final_heights.append(terrain.mesh_height_for_local_position(point))

		var raw_fit := _fit_cross_section(offsets, raw_heights)
		var final_fit := _fit_cross_section(offsets, final_heights)
		var before := _sample_route_at_distance(route, maxf(station - LONGITUDINAL_BASELINE_M * 0.5, 0.0))
		var after := _sample_route_at_distance(route, minf(station + LONGITUDINAL_BASELINE_M * 0.5, route_length))
		var before_height := terrain._base_mesh_height_for_local_position(before)
		var after_height := terrain._base_mesh_height_for_local_position(after)
		var longitudinal_distance := before.distance_to(after)
		var longitudinal_signed := rad_to_deg(atan((after_height - before_height) / maxf(longitudinal_distance, 0.001)))
		var before_smooth := _sample_route_at_distance(route, maxf(station - LONGITUDINAL_CHECK_BASELINE_M * 0.5, 0.0))
		var after_smooth := _sample_route_at_distance(route, minf(station + LONGITUDINAL_CHECK_BASELINE_M * 0.5, route_length))
		var before_smooth_height := terrain._base_mesh_height_for_local_position(before_smooth)
		var after_smooth_height := terrain._base_mesh_height_for_local_position(after_smooth)
		var smooth_distance := before_smooth.distance_to(after_smooth)
		var longitudinal_40m_signed := rad_to_deg(atan((after_smooth_height - before_smooth_height) / maxf(smooth_distance, 0.001)))
		var edge_raw := rad_to_deg(atan((raw_heights[raw_heights.size() - 1] - raw_heights[0]) / (ROAD_HALF_WIDTH_M * 2.0)))
		var edge_final := rad_to_deg(atan((final_heights[final_heights.size() - 1] - final_heights[0]) / (ROAD_HALF_WIDTH_M * 2.0)))
		samples.append({
			"station_m": station,
			"raw_crossfall_signed_deg": raw_fit.signed_angle_deg,
			"raw_crossfall_abs_deg": absf(float(raw_fit.signed_angle_deg)),
			"raw_crossfall_percent": float(raw_fit.slope) * 100.0,
			"raw_edge_crossfall_signed_deg": edge_raw,
			"raw_local_max_deg": raw_fit.local_max_deg,
			"raw_profile_residual_m": raw_fit.max_residual_m,
			"raw_profile_r2": raw_fit.r_squared,
			"final_crossfall_signed_deg": final_fit.signed_angle_deg,
			"final_crossfall_abs_deg": absf(float(final_fit.signed_angle_deg)),
			"final_edge_crossfall_signed_deg": edge_final,
			"final_local_max_deg": final_fit.local_max_deg,
			"final_profile_residual_m": final_fit.max_residual_m,
			"longitudinal_signed_deg": longitudinal_signed,
			"longitudinal_abs_deg": absf(longitudinal_signed),
			"longitudinal_40m_signed_deg": longitudinal_40m_signed,
			"longitudinal_40m_abs_deg": absf(longitudinal_40m_signed),
			"center_raw_height_m": center_base_height,
			"centerline_height_delta_m": centerline_delta
		})
		station += STATION_STEP_M
		if samples.size() % 500 == 0:
			print("CROSSFALL V2: sampled %.0f / %.1f route metres." % [station, route_length])

	# The zero-correction corner window is permitted only where the unmodified
	# DEM cross-section itself remains below the 10 degree design threshold.
	var north_relief_raw_crossfall_peak := 0.0
	var north_relief_raw_local_peak := 0.0
	var corner_relief_raw_crossfall_peak := 0.0
	var corner_relief_raw_local_peak := 0.0
	for sample in samples:
		var sample_station := float(sample.station_m)
		if sample_station >= 1430.0 and sample_station <= 1442.0:
			north_relief_raw_crossfall_peak = maxf(north_relief_raw_crossfall_peak, float(sample.raw_crossfall_abs_deg))
			north_relief_raw_local_peak = maxf(north_relief_raw_local_peak, float(sample.raw_local_max_deg))
		var sample_station := float(sample.station_m)
		if sample_station >= 1595.0 and sample_station <= 1624.0:
			corner_relief_raw_crossfall_peak = maxf(corner_relief_raw_crossfall_peak, float(sample.raw_crossfall_abs_deg))
			corner_relief_raw_local_peak = maxf(corner_relief_raw_local_peak, float(sample.raw_local_max_deg))
	if north_relief_raw_crossfall_peak > CROSS_SLOPE_LIMIT_DEG or north_relief_raw_local_peak > CROSS_SLOPE_LIMIT_DEG:
		_fail("North tie-in relief would leave a raw cross-section above 10 degrees (edge %.2f, local %.2f)." % [north_relief_raw_crossfall_peak, north_relief_raw_local_peak])
		return
	if corner_relief_raw_crossfall_peak > CROSS_SLOPE_LIMIT_DEG or corner_relief_raw_local_peak > CROSS_SLOPE_LIMIT_DEG:
		_fail("Serpentine corner relief would leave a raw cross-section above 10 degrees (edge %.2f, local %.2f)." % [corner_relief_raw_crossfall_peak, corner_relief_raw_local_peak])
		return

	var max_centerline_grade_delta_20m_deg := 0.0
	var max_centerline_grade_delta_40m_deg := 0.0
	for sample_index in range(samples.size()):
		var sample_a: Dictionary = samples[sample_index]
		for baseline_m in [20, 40]:
			var sample_b_index := mini(sample_index + baseline_m, samples.size() - 1)
			var sample_b: Dictionary = samples[sample_b_index]
			var station_delta := float(sample_b.station_m) - float(sample_a.station_m)
			if station_delta <= 0.0:
				continue
			var correction_delta := float(sample_b.centerline_height_delta_m) - float(sample_a.centerline_height_delta_m)
			var grade_delta_deg := absf(rad_to_deg(atan(correction_delta / station_delta)))
			if baseline_m == 20:
				max_centerline_grade_delta_20m_deg = maxf(max_centerline_grade_delta_20m_deg, grade_delta_deg)
			else:
				max_centerline_grade_delta_40m_deg = maxf(max_centerline_grade_delta_40m_deg, grade_delta_deg)

	var crossfall_intervals := _extract_intervals(samples, "raw_crossfall_abs_deg", "raw_crossfall_signed_deg", "final_crossfall_abs_deg", CROSS_SLOPE_LIMIT_DEG)
	var remaining_intervals := _extract_intervals(samples, "final_crossfall_abs_deg", "final_crossfall_signed_deg", "", CROSS_SLOPE_LIMIT_DEG)
	var local_profile_intervals := _extract_intervals(samples, "raw_local_max_deg", "raw_crossfall_signed_deg", "final_local_max_deg", CROSS_SLOPE_LIMIT_DEG)
	var final_local_profile_intervals := _extract_intervals(samples, "final_local_max_deg", "final_crossfall_signed_deg", "", CROSS_SLOPE_LIMIT_DEG)
	var max_unfiltered_local_spike_peak_deg := 0.0
	for interval in final_local_profile_intervals:
		max_unfiltered_local_spike_peak_deg = maxf(max_unfiltered_local_spike_peak_deg, float(interval.get("peak_deg", 0.0)))
		if float(interval.get("peak_deg", 0.0)) > 12.0:
			_fail("Severe isolated final local-profile spike exceeds 12 degrees at %.1f m (%.2f degrees)." % [float(interval.get("peak_station_m", 0.0)), float(interval.get("peak_deg", 0.0))])
			return
	var filtered_samples := _median_filter_samples(samples, "final_local_max_deg", LOCAL_PROFILE_MEDIAN_WINDOW_STATIONS, "final_local_max_median_deg")
	var persistent_local_intervals := _extract_intervals(filtered_samples, "final_local_max_median_deg", "final_crossfall_signed_deg", "", CROSS_SLOPE_LIMIT_DEG)
	var longitudinal_intervals := _extract_intervals(samples, "longitudinal_abs_deg", "", "", CROSS_SLOPE_LIMIT_DEG)
	var longitudinal_40m_intervals := _extract_intervals(samples, "longitudinal_40m_abs_deg", "", "", CROSS_SLOPE_LIMIT_DEG)

	# Evaluate all sustained residuals uniformly across the complete route.
	var planning_issues: Array[Dictionary] = []
	var short_crossfall_spikes: Array[Dictionary] = []
	for interval in remaining_intervals:
		var issue: Dictionary = interval.duplicate(true)
		issue.issue_type = "crossfall"
		if float(issue.length_m) < LOCAL_PROFILE_MIN_PERSISTENCE_M:
			short_crossfall_spikes.append(issue)
		else:
			planning_issues.append(issue)
	var short_local_spikes: Array[Dictionary] = []
	for interval in persistent_local_intervals:
		var issue: Dictionary = interval.duplicate(true)
		issue.issue_type = "local_profile"
		if float(issue.length_m) < LOCAL_PROFILE_MIN_PERSISTENCE_M:
			short_local_spikes.append(issue)
		else:
			planning_issues.append(issue)

	# Plan from the union of persistent local-profile defects and residual
	# full-width crossfall. Single-station lateral spikes are reported, not
	# automatically converted into long earthworks.
	var envelopes := _build_transition_envelopes(planning_issues, route_length)
	var merged_envelopes := _merge_envelopes(envelopes)
	var raw_total := _sum_interval_lengths(crossfall_intervals)
	var remaining_total := _sum_interval_lengths(remaining_intervals)
	var persistent_local_total := _sum_interval_lengths(persistent_local_intervals)
	var transition_total := _sum_interval_lengths(merged_envelopes)
	var longitudinal_total := _sum_interval_lengths(longitudinal_intervals)
	var longitudinal_40m_total := _sum_interval_lengths(longitudinal_40m_intervals)
	var local_total := _sum_interval_lengths(local_profile_intervals)
	var final_local_total := _sum_interval_lengths(final_local_profile_intervals)
	var raw_max := _maximum_sample(samples, "raw_crossfall_abs_deg")
	var final_max := _maximum_sample(samples, "final_crossfall_abs_deg")
	var local_max := _maximum_sample(samples, "raw_local_max_deg")
	var longitudinal_max := _maximum_sample(samples, "longitudinal_abs_deg")
	var longitudinal_40m_max := _maximum_sample(samples, "longitudinal_40m_abs_deg")
	var direction_reversals := _count_direction_reversals(samples, crossfall_intervals)

	var report := {
		"schema": "nakhodka-crossfall-survey-v2",
		"geometry_modified": false,
		"runtime_crossfall_correction_enabled": true,
		"north_tie_in_relief_raw_crossfall_peak_deg": north_relief_raw_crossfall_peak,
		"north_tie_in_relief_raw_local_peak_deg": north_relief_raw_local_peak,
		"serpentine_corner_relief_raw_crossfall_peak_deg": corner_relief_raw_crossfall_peak,
		"serpentine_corner_relief_raw_local_peak_deg": corner_relief_raw_local_peak,
		"max_unfiltered_local_profile_spike_peak_deg": max_unfiltered_local_spike_peak_deg,
		"centerline_profile_delta_max_m": max_centerline_delta_m,
		"centerline_longitudinal_grade_delta_max_deg_20m": max_centerline_grade_delta_20m_deg,
		"centerline_longitudinal_grade_delta_max_deg_40m": max_centerline_grade_delta_40m_deg,
		"centerline_preservation_tolerance_m": 0.01,
		"centerline_grade_delta_tolerance_deg": 0.03,
		"crossfall_correction_contract": {
			"new_residual_sections_above_10_deg": required_sections.keys(),
			"north_tie_in_relief_m": [1425.0, 1446.0],
			"north_tie_in_relief_safe_window_m": [1430.0, 1442.0],
			"north_tie_in_relief_window_safe": north_relief_raw_crossfall_peak <= CROSS_SLOPE_LIMIT_DEG and north_relief_raw_local_peak <= CROSS_SLOPE_LIMIT_DEG,
			"zone_3_drainage_reversal_m": [1590.0, 1620.0],
			"zone_3_corner_relief_m": [1585.0, 1632.0],
			"zone_3_corner_relief_safe_window_m": [1595.0, 1624.0],
			"zone_3_corner_relief_window_safe": corner_relief_raw_crossfall_peak <= CROSS_SLOPE_LIMIT_DEG and corner_relief_raw_local_peak <= CROSS_SLOPE_LIMIT_DEG,
			"centerline_profile_preserved": max_centerline_delta_m <= 0.01,
			"centerline_longitudinal_grade_preserved": max_centerline_grade_delta_20m_deg <= 0.03 and max_centerline_grade_delta_40m_deg <= 0.03
		},
		"route_length_m": route_length,
		"station_step_m": STATION_STEP_M,
		"road_width_m": ROAD_HALF_WIDTH_M * 2.0,
		"cross_section_step_m": LATERAL_STEP_M,
		"crossfall_threshold_deg": CROSS_SLOPE_LIMIT_DEG,
		"target_crossfall_ratio_for_planning_only": TARGET_CROSS_SLOPE_RATIO,
		"transition_model": "quintic smootherstep: 6t^5 - 15t^4 + 10t^3; zero slope and curvature at both ends",
		"transition_rate_limit_percent_points_per_m": MAX_CROSS_SLOPE_CHANGE_PERCENT_PER_M,
		"longitudinal_grade_baselines_m": [LONGITUDINAL_BASELINE_M, LONGITUDINAL_CHECK_BASELINE_M],
		"local_profile_persistence_window_m": LOCAL_PROFILE_MEDIAN_WINDOW_STATIONS,
		"raw_crossfall_over_10_intervals": crossfall_intervals,
		"remaining_final_crossfall_over_10_intervals": remaining_intervals,
		"raw_local_profile_over_10_intervals": local_profile_intervals,
		"remaining_final_local_profile_over_10_intervals_unfiltered": final_local_profile_intervals,
		"remaining_final_local_profile_over_10_intervals_persistent": persistent_local_intervals,
		"short_local_profile_spikes_review_only": short_local_spikes,
		"short_crossfall_spikes_review_only": short_crossfall_spikes,
		"raw_longitudinal_over_10_intervals_20m_report_only": longitudinal_intervals,
		"raw_longitudinal_over_10_intervals_40m_report_only": longitudinal_40m_intervals,
		"planning_issues": planning_issues,
		"transition_envelopes": envelopes,
		"merged_engineering_work_zones": merged_envelopes,
		"direction_reversal_stations_m": direction_reversals,
		"summary": {
			"raw_crossfall_over_10_m": raw_total,
			"remaining_final_crossfall_over_10_m": remaining_total,
			"proposed_work_zone_m_including_transitions": transition_total,
			"raw_longitudinal_over_10_m_20m_report_only": longitudinal_total,
			"raw_longitudinal_over_10_m_40m_report_only": longitudinal_40m_total,
			"raw_local_profile_over_10_m_report_only": local_total,
			"remaining_final_local_profile_over_10_m_unfiltered": final_local_total,
			"remaining_final_local_profile_over_10_m_persistent": persistent_local_total,
			"short_local_spike_count_review_only": short_local_spikes.size(),
			"short_crossfall_spike_count_review_only": short_crossfall_spikes.size(),
			"raw_crossfall_peak_deg": raw_max.value,
			"raw_crossfall_peak_station_m": raw_max.station,
			"current_final_crossfall_peak_deg": final_max.value,
			"current_final_crossfall_peak_station_m": final_max.station,
			"raw_local_profile_peak_deg": local_max.value,
			"raw_local_profile_peak_station_m": local_max.station,
			"raw_longitudinal_peak_deg_20m": longitudinal_max.value,
			"raw_longitudinal_peak_station_m_20m": longitudinal_max.station,
			"raw_longitudinal_peak_deg_40m": longitudinal_40m_max.value,
			"raw_longitudinal_peak_station_m_40m": longitudinal_40m_max.station,
			"crossfall_direction_reversal_count": direction_reversals.size(),
			"centerline_profile_delta_max_m": max_centerline_delta_m,
			"centerline_longitudinal_grade_delta_max_deg_20m": max_centerline_grade_delta_20m_deg,
			"centerline_longitudinal_grade_delta_max_deg_40m": max_centerline_grade_delta_40m_deg
		},
		"samples": filtered_samples
	}
	var file := FileAccess.open(REPORT_PATH, FileAccess.WRITE)
	if file == null:
		_fail("Could not write report: " + REPORT_PATH)
		return
	file.store_string(JSON.stringify(report, "\t"))
	file.close()

	if not planning_issues.is_empty():
		_fail("Sustained crossfall/local-profile defects above 10 degrees remain on the continuous route: %d unresolved intervals." % planning_issues.size())
		return
	if max_centerline_delta_m > 0.01 or max_centerline_grade_delta_20m_deg > 0.03 or max_centerline_grade_delta_40m_deg > 0.03:
		_fail("Centerline preservation tolerance exceeded: max height delta %.4f m; 20 m grade delta %.4f deg; 40 m grade delta %.4f deg." % [max_centerline_delta_m, max_centerline_grade_delta_20m_deg, max_centerline_grade_delta_40m_deg])
		return
	print("CROSSFALL CORRECTION CONTRACT OK: sustained >10 degree residuals cleared over the continuous full route; centerline max height delta %.6f m; 20 m grade delta %.4f deg; 40 m grade delta %.4f deg." % [max_centerline_delta_m, max_centerline_grade_delta_20m_deg, max_centerline_grade_delta_40m_deg])
	print("CROSSFALL V2 SUMMARY: route %.1f m; stations %d; raw crossfall >10 deg %.2f m in %d intervals." % [route_length, samples.size(), raw_total, crossfall_intervals.size()])
	print("CROSSFALL V2 REMAINING: final surface >10 deg %.2f m in %d intervals." % [remaining_total, remaining_intervals.size()])
	print("CROSSFALL V2 WORK PLAN: %.2f m total envelope including smooth transitions, grouped into %d scheduling envelopes along one continuous route." % [transition_total, merged_envelopes.size()])
	print("CROSSFALL V2 LONGITUDINAL: 20 m baseline >10 deg %.2f m in %d intervals; 40 m cross-check %.2f m in %d intervals (report only; no correction)." % [longitudinal_total, longitudinal_intervals.size(), longitudinal_40m_total, longitudinal_40m_intervals.size()])
	print("CROSSFALL V2 LOCAL PROFILE: raw adjacent faces >10 deg %.2f m; persistent current-final defects %.2f m in %d intervals; short spikes=%d." % [local_total, persistent_local_total, persistent_local_intervals.size(), short_local_spikes.size()])
	print("CROSSFALL V2 PEAKS: raw crossfall %.2f deg at %.1f m; current final %.2f deg at %.1f m; local %.2f deg at %.1f m; longitudinal %.2f deg at %.1f m." % [
		raw_max.value, raw_max.station, final_max.value, final_max.station,
		local_max.value, local_max.station, longitudinal_max.value, longitudinal_max.station
	])
	print("CROSSFALL V2 LONGITUDINAL PEAK CROSS-CHECK: 40 m baseline %.2f deg at %.1f m." % [longitudinal_40m_max.value, longitudinal_40m_max.station])
	for interval in crossfall_intervals:
		print("CROSSFALL V2 RAW ZONE: %.2f-%.2f m length %.2f m peak %.2f deg at %.2f m; current final peak %.2f deg; direction reversals %d; sign %s." % [
			interval.start_m, interval.end_m, interval.length_m, interval.peak_deg,
			interval.peak_station_m, interval.final_peak_deg, interval.direction_reversals, interval.drainage_side
		])
	for zone in merged_envelopes:
		print("CROSSFALL V2 WORK ZONE: %.2f-%.2f m length %.2f m; transition-in %.1f m; transition-out %.1f m; drainage review=%s." % [
			zone.start_m, zone.end_m, zone.length_m, zone.transition_in_m,
			zone.transition_out_m, str(zone.drainage_review_required)
		])
	print("CROSSFALL V2 REPORT: " + REPORT_PATH)
	print("CROSSFALL V2 READ-ONLY PASS.")
	quit(0)

func _median_filter_samples(samples: Array[Dictionary], metric_key: String, window_size: int, output_key: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var radius := int(floor(float(window_size) * 0.5))
	for i in range(samples.size()):
		var values: Array[float] = []
		for j in range(maxi(0, i - radius), mini(samples.size(), i + radius + 1)):
			values.append(float(samples[j][metric_key]))
		values.sort()
		var median_index := int(floor(float(values.size()) * 0.5))
		var median_value := values[median_index]
		var sample_copy: Dictionary = samples[i].duplicate(true)
		sample_copy[output_key] = median_value
		result.append(sample_copy)
	return result

func _overlaps_interval(start_m: float, end_m: float, guard_start_m: float, guard_end_m: float) -> bool:
	return end_m >= guard_start_m and start_m <= guard_end_m

func _fit_cross_section(offsets: PackedFloat32Array, heights: PackedFloat32Array) -> Dictionary:
	var count := float(offsets.size())
	var mean_x := 0.0
	var mean_y := 0.0
	for i in range(offsets.size()):
		mean_x += offsets[i]
		mean_y += heights[i]
	mean_x /= count
	mean_y /= count
	var covariance := 0.0
	var variance_x := 0.0
	var variance_y := 0.0
	for i in range(offsets.size()):
		covariance += (offsets[i] - mean_x) * (heights[i] - mean_y)
		variance_x += pow(offsets[i] - mean_x, 2.0)
		variance_y += pow(heights[i] - mean_y, 2.0)
	var slope := covariance / maxf(variance_x, 0.000001)
	var residual_max := 0.0
	for i in range(offsets.size()):
		residual_max = maxf(residual_max, absf(heights[i] - (mean_y + slope * (offsets[i] - mean_x))))
	var local_max := 0.0
	for i in range(heights.size() - 1):
		local_max = maxf(local_max, rad_to_deg(atan(absf(heights[i + 1] - heights[i]) / LATERAL_STEP_M)))
	var r_squared := 1.0
	if variance_y > 0.000001:
		r_squared = clampf((covariance * covariance) / maxf(variance_x * variance_y, 0.000001), 0.0, 1.0)
	return {
		"slope": slope,
		"signed_angle_deg": rad_to_deg(atan(slope)),
		"local_max_deg": local_max,
		"max_residual_m": residual_max,
		"r_squared": r_squared
	}

func _extract_intervals(samples: Array[Dictionary], metric_key: String, signed_key: String, final_key: String, threshold: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if samples.is_empty():
		return result
	var active := false
	var current: Dictionary = {}
	for i in range(samples.size()):
		var sample: Dictionary = samples[i]
		var station := float(sample.station_m)
		var value := float(sample[metric_key])
		var over := value > threshold
		if over and not active:
			var start_m := station
			if i > 0:
				var prev_value := float(samples[i - 1][metric_key])
				var fraction := (threshold - prev_value) / maxf(value - prev_value, 0.000001)
				start_m = lerpf(float(samples[i - 1].station_m), station, clampf(fraction, 0.0, 1.0))
			current = {
				"start_m": start_m, "end_m": station,
				"peak_deg": value, "peak_station_m": station,
				"final_peak_deg": float(sample.get(final_key, 0.0)) if not final_key.is_empty() else 0.0,
				"direction_reversals": 0,
				"last_direction": 0,
				"drainage_side": "undetermined"
			}
			active = true
		if over and active:
			if value > float(current.peak_deg):
				current.peak_deg = value
				current.peak_station_m = station
			if not final_key.is_empty():
				current.final_peak_deg = maxf(float(current.final_peak_deg), float(sample[final_key]))
			if not signed_key.is_empty():
				var signed_value := float(sample[signed_key])
				var direction := 1 if signed_value > 2.0 else (-1 if signed_value < -2.0 else 0)
				if direction != 0:
					if int(current.last_direction) != 0 and direction != int(current.last_direction):
						current.direction_reversals = int(current.direction_reversals) + 1
					current.last_direction = direction
		if not over and active:
			var prev_value := float(samples[i - 1][metric_key]) if i > 0 else threshold
			var end_m := station
			if i > 0:
				var fraction := (threshold - prev_value) / minf(value - prev_value, -0.000001)
				end_m = lerpf(float(samples[i - 1].station_m), station, clampf(fraction, 0.0, 1.0))
			current.end_m = end_m
			current.length_m = maxf(end_m - float(current.start_m), 0.0)
			var sign_value := float(current.get("last_direction", 0))
			current.drainage_side = "left" if sign_value > 0.0 else ("right" if sign_value < 0.0 else "undetermined")
			result.append(current)
			active = false
	if active:
		current.end_m = float(samples[samples.size() - 1].station_m)
		current.length_m = maxf(float(current.end_m) - float(current.start_m), 0.0)
		var sign_value := float(current.get("last_direction", 0))
		current.drainage_side = "left" if sign_value > 0.0 else ("right" if sign_value < 0.0 else "undetermined")
		result.append(current)
	return result

func _build_transition_envelopes(intervals: Array[Dictionary], route_length: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for interval in intervals:
		var peak_ratio := tan(deg_to_rad(float(interval.peak_deg)))
		var delta_percent := absf(peak_ratio - TARGET_CROSS_SLOPE_RATIO) * 100.0
		var needed := maxf(MIN_TRANSITION_LENGTH_M, delta_percent / MAX_CROSS_SLOPE_CHANGE_PERCENT_PER_M)
		var transition_length: float = ceil(needed / TRANSITION_ROUNDING_M) * TRANSITION_ROUNDING_M
		var start_m := maxf(0.0, float(interval.start_m) - transition_length)
		var end_m := minf(route_length, float(interval.end_m) + transition_length)
		result.append({
			"start_m": start_m,
			"end_m": end_m,
			"length_m": end_m - start_m,
			"raw_start_m": interval.start_m,
			"raw_end_m": interval.end_m,
			"transition_in_m": minf(transition_length, float(interval.start_m)),
			"transition_out_m": minf(transition_length, route_length - float(interval.end_m)),
			"transition_function": "6t^5 - 15t^4 + 10t^3",
			"transition_length_each_end_m": transition_length,
			"issue_type": str(interval.get("issue_type", "crossfall")),
			"issue_types": [str(interval.get("issue_type", "crossfall"))],
			"drainage_side": interval.drainage_side,
			"drainage_sides": [interval.drainage_side],
			"drainage_direction_conflict": false,
			"drainage_review_required": int(interval.direction_reversals) > 0
		})
	return result

func _merge_envelopes(envelopes: Array[Dictionary]) -> Array[Dictionary]:
	var sorted := envelopes.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.start_m) < float(b.start_m))
	var merged: Array[Dictionary] = []
	for zone in sorted:
		if merged.is_empty():
			merged.append(zone.duplicate(true))
			continue
		var last: Dictionary = merged[merged.size() - 1]
		if float(zone.start_m) <= float(last.end_m):
			last.end_m = maxf(float(last.end_m), float(zone.end_m))
			last.length_m = float(last.end_m) - float(last.start_m)
			last.raw_start_m = minf(float(last.raw_start_m), float(zone.raw_start_m))
			last.raw_end_m = maxf(float(last.raw_end_m), float(zone.raw_end_m))
			last.transition_in_m = maxf(float(last.raw_start_m) - float(last.start_m), 0.0)
			last.transition_out_m = maxf(float(last.end_m) - float(last.raw_end_m), 0.0)
			var side_conflict := str(zone.drainage_side) != str(last.drainage_side)
			last.drainage_direction_conflict = bool(last.get("drainage_direction_conflict", false)) or side_conflict
			last.drainage_review_required = bool(last.drainage_review_required) or bool(zone.drainage_review_required) or side_conflict
			var sides: Array = last.get("drainage_sides", [last.drainage_side])
			if not sides.has(zone.drainage_side):
				sides.append(zone.drainage_side)
			last.drainage_sides = sides
			var issue_types: Array = last.get("issue_types", [last.get("issue_type", "crossfall")])
			for issue_type in zone.get("issue_types", [zone.get("issue_type", "crossfall")]):
				if not issue_types.has(issue_type):
					issue_types.append(issue_type)
			last.issue_types = issue_types
			merged[merged.size() - 1] = last
		else:
			var fresh: Dictionary = zone.duplicate(true)
			fresh.drainage_direction_conflict = false
			fresh.drainage_sides = [fresh.drainage_side]
			fresh.issue_types = [fresh.get("issue_type", "crossfall")]
			merged.append(fresh)
	return merged

func _count_direction_reversals(samples: Array[Dictionary], intervals: Array[Dictionary]) -> Array[float]:
	var stations: Array[float] = []
	for interval in intervals:
		var previous := 0
		for sample in samples:
			var station := float(sample.station_m)
			if station < float(interval.start_m) or station > float(interval.end_m):
				continue
			var value := float(sample.raw_crossfall_signed_deg)
			var direction := 1 if value > 2.0 else (-1 if value < -2.0 else 0)
			if direction != 0:
				if previous != 0 and direction != previous:
					stations.append(station)
				previous = direction
	return stations

func _maximum_sample(samples: Array[Dictionary], key: String) -> Dictionary:
	var best := {"value": 0.0, "station": 0.0}
	for sample in samples:
		var value := float(sample[key])
		if value > float(best.value):
			best = {"value": value, "station": float(sample.station_m)}
	return best

func _sum_interval_lengths(intervals: Array[Dictionary]) -> float:
	var total := 0.0
	for interval in intervals:
		total += float(interval.length_m)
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
	push_error("CROSSFALL V2 FAILED: " + message)
	quit(1)
