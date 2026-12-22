extends RefCounted
class_name TerrainBuilder

const TILE_ZOOM := 15
const TILE_SIZE := 256
const TILE_X_MIN := 28472
const TILE_X_MAX := 28476
const TILE_Y_MIN := 12066
const TILE_Y_MAX := 12068
const PIXEL_STEP := 4
const EARTH_CIRCUMFERENCE := 2.0 * PI * 6378137.0
const DEM_DIR := "res://data/dem"
# The cement-plant descent is real, but the coarse DEM concentrates too much
# elevation change into a short stretch. Smooth only the road corridor here.
const GRADE_SMOOTHING_CENTER_M := 2785.0
const GRADE_SMOOTHING_SAMPLE_STEP_M := 5.0
const GRADE_SMOOTHING_PROFILE_HALF_RANGE_M := 220.0
const GRADE_SMOOTHING_GAUSSIAN_SIGMA_M := 40.0
const GRADE_SMOOTHING_KERNEL_RADIUS_M := 120.0
const GRADE_SMOOTHING_FULL_WEIGHT_RADIUS_M := 100.0
const GRADE_SMOOTHING_FADE_RADIUS_M := 200.0
const GRADE_SMOOTHING_LATERAL_FULL_M := 6.0
const GRADE_SMOOTHING_LATERAL_FADE_M := 20.0

# Unified route-wide crossfall correction parameters. Station intervals below schedule where surveyed crossfall needs correction; they are not separate road segments.
const CROSSFALL_ROAD_HALF_WIDTH_M := 3.0
const CROSSFALL_OUTER_BLEND_WIDTH_M := 18.0
const CROSSFALL_TARGET_RATIO := 0.02
const CROSSFALL_CELL_SUBDIVISIONS := 32
const CROSSFALL_REFINE_MARGIN_M := 22.0

var _tiles: Dictionary = {}
# Terrarium elevations are decoded once into compact float arrays. Road and
# shoulder mesh generation samples the same DEM pixels millions of times;
# avoiding Image.get_pixel() in that hot path keeps every sampled height exact
# while substantially reducing GDScript/engine-call overhead.
var _height_tiles: Dictionary = {}
# Row-major tile array for the hot DEM sampling path; avoids constructing
# Vector2i keys and hashing a Dictionary entry for every sampled corner.
var _height_tile_data: Array[PackedFloat32Array] = []
# Cached final terrain-mesh vertex heights. Road and shoulder sampling hits this
# grid millions of times; using it avoids four DEM tile lookups and grade-index
# queries per sample while preserving the exact piecewise-triangle surface.
var _mesh_height_grid := PackedFloat64Array()
var _mesh_grid_columns := 0
var _mesh_grid_rows := 0
var _mesh_grid_start_x := 0.0
var _mesh_grid_start_y := 0.0
var _mesh_grid_end_x := 0.0
var _mesh_grid_end_y := 0.0
var _origin_pixel := Vector2.ZERO
var _pixel_scale := float((1 << TILE_ZOOM) * TILE_SIZE) / EARTH_CIRCUMFERENCE
var _ground_scale := 1.0
var _base_height := 0.0
var _min_height := INF
var _max_height := -INF
var _grade_smoothing_route_points := PackedVector3Array()
var _grade_smoothing_segment_starts := PackedVector3Array()
var _grade_smoothing_segment_ends := PackedVector3Array()
var _grade_smoothing_segment_distances := PackedFloat32Array()
var _grade_smoothing_segment_lengths := PackedFloat32Array()
# Spatial hash for the short cement-plant grade-correction corridor.
# Queries inspect only segments whose expanded bounds touch the local 32 m cell.
var _grade_smoothing_segment_spatial_index: Dictionary = {}
const GRADE_SEGMENT_INDEX_CELL_SIZE := 32.0
var _grade_smoothing_distances := PackedFloat32Array()
var _grade_smoothing_corrections := PackedFloat32Array()
var _grade_smoothing_ready := false
var _stone_texture_cache: Texture2D
var _grade_smoothing_min_x := INF
var _grade_smoothing_max_x := -INF
var _grade_smoothing_min_z := INF
var _grade_smoothing_max_z := -INF
var _factory_cut_fill_enabled := false
var _factory_cut_fill_sections: Array[Dictionary] = []
var _factory_cut_fill_segment_starts := PackedVector3Array()
var _factory_cut_fill_segment_ends := PackedVector3Array()
var _factory_cut_fill_segment_distances := PackedFloat32Array()
var _factory_cut_fill_segment_lengths := PackedFloat32Array()
var _factory_cut_fill_segment_spatial_index: Dictionary = {}
var _factory_cut_fill_corner_stations := PackedFloat32Array()
var _factory_cut_fill_corner_positions := PackedVector3Array()
var _factory_cut_fill_corner_tangents := PackedVector3Array()
var _factory_cut_fill_corner_vertex_indices := PackedInt32Array()
var _factory_cut_fill_refined_heights: Dictionary = {}
var _factory_cut_fill_min_x := INF
var _factory_cut_fill_max_x := -INF
var _factory_cut_fill_min_z := INF
var _factory_cut_fill_max_z := -INF

func build(route_origin_lon: float, route_origin_lat: float, parent: Node, route_points: PackedVector3Array = PackedVector3Array()) -> Dictionary:
	var stage_started_msec := Time.get_ticks_msec()
	_tiles.clear()
	_height_tiles.clear()
	_height_tile_data.clear()
	_mesh_height_grid.clear()
	_factory_cut_fill_refined_heights.clear()
	_mesh_grid_columns = 0
	_mesh_grid_rows = 0
	_ground_scale = cos(deg_to_rad(clampf(route_origin_lat, -85.0, 85.0)))
	_origin_pixel = _geo_to_global_pixel(route_origin_lon, route_origin_lat)

	# Runtime is strictly offline: every required tile must be bundled in the PCK/APK.
	for tile_y in range(TILE_Y_MIN, TILE_Y_MAX + 1):
		for tile_x in range(TILE_X_MIN, TILE_X_MAX + 1):
			var key := Vector2i(tile_x, tile_y)
			var path := "%s/%d_%d_%d.png" % [DEM_DIR, TILE_ZOOM, tile_x, tile_y]
			if not ResourceLoader.exists(path):
				return {"ok": false, "error": "Отсутствует локальный DEM: " + path}
			# Load through Godot's import pipeline so the DEM remains available in exported PCK/APK.
			var texture := ResourceLoader.load(path) as Texture2D
			if texture == null:
				return {"ok": false, "error": "Не удалось загрузить импортированный локальный DEM: " + path}
			var image := texture.get_image()
			if image == null or image.is_empty():
				return {"ok": false, "error": "Импортированный DEM пуст: " + path}
			if image.get_width() != TILE_SIZE or image.get_height() != TILE_SIZE:
				return {"ok": false, "error": "Неверный размер DEM-тайла (ожидается 256x256): " + path}
			_tiles[key] = image
			# Decode the 256x256 Terrarium tile into a flat float array once.
			# RGBA8 conversion preserves the original 8-bit channel values exactly.
			image.convert(Image.FORMAT_RGBA8)
			var pixel_bytes: PackedByteArray = image.get_data()
			var elevations := PackedFloat32Array()
			elevations.resize(TILE_SIZE * TILE_SIZE)
			for pixel_index in range(elevations.size()):
				var byte_index := pixel_index * 4
				elevations[pixel_index] = (
					float(pixel_bytes[byte_index]) * 256.0 +
					float(pixel_bytes[byte_index + 1]) +
					float(pixel_bytes[byte_index + 2]) / 256.0 - 32768.0
				)
			_height_tiles[key] = elevations
			_height_tile_data.append(elevations)

	print("STARTUP: DEM TILE LOAD + DECODE: %.2f s (%d tiles)" % [float(Time.get_ticks_msec() - stage_started_msec) / 1000.0, _tiles.size()])
	stage_started_msec = Time.get_ticks_msec()
	var min_px := TILE_X_MIN * TILE_SIZE
	var max_px := (TILE_X_MAX + 1) * TILE_SIZE - 1
	var min_py := TILE_Y_MIN * TILE_SIZE
	var max_py := (TILE_Y_MAX + 1) * TILE_SIZE - 1
	var scan_row := 0
	for py in range(min_py, max_py + 1, PIXEL_STEP):
		for px in range(min_px, max_px + 1, PIXEL_STEP):
			var h := _height_at_global_pixel(px, py)
			_min_height = minf(_min_height, h)
			_max_height = maxf(_max_height, h)
		scan_row += 1
		if scan_row % 16 == 0:
			await parent.get_tree().process_frame
	print("STARTUP: DEM MIN/MAX SCAN: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	if not is_finite(_min_height) or not is_finite(_max_height) or _max_height - _min_height < 0.5:
		return {"ok": false, "error": "DEM содержит недостоверный диапазон высот"}
	_base_height = _min_height
	stage_started_msec = Time.get_ticks_msec()
	_configure_cement_plant_grade_smoothing(route_points)
	_configure_factory_cut_fill(route_points)
	print("STARTUP: DEM GRADE SMOOTHING SETUP: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))

	stage_started_msec = Time.get_ticks_msec()
	var mesh_instance := await _create_mesh(parent)
	print("STARTUP: DEM TERRAIN MESH: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	mesh_instance.name = "DEM_Terrain_15_Offline"
	var material_started_msec := Time.get_ticks_msec()
	var material := ShaderMaterial.new()
	material.shader = _create_terrain_blend_shader()
	var grass_texture_started_msec := Time.get_ticks_msec()
	var grass_texture := _create_grass_ground_texture()
	print("STARTUP: GRASS TEXTURE GENERATION: %.2f s" % (float(Time.get_ticks_msec() - grass_texture_started_msec) / 1000.0))
	var stone_texture_started_msec := Time.get_ticks_msec()
	var stone_texture := get_stone_texture()
	print("STARTUP: STONE TEXTURE GENERATION: %.2f s" % (float(Time.get_ticks_msec() - stone_texture_started_msec) / 1000.0))
	material.set_shader_parameter("grass_texture", grass_texture)
	material.set_shader_parameter("stone_texture", stone_texture)
	material.set_shader_parameter("texture_scale", 0.42)
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)
	print("STARTUP: TERRAIN MATERIAL SETUP: %.2f s" % (float(Time.get_ticks_msec() - material_started_msec) / 1000.0))

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "DEM_Terrain_Collision"
	var collision := CollisionShape3D.new()
	var collision_started_msec := Time.get_ticks_msec()
	var terrain_shape := mesh_instance.mesh.create_trimesh_shape() as ConcavePolygonShape3D
	print("STARTUP: DEM COLLISION SHAPE: %.2f s" % (float(Time.get_ticks_msec() - collision_started_msec) / 1000.0))
	if terrain_shape != null:
		terrain_shape.backface_collision = true
	collision.shape = terrain_shape
	terrain_body.collision_layer = 1
	terrain_body.collision_mask = 3
	terrain_body.add_to_group("Dirt")
	terrain_body.add_child(collision)
	parent.add_child(terrain_body)

	return {
		"ok": true,
		"mesh": mesh_instance,
		"min_height": _min_height,
		"max_height": _max_height,
		"base_height": _base_height,
		"offline": true,
		"tile_count": _tiles.size()
	}

func height_for_local_position(local_position: Vector3) -> float:
	var px := _origin_pixel.x + local_position.x * _pixel_scale / _ground_scale
	var py := _origin_pixel.y + local_position.z * _pixel_scale / _ground_scale
	var base_height := _height_at_global_pixel(px, py) - _base_height + _grade_correction_for_local_position(local_position)
	return _factory_cut_fill_height(local_position, base_height)

## Samples the exact piecewise-triangle surface used by the rendered/collidable DEM mesh.
## This keeps the road and vehicle spawn heights aligned with the coarse terrain mesh,
## rather than with the higher-resolution raw DEM samples.
func mesh_height_for_local_position(local_position: Vector3) -> float:
	var base_height := _base_mesh_height_for_local_position(local_position)
	if not _factory_cut_fill_enabled or _factory_cut_fill_refined_heights.is_empty():
		return base_height
	var px := clampf(_origin_pixel.x + local_position.x * _pixel_scale / _ground_scale, _mesh_grid_start_x, _mesh_grid_end_x)
	var py := clampf(_origin_pixel.y + local_position.z * _pixel_scale / _ground_scale, _mesh_grid_start_y, _mesh_grid_end_y)
	var column := clampi(floori((px - _mesh_grid_start_x) / float(PIXEL_STEP)), 0, _mesh_grid_columns - 2)
	var row := clampi(floori((py - _mesh_grid_start_y) / float(PIXEL_STEP)), 0, _mesh_grid_rows - 2)
	var refined_heights: PackedFloat32Array = _factory_cut_fill_refined_heights.get(Vector2i(column, row), PackedFloat32Array())
	if refined_heights.is_empty():
		# Unrefined cells are rendered with the base mesh triangles. Applying
		# the engineered height here would make road sampling disagree with the
		# visible/collidable terrain surface at refined-cell boundaries.
		return base_height
	var x0 := _mesh_grid_start_x + float(column * PIXEL_STEP)
	var x1 := minf(x0 + float(PIXEL_STEP), _mesh_grid_end_x)
	var y0 := _mesh_grid_start_y + float(row * PIXEL_STEP)
	var y1 := minf(y0 + float(PIXEL_STEP), _mesh_grid_end_y)
	var fx := clampf((px - x0) / maxf(x1 - x0, 0.001), 0.0, 1.0)
	var fy := clampf((py - y0) / maxf(y1 - y0, 0.001), 0.0, 1.0)
	var subdivisions := CROSSFALL_CELL_SUBDIVISIONS
	var sub_x := minf(fx * float(subdivisions), float(subdivisions) - 0.0001)
	var sub_y := minf(fy * float(subdivisions), float(subdivisions) - 0.0001)
	var cell_x := clampi(floori(sub_x), 0, subdivisions - 1)
	var cell_y := clampi(floori(sub_y), 0, subdivisions - 1)
	var tx := sub_x - float(cell_x)
	var ty := sub_y - float(cell_y)
	var row_width := subdivisions + 1
	var h00 := refined_heights[cell_y * row_width + cell_x]
	var h10 := refined_heights[cell_y * row_width + cell_x + 1]
	var h01 := refined_heights[(cell_y + 1) * row_width + cell_x]
	var h11 := refined_heights[(cell_y + 1) * row_width + cell_x + 1]
	if tx + ty <= 1.0:
		return h00 + ty * (h01 - h00) + tx * (h10 - h00)
	return h11 + (1.0 - ty) * (h10 - h11) + (1.0 - tx) * (h01 - h11)


func _base_mesh_height_for_local_position(local_position: Vector3) -> float:
	if _mesh_grid_columns > 1 and _mesh_grid_rows > 1 and _mesh_height_grid.size() == _mesh_grid_columns * _mesh_grid_rows:
		var px := clampf(_origin_pixel.x + local_position.x * _pixel_scale / _ground_scale, _mesh_grid_start_x, _mesh_grid_end_x)
		var py := clampf(_origin_pixel.y + local_position.z * _pixel_scale / _ground_scale, _mesh_grid_start_y, _mesh_grid_end_y)
		var column := clampi(floori((px - _mesh_grid_start_x) / float(PIXEL_STEP)), 0, _mesh_grid_columns - 2)
		var row := clampi(floori((py - _mesh_grid_start_y) / float(PIXEL_STEP)), 0, _mesh_grid_rows - 2)
		var x0 := _mesh_grid_start_x + float(column * PIXEL_STEP)
		var x1 := minf(x0 + float(PIXEL_STEP), _mesh_grid_end_x)
		var y0 := _mesh_grid_start_y + float(row * PIXEL_STEP)
		var y1 := minf(y0 + float(PIXEL_STEP), _mesh_grid_end_y)
		var fx := clampf((px - x0) / maxf(x1 - x0, 0.001), 0.0, 1.0)
		var fy := clampf((py - y0) / maxf(y1 - y0, 0.001), 0.0, 1.0)
		var row_start := row * _mesh_grid_columns
		var h00 := _mesh_height_grid[row_start + column]
		var h10 := _mesh_height_grid[row_start + column + 1]
		var h01 := _mesh_height_grid[row_start + _mesh_grid_columns + column]
		var h11 := _mesh_height_grid[row_start + _mesh_grid_columns + column + 1]
		if fx + fy <= 1.0:
			return h00 + fy * (h01 - h00) + fx * (h10 - h00)
		return h11 + (1.0 - fy) * (h10 - h11) + (1.0 - fx) * (h01 - h11)
	return _base_mesh_height_for_local_position_from_dem(local_position)


## Reference sampler retained for deterministic equivalence checks.
func mesh_height_for_local_position_reference(local_position: Vector3) -> float:
	# Independent reference for the rendered DEM surface. Refined cut/fill cells
	# are real piecewise-triangle geometry, so the reference must interpolate
	# their stored mesh vertices instead of comparing against the pre-mesh
	# analytic cut/fill function.
	var px := clampf(_origin_pixel.x + local_position.x * _pixel_scale / _ground_scale, _mesh_grid_start_x, _mesh_grid_end_x)
	var py := clampf(_origin_pixel.y + local_position.z * _pixel_scale / _ground_scale, _mesh_grid_start_y, _mesh_grid_end_y)
	var column := clampi(floori((px - _mesh_grid_start_x) / float(PIXEL_STEP)), 0, _mesh_grid_columns - 2)
	var row := clampi(floori((py - _mesh_grid_start_y) / float(PIXEL_STEP)), 0, _mesh_grid_rows - 2)
	var refined_heights: PackedFloat32Array = _factory_cut_fill_refined_heights.get(Vector2i(column, row), PackedFloat32Array())
	if refined_heights.is_empty():
		return _mesh_height_for_local_position_from_dem(local_position)
	var x0 := _mesh_grid_start_x + float(column * PIXEL_STEP)
	var x1 := minf(x0 + float(PIXEL_STEP), _mesh_grid_end_x)
	var y0 := _mesh_grid_start_y + float(row * PIXEL_STEP)
	var y1 := minf(y0 + float(PIXEL_STEP), _mesh_grid_end_y)
	var u := clampf((px - x0) / maxf(x1 - x0, 0.001), 0.0, 1.0)
	var v := clampf((py - y0) / maxf(y1 - y0, 0.001), 0.0, 1.0)
	var n := CROSSFALL_CELL_SUBDIVISIONS + 1
	var gx := minf(u * float(n - 1), float(n - 1) - 0.0001)
	var gy := minf(v * float(n - 1), float(n - 1) - 0.0001)
	var ix := clampi(floori(gx), 0, n - 2)
	var iy := clampi(floori(gy), 0, n - 2)
	var local_u := gx - float(ix)
	var local_v := gy - float(iy)
	var p00 := refined_heights[iy * n + ix]
	var p10 := refined_heights[iy * n + ix + 1]
	var p01 := refined_heights[(iy + 1) * n + ix]
	var p11 := refined_heights[(iy + 1) * n + ix + 1]
	# Match the two triangles emitted by _create_mesh: (p00,p01,p10)
	# and (p10,p01,p11), using barycentric weights.
	if local_u + local_v <= 1.0:
		var w00 := 1.0 - local_u - local_v
		return p00 * w00 + p01 * local_v + p10 * local_u
	var w11 := local_u + local_v - 1.0
	var w10 := 1.0 - local_v
	var w01 := 1.0 - local_u
	return p11 * w11 + p10 * w10 + p01 * w01


func _configure_factory_cut_fill(route_points: PackedVector3Array) -> void:
	_factory_cut_fill_enabled = false
	_factory_cut_fill_sections.clear()
	_factory_cut_fill_min_x = INF
	_factory_cut_fill_max_x = -INF
	_factory_cut_fill_min_z = INF
	_factory_cut_fill_max_z = -INF
	_factory_cut_fill_segment_starts.clear()
	_factory_cut_fill_segment_ends.clear()
	_factory_cut_fill_segment_distances.clear()
	_factory_cut_fill_segment_lengths.clear()
	_factory_cut_fill_segment_spatial_index.clear()
	_factory_cut_fill_corner_stations.clear()
	_factory_cut_fill_corner_positions.clear()
	_factory_cut_fill_corner_tangents.clear()
	_factory_cut_fill_corner_vertex_indices.clear()
	if route_points.size() < 2:
		return

	# Build a dedicated full-route spatial index. The older grade-smoothing
	# index intentionally covers only the cement-plant area and cannot serve
	# cut/fill sections elsewhere on the route.
	var indexed_route_distance := 0.0
	for route_index in range(route_points.size() - 1):
		var route_a := route_points[route_index]
		var route_b := route_points[route_index + 1]
		var route_segment_length := Vector2(route_b.x - route_a.x, route_b.z - route_a.z).length()
		if route_segment_length < 0.01:
			indexed_route_distance += route_segment_length
			continue
		_factory_cut_fill_segment_starts.append(route_a)
		_factory_cut_fill_segment_ends.append(route_b)
		_factory_cut_fill_segment_distances.append(indexed_route_distance)
		_factory_cut_fill_segment_lengths.append(route_segment_length)
		var segment_index := _factory_cut_fill_segment_starts.size() - 1
		var expanded_min := Vector2(minf(route_a.x, route_b.x), minf(route_a.z, route_b.z)) - Vector2.ONE * CROSSFALL_OUTER_BLEND_WIDTH_M
		var expanded_max := Vector2(maxf(route_a.x, route_b.x), maxf(route_a.z, route_b.z)) + Vector2.ONE * CROSSFALL_OUTER_BLEND_WIDTH_M
		var min_cell := Vector2i(floori(expanded_min.x / GRADE_SEGMENT_INDEX_CELL_SIZE), floori(expanded_min.y / GRADE_SEGMENT_INDEX_CELL_SIZE))
		var max_cell := Vector2i(floori(expanded_max.x / GRADE_SEGMENT_INDEX_CELL_SIZE), floori(expanded_max.y / GRADE_SEGMENT_INDEX_CELL_SIZE))
		for cell_x in range(min_cell.x, max_cell.x + 1):
			for cell_z in range(min_cell.y, max_cell.y + 1):
				var cell := Vector2i(cell_x, cell_z)
				var bucket: Array = _factory_cut_fill_segment_spatial_index.get(cell, [])
				bucket.append(segment_index)
				_factory_cut_fill_segment_spatial_index[cell] = bucket
		indexed_route_distance += route_segment_length

	_configure_factory_cut_fill_corner_frames(route_points)

	# One continuous route surface: all scheduled correction intervals use the same
	# cross-section function, fade logic, terrain sampler and refinement mesh.
	# No interval is a protected/test-only segment; the cement-plant stretch is
	# simply part of the same route-wide surface. Sign: +1 drains left, -1 right.
	var sections: Array[Dictionary] = [
		{"start": 1320.0, "end": 1422.5, "fade": 35.0, "label": "zone 1 north approach", "drainage_sign": 1.0, "zone_id": 1},
		{"start": 1442.68, "end": 1482.12, "fade": 35.0, "label": "zone 2 residual >10 deg", "drainage_sign": -1.0, "zone_id": 2},
		{"start": 1503.46, "end": 1680.0, "fade": 50.0, "label": "zone 3 serpentine residual >10 deg", "drainage_sign": -1.0, "zone_id": 3},
		{"start": 1835.38, "end": 1850.28, "fade": 45.0, "label": "zone 4 residual >10 deg", "drainage_sign": -1.0, "zone_id": 4},
		{"start": 1857.5, "end": 1960.0, "fade": 35.0, "label": "zone 5 upper descent", "drainage_sign": -1.0, "zone_id": 5},
		{"start": 1967.38, "end": 2348.89, "fade": 60.0, "label": "zone 6 residual >10 deg", "drainage_sign": -1.0, "zone_id": 6},
		{"start": 2355.12, "end": 2403.93, "fade": 35.0, "label": "zone 7 residual south 1", "drainage_sign": -1.0, "zone_id": 7},
		{"start": 2405.0, "end": 2412.5, "fade": 35.0, "label": "zone 8 short ridge", "drainage_sign": -1.0, "zone_id": 8},
		{"start": 2413.60, "end": 2447.57, "fade": 35.0, "label": "zone 9 residual south 2", "drainage_sign": -1.0, "zone_id": 9},
		{"start": 2452.5, "end": 2487.5, "fade": 35.0, "label": "zone 10 ridge approach", "drainage_sign": -1.0, "zone_id": 10},
		{"start": 2492.67, "end": 2541.19, "fade": 35.0, "label": "zone 11 residual south 3", "drainage_sign": -1.0, "zone_id": 11},
		{"start": 2542.5, "end": 2668.0, "fade": 5.0, "label": "zone 12 continuous approach tie-in", "drainage_sign": -1.0, "zone_id": 12},
		{"start": 2685.0, "end": 2885.0, "fade": 60.0, "label": "zone 13 factory 200 m reference", "drainage_sign": -1.0, "zone_id": 13},
		{"start": 2902.0, "end": 3377.5, "fade": 5.0, "label": "zone 14 continuous descent tie-in", "drainage_sign": -1.0, "zone_id": 14},
		{"start": 3380.36, "end": 3429.28, "fade": 65.0, "label": "zone 15 residual >10 deg", "drainage_sign": -1.0, "zone_id": 15},
		{"start": 4071.59, "end": 4089.30, "fade": 45.0, "label": "zone 16 residual >10 deg", "drainage_sign": 1.0, "zone_id": 16},
		{"start": 4097.01, "end": 4129.46, "fade": 35.0, "label": "zone 17 residual >10 deg", "drainage_sign": 1.0, "zone_id": 17},
		{"start": 4255.34, "end": 4330.61, "fade": 65.0, "label": "zone 18 residual >10 deg", "drainage_sign": 1.0, "zone_id": 18},
		{"start": 4551.40, "end": 4592.5, "fade": 35.0, "label": "zone 19 southern descent tie-in", "drainage_sign": 1.0, "zone_id": 19},
		{"start": 5418.0, "end": 5438.0, "fade": 15.0, "label": "finish approach local cross-section smoothing", "drainage_sign": 1.0, "zone_id": 21}
	]
	for section in sections:
		var section_start := float(section.start)
		var section_end := float(section.end)
		var section_fade := float(section.fade)
		var bounds := _route_bounds_for_interval(route_points, section_start - section_fade, section_end + section_fade)
		if not bounds.has_area():
			continue
		var drainage_sign := float(section.get("drainage_sign", -1.0))
		section["min_x"] = float(bounds.position.x) - CROSSFALL_OUTER_BLEND_WIDTH_M - CROSSFALL_REFINE_MARGIN_M
		section["max_x"] = float(bounds.end.x) + CROSSFALL_OUTER_BLEND_WIDTH_M + CROSSFALL_REFINE_MARGIN_M
		section["min_z"] = float(bounds.position.y) - CROSSFALL_OUTER_BLEND_WIDTH_M - CROSSFALL_REFINE_MARGIN_M
		section["max_z"] = float(bounds.end.y) + CROSSFALL_OUTER_BLEND_WIDTH_M + CROSSFALL_REFINE_MARGIN_M
		_factory_cut_fill_sections.append(section)
		_factory_cut_fill_min_x = minf(_factory_cut_fill_min_x, float(section.min_x))
		_factory_cut_fill_max_x = maxf(_factory_cut_fill_max_x, float(section.max_x))
		_factory_cut_fill_min_z = minf(_factory_cut_fill_min_z, float(section.min_z))
		_factory_cut_fill_max_z = maxf(_factory_cut_fill_max_z, float(section.max_z))
		print("CROSSFALL SCHEDULE: %s %.1f-%.1f m, fade %.1f m, target crossfall 2.0%%, scheduled downhill side=%s." % [
			section.label, section_start, section_end, section_fade,
			"left" if drainage_sign > 0.0 else "right"
		])

	_factory_cut_fill_enabled = not _factory_cut_fill_sections.is_empty()


func _configure_factory_cut_fill_corner_frames(route_points: PackedVector3Array) -> void:
	# Build a compact list of genuine sharp route vertices. The corner bisector
	# supplies a stable road frame for terrain points that fall into the overlap
	# of adjacent segments at a tight turn. Canonical route vertices are retained.
	var station := 0.0
	for vertex_index in range(1, route_points.size() - 1):
		var previous := route_points[vertex_index - 1]
		var current := route_points[vertex_index]
		var following := route_points[vertex_index + 1]
		station += Vector2(current.x - previous.x, current.z - previous.z).length()
		var incoming := Vector2(current.x - previous.x, current.z - previous.z)
		var outgoing := Vector2(following.x - current.x, following.z - current.z)
		if incoming.length_squared() > 0.0001 and outgoing.length_squared() > 0.0001:
			incoming = incoming.normalized()
			outgoing = outgoing.normalized()
			var turn_deg := rad_to_deg(acos(clampf(incoming.dot(outgoing), -1.0, 1.0)))
			if turn_deg >= 35.0 and turn_deg <= 155.0:
				var bisector := incoming + outgoing
				if bisector.length_squared() > 0.0001:
					bisector = bisector.normalized()
					_factory_cut_fill_corner_stations.append(station)
					_factory_cut_fill_corner_positions.append(current)
					_factory_cut_fill_corner_tangents.append(Vector3(bisector.x, 0.0, bisector.y))
					_factory_cut_fill_corner_vertex_indices.append(vertex_index)


func _route_bounds_for_interval(route_points: PackedVector3Array, start_m: float, end_m: float) -> Rect2:
	var route_distance := 0.0
	var min_x := INF
	var max_x := -INF
	var min_z := INF
	var max_z := -INF
	for index in range(route_points.size() - 1):
		var a := route_points[index]
		var b := route_points[index + 1]
		var segment_length := Vector2(b.x - a.x, b.z - a.z).length()
		var segment_end := route_distance + segment_length
		if segment_end >= start_m and route_distance <= end_m:
			min_x = minf(min_x, minf(a.x, b.x))
			max_x = maxf(max_x, maxf(a.x, b.x))
			min_z = minf(min_z, minf(a.z, b.z))
			max_z = maxf(max_z, maxf(a.z, b.z))
		route_distance = segment_end
	if not is_finite(min_x):
		return Rect2()
	return Rect2(Vector2(min_x, min_z), Vector2(max_x - min_x, max_z - min_z))


func _factory_cut_fill_cell_needs_refinement(min_x: float, max_x: float, min_z: float, max_z: float) -> bool:
	if not _factory_cut_fill_enabled:
		return false
	if (
		max_x < _factory_cut_fill_min_x or min_x > _factory_cut_fill_max_x or
		max_z < _factory_cut_fill_min_z or min_z > _factory_cut_fill_max_z
	):
		return false
	var cell_diagonal := Vector2(max_x - min_x, max_z - min_z).length()
	# Keep a full-cell-diagonal halo beyond the 18 m correction radius. Every
	# refined/coarse shared edge is therefore outside the active height blend,
	# so the coarse DEM and refined mesh meet at the exact same base surface.
	var refine_radius := CROSSFALL_OUTER_BLEND_WIDTH_M + cell_diagonal
	var search_min := Vector2(min_x, min_z) - Vector2.ONE * cell_diagonal
	var search_max := Vector2(max_x, max_z) + Vector2.ONE * cell_diagonal
	var min_bucket := Vector2i(
		floori(search_min.x / GRADE_SEGMENT_INDEX_CELL_SIZE),
		floori(search_min.y / GRADE_SEGMENT_INDEX_CELL_SIZE)
	)
	var max_bucket := Vector2i(
		floori(search_max.x / GRADE_SEGMENT_INDEX_CELL_SIZE),
		floori(search_max.y / GRADE_SEGMENT_INDEX_CELL_SIZE)
	)
	var checked_segments: Dictionary = {}
	var refine_radius_squared := refine_radius * refine_radius
	for bucket_x in range(min_bucket.x, max_bucket.x + 1):
		for bucket_z in range(min_bucket.y, max_bucket.y + 1):
			var bucket_segments: Array = _factory_cut_fill_segment_spatial_index.get(Vector2i(bucket_x, bucket_z), [])
			for segment_value in bucket_segments:
				var segment_index := int(segment_value)
				if checked_segments.has(segment_index):
					continue
				checked_segments[segment_index] = true
				var station_start := _factory_cut_fill_segment_distances[segment_index]
				var station_end := station_start + _factory_cut_fill_segment_lengths[segment_index]
				if not _factory_cut_fill_segment_overlaps_active_section(station_start, station_end):
					continue
				var segment_a := _factory_cut_fill_segment_starts[segment_index]
				var segment_b := _factory_cut_fill_segment_ends[segment_index]
				var expanded_min_x := minf(segment_a.x, segment_b.x) - refine_radius
				var expanded_max_x := maxf(segment_a.x, segment_b.x) + refine_radius
				var expanded_min_z := minf(segment_a.z, segment_b.z) - refine_radius
				var expanded_max_z := maxf(segment_a.z, segment_b.z) + refine_radius
				if (
					expanded_max_x < min_x or expanded_min_x > max_x or
					expanded_max_z < min_z or expanded_min_z > max_z
				):
					continue
				var distance_squared := _factory_cut_fill_segment_rect_distance_squared(
					segment_a, segment_b, min_x, max_x, min_z, max_z
				)
				if distance_squared <= refine_radius_squared:
					return true
	return false


func _factory_cut_fill_segment_overlaps_active_section(station_start: float, station_end: float) -> bool:
	for section in _factory_cut_fill_sections:
		var active_start := float(section.start) - float(section.fade)
		var active_end := float(section.end) + float(section.fade)
		if station_end >= active_start and station_start <= active_end:
			return true
	return false


func _factory_cut_fill_segment_rect_distance_squared(
	segment_a: Vector3, segment_b: Vector3,
	min_x: float, max_x: float, min_z: float, max_z: float
) -> float:
	var a := Vector2(segment_a.x, segment_a.z)
	var b := Vector2(segment_b.x, segment_b.z)
	var delta := b - a
	var t_min := 0.0
	var t_max := 1.0
	for axis in range(2):
		var origin := a.x if axis == 0 else a.y
		var direction := delta.x if axis == 0 else delta.y
		var slab_min := min_x if axis == 0 else min_z
		var slab_max := max_x if axis == 0 else max_z
		if absf(direction) < 0.000001:
			if origin < slab_min or origin > slab_max:
				return _factory_cut_fill_segment_rect_edge_distance_squared(a, b, min_x, max_x, min_z, max_z)
			continue
		var t1 := (slab_min - origin) / direction
		var t2 := (slab_max - origin) / direction
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		t_min = maxf(t_min, t1)
		t_max = minf(t_max, t2)
		if t_min > t_max:
			return _factory_cut_fill_segment_rect_edge_distance_squared(a, b, min_x, max_x, min_z, max_z)
	return 0.0


func _factory_cut_fill_segment_rect_edge_distance_squared(
	a: Vector2, b: Vector2, min_x: float, max_x: float, min_z: float, max_z: float
) -> float:
	var result := minf(
		_factory_cut_fill_point_rect_distance_squared(a, min_x, max_x, min_z, max_z),
		_factory_cut_fill_point_rect_distance_squared(b, min_x, max_x, min_z, max_z)
	)
	var corners := [
		Vector2(min_x, min_z), Vector2(max_x, min_z),
		Vector2(min_x, max_z), Vector2(max_x, max_z)
	]
	for corner in corners:
		result = minf(result, _factory_cut_fill_point_segment_distance_squared(corner, a, b))
	return result


func _factory_cut_fill_point_rect_distance_squared(
	point: Vector2, min_x: float, max_x: float, min_z: float, max_z: float
) -> float:
	var closest_x := clampf(point.x, min_x, max_x)
	var closest_z := clampf(point.y, min_z, max_z)
	return point.distance_squared_to(Vector2(closest_x, closest_z))


func _factory_cut_fill_point_segment_distance_squared(point: Vector2, a: Vector2, b: Vector2) -> float:
	var segment := b - a
	var length_squared := segment.length_squared()
	if length_squared <= 0.000001:
		return point.distance_squared_to(a)
	var t := clampf((point - a).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_squared_to(a + segment * t)


func _factory_cut_fill_height(local_position: Vector3, base_height: float) -> float:
	if not _factory_cut_fill_enabled:
		return base_height
	if (
		local_position.x < _factory_cut_fill_min_x or local_position.x > _factory_cut_fill_max_x or
		local_position.z < _factory_cut_fill_min_z or local_position.z > _factory_cut_fill_max_z
	):
		return base_height
	var query_cell := Vector2i(
		floori(local_position.x / GRADE_SEGMENT_INDEX_CELL_SIZE),
		floori(local_position.z / GRADE_SEGMENT_INDEX_CELL_SIZE)
	)
	var candidate_segments: Array = _factory_cut_fill_segment_spatial_index.get(query_cell, [])
	var nearest_distance := INF
	var nearest_route_distance := -1.0
	var nearest_center := Vector3.ZERO
	var nearest_side := Vector3.ZERO
	var nearest_segment_index := -1
	for segment_value in candidate_segments:
		var segment_index := int(segment_value)
		var a := _factory_cut_fill_segment_starts[segment_index]
		var b := _factory_cut_fill_segment_ends[segment_index]
		var segment := Vector2(b.x - a.x, b.z - a.z)
		var length_squared := segment.length_squared()
		if length_squared < 0.0001:
			continue
		var relative := Vector2(local_position.x - a.x, local_position.z - a.z)
		var t := clampf(relative.dot(segment) / length_squared, 0.0, 1.0)
		var closest := a.lerp(b, t)
		var lateral_distance := Vector2(local_position.x - closest.x, local_position.z - closest.z).length()
		if lateral_distance < nearest_distance:
			nearest_distance = lateral_distance
			nearest_route_distance = _factory_cut_fill_segment_distances[segment_index] + t * _factory_cut_fill_segment_lengths[segment_index]
			nearest_center = closest
			nearest_segment_index = segment_index
			var tangent := Vector3(segment.x, 0.0, segment.y).normalized()
			nearest_side = Vector3(-tangent.z, 0.0, tangent.x)
	if nearest_route_distance < 0.0:
		return base_height

	# At tight bends, points on opposite sides of one road cross-section can be
	# geometrically closer to different adjacent route segments. Blend nearby
	# sharp vertices into one miter side frame, but retain each point's actual
	# nearest station and center so longitudinal elevations are not displaced.
	# The mapped serpentine bend has a separate station-based relief window
	# because its natural crossfall is already below the 10 degree limit.
	var corner_weight := 0.0
	var selected_corner := -1
	for corner_index in range(_factory_cut_fill_corner_stations.size()):
		if abs(_factory_cut_fill_corner_vertex_indices[corner_index] - nearest_segment_index) > 1:
			continue
		var corner_position := _factory_cut_fill_corner_positions[corner_index]
		var corner_distance := Vector2(
			local_position.x - corner_position.x,
			local_position.z - corner_position.z
		).length()
		var weight := 1.0
		if corner_distance > 12.0:
			weight = 1.0 - _quintic_smootherstep((corner_distance - 12.0) / 8.0)
		if weight > corner_weight:
			corner_weight = weight
			selected_corner = corner_index
	if selected_corner >= 0 and corner_weight > 0.0:
		# Keep the exact nearest station and center point. Only stabilize the
		# cross-section direction; moving the center would alter longitudinal
		# elevations and violate the centerline preservation contract.
		var corner_tangent := _factory_cut_fill_corner_tangents[selected_corner]
		var corner_side := Vector3(-corner_tangent.z, 0.0, corner_tangent.x)
		var blended_side := nearest_side.lerp(corner_side, corner_weight)
		if blended_side.length_squared() > 0.0001:
			nearest_side = blended_side.normalized()

	var selected_section: Dictionary = {}
	var selected_section_weight := 0.0
	for section in _factory_cut_fill_sections:
		var section_start := float(section.start)
		var section_end := float(section.end)
		var section_fade := float(section.fade)
		if nearest_route_distance < section_start - section_fade:
			break
		if nearest_route_distance > section_end + section_fade:
			continue
		var start_weight := _quintic_smootherstep(
			(nearest_route_distance - (section_start - section_fade)) / maxf(section_fade, 0.001)
		)
		var end_weight := _quintic_smootherstep(
			((section_end + section_fade) - nearest_route_distance) / maxf(section_fade, 0.001)
		)
		var section_weight := minf(start_weight, end_weight)
		# At overlapping tie-ins, use the section whose engineered plane has
		# the strongest weight. Choosing only the nearest core can select a
		# nearly faded-out neighbor and leave a steep residual at the seam.
		if section_weight > selected_section_weight:
			selected_section_weight = section_weight
			selected_section = section
	if not selected_section.is_empty():
		selected_section_weight *= _crossfall_corner_relief_weight(nearest_route_distance, selected_section)
	if selected_section.is_empty() or selected_section_weight <= 0.0 or nearest_distance >= CROSSFALL_OUTER_BLEND_WIDTH_M:
		return base_height

	var signed_lateral := Vector2(
		local_position.x - nearest_center.x,
		local_position.z - nearest_center.z
	).dot(Vector2(nearest_side.x, nearest_side.z))
	var center_height := _base_mesh_height_for_local_position(nearest_center)
	var drainage_sign := _scheduled_cut_fill_direction(nearest_route_distance, selected_section)
	var road_plane_height := center_height + drainage_sign * CROSSFALL_TARGET_RATIO * signed_lateral
	var transition := _quintic_smootherstep(
		(nearest_distance - CROSSFALL_ROAD_HALF_WIDTH_M) /
		maxf(CROSSFALL_OUTER_BLEND_WIDTH_M - CROSSFALL_ROAD_HALF_WIDTH_M, 0.001)
	)
	var engineered_height := lerpf(road_plane_height, base_height, transition)
	return lerpf(base_height, engineered_height, selected_section_weight)


func _quintic_smootherstep(value: float) -> float:
	var t := clampf(value, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


func _crossfall_corner_relief_weight(station_m: float, section: Dictionary) -> float:
	# The 124.5 degree serpentine corner near station 1608 m already has a
	# natural crossfall below 10 degrees. Suppress the scheduled plane through
	# this short corner corridor so points on opposite legs cannot inherit
	# different drainage directions from nearest-segment projection. Fade out
	# before the turn and fade back in on the straight approach where the raw
	# crossfall again exceeds 10 degrees. The centerline height is untouched.
	var section_zone_id := int(section.get("zone_id", section.get("id", 0)))
	if section_zone_id == 1 or section_zone_id == 2:
		# The north tie-in's raw crossfall falls below 10 degrees after 1430 m
		# and rises above it again after 1442 m. Do not force a changing plane
		# through that naturally safe section of the drainage reversal.
		var north_fade_out := _quintic_smootherstep((station_m - 1425.0) / 5.0)
		var north_fade_in := _quintic_smootherstep((station_m - 1442.0) / 4.0)
		return clampf(maxf(1.0 - north_fade_out, north_fade_in), 0.0, 1.0)
	if section_zone_id != 3:
		return 1.0
	var fade_out := _quintic_smootherstep((station_m - 1585.0) / 10.0)
	var fade_in := _quintic_smootherstep((station_m - 1624.0) / 8.0)
	return clampf(maxf(1.0 - fade_out, fade_in), 0.0, 1.0)


func _scheduled_cut_fill_direction(station_m: float, section: Dictionary) -> float:
	# Drainage reversals are station-based, not section-ID-based. The active
	# correction envelope can switch from zone 1 to zone 2 inside the 20.18 m
	# tie-in; tying the reversal to zone 1 would otherwise create a direction
	# discontinuity when the stronger overlapping section wins.
	if station_m >= 1422.5 and station_m <= 1442.68:
		var north_t := clampf((station_m - 1422.5) / (1442.68 - 1422.5), 0.0, 1.0)
		var north_eased := _quintic_smootherstep(north_t)
		return lerpf(1.0, -1.0, north_eased)
	# The north-serpentine drainage reversal is likewise a route-station
	# invariant, independent of which overlapping correction envelope wins.
	if station_m >= 1590.0 and station_m <= 1620.0:
		var t := clampf((station_m - 1590.0) / 30.0, 0.0, 1.0)
		return lerpf(-1.0, 1.0, _quintic_smootherstep(t))
	return float(section.get("drainage_sign", -1.0))


func _cut_face_stone_mask(base_height: float, engineered_height: float, slope_ratio: float) -> float:
	# Rock is reserved for newly exposed cut faces. Natural steep slopes and
	# embankments (fill) stay ground-covered. Cut depth fades the mask smoothly
	# at each section's longitudinal tie-in and at the outer terrain blend.
	var cut_depth := base_height - engineered_height
	# Match the earthwork screening criteria: do not paint ordinary grading or
	# shallow cuts. Full stone coverage requires a clearly exposed deep, steep face.
	if cut_depth <= 0.75:
		return 0.0
	var face_slope_deg := rad_to_deg(atan(slope_ratio))
	var depth_mask := _quintic_smootherstep((cut_depth - 0.75) / 0.25)
	var slope_mask := _quintic_smootherstep((face_slope_deg - 32.0) / 8.0)
	return clampf(depth_mask * slope_mask, 0.0, 1.0)

func _mesh_height_for_local_position_from_dem(local_position: Vector3) -> float:
	return _factory_cut_fill_height(
		local_position,
		_base_mesh_height_for_local_position_from_dem(local_position)
	)


func _base_mesh_height_for_local_position_from_dem(local_position: Vector3) -> float:
	var px := clampf(_origin_pixel.x + local_position.x * _pixel_scale / _ground_scale,
		float(TILE_X_MIN * TILE_SIZE), float((TILE_X_MAX + 1) * TILE_SIZE - 1))
	var py := clampf(_origin_pixel.y + local_position.z * _pixel_scale / _ground_scale,
		float(TILE_Y_MIN * TILE_SIZE), float((TILE_Y_MAX + 1) * TILE_SIZE - 1))
	var start_x := float(TILE_X_MIN * TILE_SIZE)
	var start_y := float(TILE_Y_MIN * TILE_SIZE)
	var end_x := float((TILE_X_MAX + 1) * TILE_SIZE - 1)
	var end_y := float((TILE_Y_MAX + 1) * TILE_SIZE - 1)
	var columns := int(ceil((end_x - start_x) / float(PIXEL_STEP))) + 1
	var rows := int(ceil((end_y - start_y) / float(PIXEL_STEP))) + 1
	var column := clampi(floori((px - start_x) / float(PIXEL_STEP)), 0, columns - 2)
	var row := clampi(floori((py - start_y) / float(PIXEL_STEP)), 0, rows - 2)
	var x0 := start_x + float(column * PIXEL_STEP)
	var x1 := minf(x0 + float(PIXEL_STEP), end_x)
	var y0 := start_y + float(row * PIXEL_STEP)
	var y1 := minf(y0 + float(PIXEL_STEP), end_y)
	var fx := clampf((px - x0) / maxf(x1 - x0, 0.001), 0.0, 1.0)
	var fy := clampf((py - y0) / maxf(y1 - y0, 0.001), 0.0, 1.0)
	# x0/x1/y0/y1 are DEM mesh-grid vertices (integer pixel coordinates).
	# Sampling them through _height_at_global_pixel() needlessly performs four
	# integer-pixel reads and bilinear interpolation for each corner. Read the
	# exact corner pixel directly; the resulting terrain height is unchanged.
	var h00 := _height_at_integer_pixel(int(x0), int(y0))
	var h10 := _height_at_integer_pixel(int(x1), int(y0))
	var h01 := _height_at_integer_pixel(int(x0), int(y1))
	var h11 := _height_at_integer_pixel(int(x1), int(y1))
	var height := 0.0
	if fx + fy <= 1.0:
		height = h00 + fy * (h01 - h00) + fx * (h10 - h00)
	else:
		height = h11 + (1.0 - fy) * (h10 - h11) + (1.0 - fx) * (h01 - h11)

	# Grade smoothing is confined to a small, known corridor. Almost all road
	# and scenery samples are outside it; skip four spatial-index lookups and
	# temporary corner vectors when the DEM cell cannot intersect that corridor.
	if not _grade_smoothing_ready:
		return height - _base_height
	var local_x0 := (x0 - _origin_pixel.x) / _pixel_scale * _ground_scale
	var local_x1 := (x1 - _origin_pixel.x) / _pixel_scale * _ground_scale
	var local_z0 := (y0 - _origin_pixel.y) / _pixel_scale * _ground_scale
	var local_z1 := (y1 - _origin_pixel.y) / _pixel_scale * _ground_scale
	if local_x1 < _grade_smoothing_min_x or local_x0 > _grade_smoothing_max_x or local_z1 < _grade_smoothing_min_z or local_z0 > _grade_smoothing_max_z:
		return height - _base_height

	# The rendered DEM mesh stores grade correction at its grid vertices and
	# interpolates it across the same two triangles as the raw elevation. Sample
	# that interpolated correction here too; adding the exact nonlinear correction
	# at the query point would make road vertices disagree with the visible ground.
	var corner_00 := Vector3((x0 - _origin_pixel.x) / _pixel_scale * _ground_scale, 0.0, (y0 - _origin_pixel.y) / _pixel_scale * _ground_scale)
	var corner_10 := Vector3((x1 - _origin_pixel.x) / _pixel_scale * _ground_scale, 0.0, (y0 - _origin_pixel.y) / _pixel_scale * _ground_scale)
	var corner_01 := Vector3((x0 - _origin_pixel.x) / _pixel_scale * _ground_scale, 0.0, (y1 - _origin_pixel.y) / _pixel_scale * _ground_scale)
	var corner_11 := Vector3((x1 - _origin_pixel.x) / _pixel_scale * _ground_scale, 0.0, (y1 - _origin_pixel.y) / _pixel_scale * _ground_scale)
	var correction_00 := _grade_correction_for_local_position(corner_00)
	var correction_10 := _grade_correction_for_local_position(corner_10)
	var correction_01 := _grade_correction_for_local_position(corner_01)
	var correction_11 := _grade_correction_for_local_position(corner_11)
	var grade_correction := 0.0
	if fx + fy <= 1.0:
		grade_correction = correction_00 + fy * (correction_01 - correction_00) + fx * (correction_10 - correction_00)
	else:
		grade_correction = correction_11 + (1.0 - fy) * (correction_10 - correction_11) + (1.0 - fx) * (correction_01 - correction_11)
	return height - _base_height + grade_correction

## Returns local ground gradient magnitude (rise/run) from central DEM samples.
## Used by scenery placement to keep trees off exposed, very steep terrain.
func slope_for_local_position(local_position: Vector3, sample_radius: float = 3.0) -> float:
	var radius := maxf(sample_radius, 0.5)
	var west := height_for_local_position(local_position + Vector3.LEFT * radius)
	var east := height_for_local_position(local_position + Vector3.RIGHT * radius)
	var north := height_for_local_position(local_position + Vector3.FORWARD * radius)
	var south := height_for_local_position(local_position + Vector3.BACK * radius)
	var dx := (east - west) / (2.0 * radius)
	var dz := (south - north) / (2.0 * radius)
	return Vector2(dx, dz).length()


func _geo_to_global_pixel(lon_deg: float, lat_deg: float) -> Vector2:
	var n := float(1 << TILE_ZOOM)
	var lon := deg_to_rad(lon_deg)
	var lat := deg_to_rad(clampf(lat_deg, -85.0, 85.0))
	var x := (lon + PI) / (2.0 * PI) * n * TILE_SIZE
	var y := (1.0 - log(tan(PI * 0.25 + lat * 0.5)) / PI) * 0.5 * n * TILE_SIZE
	return Vector2(x, y)

func _height_at_global_pixel(global_px: float, global_py: float) -> float:
	var x0 := floori(global_px)
	var y0 := floori(global_py)
	var fx := global_px - float(x0)
	var fy := global_py - float(y0)
	var h00 := _height_at_integer_pixel(x0, y0)
	var h10 := _height_at_integer_pixel(x0 + 1, y0)
	var h01 := _height_at_integer_pixel(x0, y0 + 1)
	var h11 := _height_at_integer_pixel(x0 + 1, y0 + 1)
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)

func _height_at_integer_pixel(global_px: int, global_py: int) -> float:
	# Clamp edge samples to the outer DEM pixel so terrain normals do not collapse
	# to an artificial minimum-height wall at the boundary of the bundled tiles.
	var min_px := TILE_X_MIN * TILE_SIZE
	var max_px := (TILE_X_MAX + 1) * TILE_SIZE - 1
	var min_py := TILE_Y_MIN * TILE_SIZE
	var max_py := (TILE_Y_MAX + 1) * TILE_SIZE - 1
	var sample_x := clampi(global_px, min_px, max_px)
	var sample_y := clampi(global_py, min_py, max_py)
	var tile_x := floori(float(sample_x) / TILE_SIZE)
	var tile_y := floori(float(sample_y) / TILE_SIZE)
	var pixel_x := posmod(sample_x, TILE_SIZE)
	var pixel_y := posmod(sample_y, TILE_SIZE)
	var key := Vector2i(tile_x, tile_y)
	var tile_columns := TILE_X_MAX - TILE_X_MIN + 1
	var tile_index := (tile_y - TILE_Y_MIN) * tile_columns + (tile_x - TILE_X_MIN)
	if tile_index >= 0 and tile_index < _height_tile_data.size():
		var elevations: PackedFloat32Array = _height_tile_data[tile_index]
		return elevations[pixel_y * TILE_SIZE + pixel_x]
	# Keep a safe fallback for diagnostics or partially initialized builders.
	var image: Image = _tiles.get(key)
	if image == null:
		return 0.0
	var color := image.get_pixel(pixel_x, pixel_y)
	# Mapzen Terrarium encoding: elevation = R*256 + G + B/256 - 32768.
	return color.r * 255.0 * 256.0 + color.g * 255.0 + color.b * 255.0 / 256.0 - 32768.0

func raw_file_height_for_local_position(local_position: Vector3) -> float:
	var px := _origin_pixel.x + local_position.x * _pixel_scale / _ground_scale
	var py := _origin_pixel.y + local_position.z * _pixel_scale / _ground_scale
	return _raw_file_height_at_global_pixel(px, py) - _base_height

func pixel_neighborhood_for_local_position(local_position: Vector3, radius: int = 3) -> String:
	var px := _origin_pixel.x + local_position.x * _pixel_scale / _ground_scale
	var py := _origin_pixel.y + local_position.z * _pixel_scale / _ground_scale
	var lines: Array[String] = []
	lines.append("DEM_PIXEL_GRID center=(%.3f,%.3f) nearest=(%d,%d)" % [px, py, roundi(px), roundi(py)])
	for oy in range(-radius, radius + 1):
		var values: Array[String] = []
		for ox in range(-radius, radius + 1):
			values.append("%.2f" % _height_at_integer_pixel(roundi(px) + ox, roundi(py) + oy))
		lines.append("  row %+d: %s" % [oy, " ".join(values)])
	return "\n".join(lines)

func _raw_file_height_at_global_pixel(global_px: float, global_py: float) -> float:
	var x0 := floori(global_px)
	var y0 := floori(global_py)
	var fx := global_px - float(x0)
	var fy := global_py - float(y0)
	var h00 := _raw_file_height_at_integer_pixel(x0, y0)
	var h10 := _raw_file_height_at_integer_pixel(x0 + 1, y0)
	var h01 := _raw_file_height_at_integer_pixel(x0, y0 + 1)
	var h11 := _raw_file_height_at_integer_pixel(x0 + 1, y0 + 1)
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)

func _raw_file_height_at_integer_pixel(global_px: int, global_py: int) -> float:
	# Reuse the DEM images already loaded through ResourceLoader. Reading res://
	# files directly with Image.load_from_file breaks exported PCK/APK resources.
	var sample_x := clampi(global_px, TILE_X_MIN * TILE_SIZE, (TILE_X_MAX + 1) * TILE_SIZE - 1)
	var sample_y := clampi(global_py, TILE_Y_MIN * TILE_SIZE, (TILE_Y_MAX + 1) * TILE_SIZE - 1)
	var tile_x := floori(float(sample_x) / TILE_SIZE)
	var tile_y := floori(float(sample_y) / TILE_SIZE)
	var image: Image = _tiles.get(Vector2i(tile_x, tile_y))
	if image == null:
		return 0.0
	var color := image.get_pixel(posmod(sample_x, TILE_SIZE), posmod(sample_y, TILE_SIZE))
	return color.r * 255.0 * 256.0 + color.g * 255.0 + color.b * 255.0 / 256.0 - 32768.0

static func _create_terrain_blend_shader() -> Shader:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D grass_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D stone_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float texture_scale = 0.42;
varying vec3 local_position;
varying vec3 local_normal;
void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
}
vec3 triplanar_sample(sampler2D tex, vec3 p, vec3 n) {
	vec3 weights = pow(abs(normalize(n)), vec3(4.0));
	weights /= max(weights.x + weights.y + weights.z, 0.0001);
	vec3 x_sample = texture(tex, p.zy * texture_scale).rgb;
	vec3 y_sample = texture(tex, p.xz * texture_scale).rgb;
	vec3 z_sample = texture(tex, p.xy * texture_scale).rgb;
	return x_sample * weights.x + y_sample * weights.y + z_sample * weights.z;
}
void fragment() {
	vec3 n = normalize(local_normal);
	vec3 grass = triplanar_sample(grass_texture, local_position, n);
	vec3 stone = triplanar_sample(stone_texture, local_position, n);
	float stone_mask = smoothstep(0.08, 0.92, COLOR.a);
	ALBEDO = mix(grass, stone, stone_mask) * COLOR.rgb;
	ROUGHNESS = 1.0;
}
"""
	return shader


func get_stone_texture() -> Texture2D:
	if _stone_texture_cache == null:
		_stone_texture_cache = create_stone_texture()
	return _stone_texture_cache


static func create_stone_texture() -> Texture2D:
	# Layered mineral grain, fine fractures and restrained warm/cool stone variation.
	const texture_size := 512
	var broad := FastNoiseLite.new()
	broad.seed = 73191
	broad.frequency = 0.038
	broad.fractal_octaves = 3
	broad.fractal_gain = 0.58
	var fine := FastNoiseLite.new()
	fine.seed = 73192
	fine.frequency = 0.22
	fine.fractal_octaves = 2
	var image := Image.create(texture_size, texture_size, false, Image.FORMAT_RGBA8)
	for y in range(texture_size):
		for x in range(texture_size):
			var fx := float(x)
			var fy := float(y)
			var broad_value := broad.get_noise_2d(fx, fy)
			var fine_value := fine.get_noise_2d(fx * 1.35, fy * 1.35)
			var strata := sin(fy * 0.31 + broad_value * 3.2 + sin(fx * 0.045) * 1.4)
			var fracture := 1.0 - smoothstep(0.90, 0.985, absf(sin(fx * 0.17 + fy * 0.11 + broad_value * 2.0)))
			var amount := clampf(0.50 + broad_value * 0.22 + fine_value * 0.12 + strata * 0.055 - fracture * 0.12, 0.0, 1.0)
			var mineral := Color(0.31, 0.30, 0.27).lerp(Color(0.67, 0.64, 0.57), amount)
			image.set_pixel(x, y, mineral)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _create_grass_ground_texture() -> Texture2D:
	# Higher-resolution procedural ground texture: grass fibres and natural mottling.
	# Mipmaps and triplanar mapping keep detail stable on mobile and avoid UV seams.
	const texture_size := 512
	var image := Image.create(texture_size, texture_size, false, Image.FORMAT_RGBA8)
	var broad := FastNoiseLite.new()
	broad.seed = 61241
	broad.frequency = 0.035
	broad.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = 61242
	fine.frequency = 0.19
	fine.fractal_octaves = 2
	var micro := FastNoiseLite.new()
	micro.seed = 61243
	micro.frequency = 0.57
	micro.fractal_octaves = 2
	for y in range(texture_size):
		for x in range(texture_size):
			var broad_value := broad.get_noise_2d(float(x), float(y))
			var fine_value := fine.get_noise_2d(float(x), float(y))
			var micro_value := micro.get_noise_2d(float(x), float(y))
			var fibre := 1.0 - smoothstep(0.02, 0.20, absf(sin(float(x) * 0.47 + sin(float(y) * 0.075) * 1.3)))
			var variation := broad_value * 0.082 + fine_value * 0.062 + micro_value * 0.028 - fibre * 0.115
			image.set_pixel(x, y, Color(
				clampf(0.80 + variation * 0.92, 0.54, 0.98),
				clampf(0.89 + variation * 1.14, 0.60, 1.0),
				clampf(0.69 + variation * 0.98, 0.44, 0.92),
				1.0
			))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _terrain_color(height: float, slope: float, local_x: float, local_z: float) -> Color:
	var normalized := clampf((height - _min_height) / maxf(_max_height - _min_height, 1.0), 0.0, 1.0)
	# Base vegetation shifts gradually with elevation; no geometry or DEM values are altered.
	var color := Color(0.16, 0.25, 0.13).lerp(Color(0.30, 0.37, 0.19), normalized)
	if normalized < 0.12:
		color = color.lerp(Color(0.39, 0.36, 0.25), 0.38)
	elif normalized > 0.78:
		color = color.lerp(Color(0.34, 0.36, 0.27), 0.28)

	# Exposed steep faces become muted stone; gentler slopes retain forest ground cover.
	if slope > 0.92:
		color = Color(0.39, 0.38, 0.34).lerp(Color(0.48, 0.46, 0.41), normalized * 0.45)
	elif slope > 0.58:
		color = color.lerp(Color(0.38, 0.36, 0.30), clampf((slope - 0.58) / 0.55, 0.0, 0.72))
	elif slope > 0.30:
		color = color.lerp(Color(0.25, 0.27, 0.19), 0.22)

	# Fine deterministic mottling breaks up large flat color patches without runtime noise textures.
	var variation := sin(local_x * 0.071 + sin(local_z * 0.037)) * cos(local_z * 0.053 - local_x * 0.019)
	var tint := 1.0 + variation * 0.055
	color.r *= tint
	color.g *= tint
	color.b *= tint
	# Natural steep terrain remains ground-covered. Only the separate cut-face
	# mask written for newly engineered excavation surfaces selects stone.
	return Color(color.r, color.g, color.b, 0.0)

func _configure_cement_plant_grade_smoothing(_route_points: PackedVector3Array) -> void:
	# Preserve original route elevations. Only transverse cut/fill is allowed.
	_grade_smoothing_ready = false
	_grade_smoothing_distances.clear()
	_grade_smoothing_corrections.clear()
	print("LONGITUDINAL PROFILE: source elevations preserved; grade smoothing disabled.")

func _sample_horizontal_route(points: PackedVector3Array, target_distance: float) -> Vector3:
	var remaining := maxf(target_distance, 0.0)
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var segment_length := Vector2(b.x - a.x, b.z - a.z).length()
		if segment_length < 0.001:
			continue
		if remaining <= segment_length:
			return a.lerp(b, clampf(remaining / segment_length, 0.0, 1.0))
		remaining -= segment_length
	return points[points.size() - 1]

func _grade_correction_for_local_position(_local_position: Vector3) -> float:
	return 0.0

func _refined_grid_neighbor_height(
	column: int, row: int, sub_column: int, sub_row: int, fallback_position: Vector3
) -> float:
	var target_column := column
	var target_row := row
	var local_column := sub_column
	var local_row := sub_row
	var subdivisions := CROSSFALL_CELL_SUBDIVISIONS
	if local_column < 0:
		target_column -= 1
		local_column += subdivisions
	elif local_column > subdivisions:
		target_column += 1
		local_column -= subdivisions
	if local_row < 0:
		target_row -= 1
		local_row += subdivisions
	elif local_row > subdivisions:
		target_row += 1
		local_row -= subdivisions
	var neighbor_key := Vector2i(target_column, target_row)
	var neighbor_heights: PackedFloat32Array = _factory_cut_fill_refined_heights.get(neighbor_key, PackedFloat32Array())
	if not neighbor_heights.is_empty():
		var row_width := subdivisions + 1
		return neighbor_heights[local_row * row_width + local_column]
	# Refinement selection includes a halo wider than the active crossfall
	# blend. Outside that halo the correction is exactly zero, so coarse DEM
	# sampling is the matching boundary condition for the normal stencil.
	return _base_mesh_height_for_local_position(fallback_position)


func _create_mesh(parent: Node) -> MeshInstance3D:
	var start_x := TILE_X_MIN * TILE_SIZE
	var end_x := (TILE_X_MAX + 1) * TILE_SIZE - 1
	var start_y := TILE_Y_MIN * TILE_SIZE
	var end_y := (TILE_Y_MAX + 1) * TILE_SIZE - 1
	var columns := int(ceil(float(end_x - start_x) / PIXEL_STEP)) + 1
	var rows := int(ceil(float(end_y - start_y) / PIXEL_STEP)) + 1
	_mesh_grid_start_x = float(start_x)
	_mesh_grid_start_y = float(start_y)
	_mesh_grid_end_x = float(end_x)
	_mesh_grid_end_y = float(end_y)
	_mesh_grid_columns = columns
	_mesh_grid_rows = rows
	_mesh_height_grid.resize(columns * rows)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var mesh_stage_started_msec := Time.get_ticks_msec()
	vertices.resize(columns * rows)
	normals.resize(columns * rows)
	colors.resize(columns * rows)

	for row in range(rows):
		for column in range(columns):
			var px := mini(start_x + column * PIXEL_STEP, end_x)
			var py := mini(start_y + row * PIXEL_STEP, end_y)
			var local_x := (float(px) - _origin_pixel.x) / _pixel_scale * _ground_scale
			var local_z := ((float(py) - _origin_pixel.y) / _pixel_scale * _ground_scale)
			var local_position := Vector3(local_x, 0.0, local_z)
			var elevation := _height_at_global_pixel(px, py) - _base_height + _grade_correction_for_local_position(local_position)
			var west_position := local_position + Vector3.LEFT * (float(PIXEL_STEP) / _pixel_scale * _ground_scale)
			var east_position := local_position + Vector3.RIGHT * (float(PIXEL_STEP) / _pixel_scale * _ground_scale)
			var north_position := local_position + Vector3.FORWARD * (float(PIXEL_STEP) / _pixel_scale * _ground_scale)
			var south_position := local_position + Vector3.BACK * (float(PIXEL_STEP) / _pixel_scale * _ground_scale)
			var west := _height_at_global_pixel(px - PIXEL_STEP, py) - _base_height + _grade_correction_for_local_position(west_position)
			var east := _height_at_global_pixel(px + PIXEL_STEP, py) - _base_height + _grade_correction_for_local_position(east_position)
			var north := _height_at_global_pixel(px, py - PIXEL_STEP) - _base_height + _grade_correction_for_local_position(north_position)
			var south := _height_at_global_pixel(px, py + PIXEL_STEP) - _base_height + _grade_correction_for_local_position(south_position)
			var meters_per_sample := float(PIXEL_STEP) / _pixel_scale * _ground_scale
			var dx := (east - west) / (2.0 * meters_per_sample)
			var dz := (south - north) / (2.0 * meters_per_sample)
			var slope := Vector2(dx, dz).length()
			var index := row * columns + column
			_mesh_height_grid[index] = elevation
			vertices[index] = Vector3(local_x, elevation, local_z)
			normals[index] = Vector3(-dx, 1.0, -dz).normalized()
			colors[index] = _terrain_color(_height_at_global_pixel(px, py), slope, local_x, local_z)
		if row % 8 == 0:
			await parent.get_tree().process_frame

	print("STARTUP: DEM MESH VERTEX/HEIGHT/NORMAL PASS: %.2f s (%d vertices)" % [float(Time.get_ticks_msec() - mesh_stage_started_msec) / 1000.0, vertices.size()])
	mesh_stage_started_msec = Time.get_ticks_msec()
	var refined_cut_fill_cells := 0
	var maximum_cut_fill_adjustment := 0.0
	var refined_base_heights: Dictionary = {}
	var refined_base_indices: Dictionary = {}
	for row in range(rows - 1):
		var row_indices := PackedInt32Array()
		for column in range(columns - 1):
			var a := row * columns + column
			var b := a + 1
			var c := a + columns
			var d := c + 1
			var min_x := minf(vertices[a].x, vertices[d].x)
			var max_x := maxf(vertices[a].x, vertices[d].x)
			var min_z := minf(vertices[a].z, vertices[d].z)
			var max_z := maxf(vertices[a].z, vertices[d].z)
			if _factory_cut_fill_cell_needs_refinement(min_x, max_x, min_z, max_z):
				refined_cut_fill_cells += 1
				var subdivisions := CROSSFALL_CELL_SUBDIVISIONS
				var refined_base := vertices.size()
				var refined_heights := PackedFloat32Array()
				var base_heights := PackedFloat32Array()
				var refined_vertex_count := (subdivisions + 1) * (subdivisions + 1)
				refined_heights.resize(refined_vertex_count)
				base_heights.resize(refined_vertex_count)
				var cell_key := Vector2i(column, row)
				refined_base_indices[cell_key] = refined_base
				for sub_row in range(subdivisions + 1):
					var fz := float(sub_row) / float(subdivisions)
					for sub_column in range(subdivisions + 1):
						var fx := float(sub_column) / float(subdivisions)
						var local_x := lerpf(vertices[a].x, vertices[b].x, fx)
						var local_z := lerpf(vertices[a].z, vertices[c].z, fz)
						var local_position := Vector3(local_x, 0.0, local_z)
						var sample_index := sub_row * (subdivisions + 1) + sub_column
						var base_height := _base_mesh_height_for_local_position(local_position)
						var elevation := _factory_cut_fill_height(local_position, base_height)
						maximum_cut_fill_adjustment = maxf(maximum_cut_fill_adjustment, absf(elevation - base_height))
						base_heights[sample_index] = base_height
						refined_heights[sample_index] = elevation
						vertices.append(Vector3(local_x, elevation, local_z))
						# Normals and color masks are filled in a second pass from
						# neighboring refined vertices. This avoids four additional
						# route/crossfall searches per vertex without changing heights.
						normals.append(Vector3.UP)
						colors.append(Color.WHITE)
				_factory_cut_fill_refined_heights[cell_key] = refined_heights
				refined_base_heights[cell_key] = base_heights
				for sub_row in range(subdivisions):
					for sub_column in range(subdivisions):
						var p00 := refined_base + sub_row * (subdivisions + 1) + sub_column
						var p10 := p00 + 1
						var p01 := p00 + subdivisions + 1
						var p11 := p01 + 1
						row_indices.append(p00)
						row_indices.append(p01)
						row_indices.append(p10)
						row_indices.append(p10)
						row_indices.append(p01)
						row_indices.append(p11)
			else:
				row_indices.append(a)
				row_indices.append(c)
				row_indices.append(b)
				row_indices.append(b)
				row_indices.append(c)
				row_indices.append(d)
		indices.append_array(row_indices)
		if row % 32 == 0:
			await parent.get_tree().process_frame
	var refined_normal_started_msec := Time.get_ticks_msec()
	for cell_key_value in _factory_cut_fill_refined_heights.keys():
		var cell_key: Vector2i = cell_key_value
		var column := cell_key.x
		var row := cell_key.y
		var a := row * columns + column
		var b := a + 1
		var c := a + columns
		var refined_base: int = refined_base_indices[cell_key]
		var refined_heights: PackedFloat32Array = _factory_cut_fill_refined_heights[cell_key]
		var base_heights: PackedFloat32Array = refined_base_heights[cell_key]
		var cell_step_x := (vertices[b].x - vertices[a].x) / float(CROSSFALL_CELL_SUBDIVISIONS)
		var cell_step_z := (vertices[c].z - vertices[a].z) / float(CROSSFALL_CELL_SUBDIVISIONS)
		var row_width := CROSSFALL_CELL_SUBDIVISIONS + 1
		for sub_row in range(row_width):
			for sub_column in range(row_width):
				var sample_index := sub_row * row_width + sub_column
				var local_position := vertices[refined_base + sample_index]
				var west := refined_heights[sample_index - 1] if sub_column > 0 else _refined_grid_neighbor_height(column, row, sub_column - 1, sub_row, local_position + Vector3.LEFT * cell_step_x)
				var east := refined_heights[sample_index + 1] if sub_column < CROSSFALL_CELL_SUBDIVISIONS else _refined_grid_neighbor_height(column, row, sub_column + 1, sub_row, local_position + Vector3.RIGHT * cell_step_x)
				var north := refined_heights[sample_index - row_width] if sub_row > 0 else _refined_grid_neighbor_height(column, row, sub_column, sub_row - 1, local_position + Vector3.FORWARD * cell_step_z)
				var south := refined_heights[sample_index + row_width] if sub_row < CROSSFALL_CELL_SUBDIVISIONS else _refined_grid_neighbor_height(column, row, sub_column, sub_row + 1, local_position + Vector3.BACK * cell_step_z)
				var dx := (east - west) / maxf(2.0 * cell_step_x, 0.001)
				var dz := (south - north) / maxf(2.0 * cell_step_z, 0.001)
				var slope := Vector2(dx, dz).length()
				var elevation := refined_heights[sample_index]
				var base_height := base_heights[sample_index]
				var vertex_index := refined_base + sample_index
				normals[vertex_index] = Vector3(-dx, 1.0, -dz).normalized()
				var vertex_color := _terrain_color(elevation + _base_height, slope, local_position.x, local_position.z)
				vertex_color.a = _cut_face_stone_mask(base_height, elevation, slope)
				colors[vertex_index] = vertex_color
	print("STARTUP: DEM REFINED NORMAL/COLOR PASS: %.2f s (%d cells)." % [
		float(Time.get_ticks_msec() - refined_normal_started_msec) / 1000.0,
		_factory_cut_fill_refined_heights.size()
	])
	print("CROSSFALL TERRAIN REFINEMENT: refined_cells=%d, subdivisions=%dx%d, maximum terrain adjustment=%.2fm." % [
		refined_cut_fill_cells, CROSSFALL_CELL_SUBDIVISIONS,
		CROSSFALL_CELL_SUBDIVISIONS, maximum_cut_fill_adjustment
	])

	print("STARTUP: DEM MESH INDEX PASS: %.2f s (%d triangles)" % [float(Time.get_ticks_msec() - mesh_stage_started_msec) / 1000.0, indices.size() / 3])
	mesh_stage_started_msec = Time.get_ticks_msec()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	print("STARTUP: DEM ARRAYMESH UPLOAD: %.2f s" % (float(Time.get_ticks_msec() - mesh_stage_started_msec) / 1000.0))
	var instance := MeshInstance3D.new()
	instance.mesh = array_mesh
	return instance
