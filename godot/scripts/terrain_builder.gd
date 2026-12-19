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

var _tiles: Dictionary = {}
var _raw_diagnostic_tiles: Dictionary = {}
var _origin_pixel := Vector2.ZERO
var _pixel_scale := float((1 << TILE_ZOOM) * TILE_SIZE) / EARTH_CIRCUMFERENCE
var _ground_scale := 1.0
var _base_height := 0.0
var _min_height := INF
var _max_height := -INF

func build(route_origin_lon: float, route_origin_lat: float, parent: Node) -> Dictionary:
	_tiles.clear()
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

	var min_px := TILE_X_MIN * TILE_SIZE
	var max_px := (TILE_X_MAX + 1) * TILE_SIZE - 1
	var min_py := TILE_Y_MIN * TILE_SIZE
	var max_py := (TILE_Y_MAX + 1) * TILE_SIZE - 1
	for py in range(min_py, max_py + 1, PIXEL_STEP):
		for px in range(min_px, max_px + 1, PIXEL_STEP):
			var h := _height_at_global_pixel(px, py)
			_min_height = minf(_min_height, h)
			_max_height = maxf(_max_height, h)
	if not is_finite(_min_height) or not is_finite(_max_height) or _max_height - _min_height < 0.5:
		return {"ok": false, "error": "DEM содержит недостоверный диапазон высот"}
	_base_height = _min_height

	var mesh_instance := _create_mesh()
	mesh_instance.name = "DEM_Terrain_15_Offline"
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "DEM_Terrain_Collision"
	var collision := CollisionShape3D.new()
	var terrain_shape := mesh_instance.mesh.create_trimesh_shape() as ConcavePolygonShape3D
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
	var py := _origin_pixel.y - local_position.z * _pixel_scale / _ground_scale
	return _height_at_global_pixel(px, py) - _base_height

## Samples the exact piecewise-triangle surface used by the rendered/collidable DEM mesh.
## This keeps the road and vehicle spawn heights aligned with the coarse terrain mesh,
## rather than with the higher-resolution raw DEM samples.
func mesh_height_for_local_position(local_position: Vector3) -> float:
	var px := clampf(_origin_pixel.x + local_position.x * _pixel_scale / _ground_scale,
		float(TILE_X_MIN * TILE_SIZE), float((TILE_X_MAX + 1) * TILE_SIZE - 1))
	var py := clampf(_origin_pixel.y - local_position.z * _pixel_scale / _ground_scale,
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
	var h00 := _height_at_global_pixel(x0, y0)
	var h10 := _height_at_global_pixel(x1, y0)
	var h01 := _height_at_global_pixel(x0, y1)
	var h11 := _height_at_global_pixel(x1, y1)
	var height := 0.0
	if fx + fy <= 1.0:
		height = h00 + fy * (h01 - h00) + fx * (h10 - h00)
	else:
		height = h11 + (1.0 - fy) * (h10 - h11) + (1.0 - fx) * (h01 - h11)
	return height - _base_height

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
	var image: Image = _tiles.get(Vector2i(tile_x, tile_y))
	if image == null:
		return 0.0
	var pixel_x := posmod(sample_x, TILE_SIZE)
	var pixel_y := posmod(sample_y, TILE_SIZE)
	var color := image.get_pixel(pixel_x, pixel_y)
	# Mapzen Terrarium encoding: elevation = R*256 + G + B/256 - 32768.
	return color.r * 255.0 * 256.0 + color.g * 255.0 + color.b * 255.0 / 256.0 - 32768.0

func raw_file_height_for_local_position(local_position: Vector3) -> float:
	var px := _origin_pixel.x + local_position.x * _pixel_scale / _ground_scale
	var py := _origin_pixel.y - local_position.z * _pixel_scale / _ground_scale
	return _raw_file_height_at_global_pixel(px, py) - _base_height

func pixel_neighborhood_for_local_position(local_position: Vector3, radius: int = 3) -> String:
	var px := _origin_pixel.x + local_position.x * _pixel_scale / _ground_scale
	var py := _origin_pixel.y - local_position.z * _pixel_scale / _ground_scale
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
	var sample_x := clampi(global_px, TILE_X_MIN * TILE_SIZE, (TILE_X_MAX + 1) * TILE_SIZE - 1)
	var sample_y := clampi(global_py, TILE_Y_MIN * TILE_SIZE, (TILE_Y_MAX + 1) * TILE_SIZE - 1)
	var tile_x := floori(float(sample_x) / TILE_SIZE)
	var tile_y := floori(float(sample_y) / TILE_SIZE)
	var key := Vector2i(tile_x, tile_y)
	var image: Image = _raw_diagnostic_tiles.get(key)
	if image == null:
		var path := "%s/%d_%d_%d.png" % [DEM_DIR, TILE_ZOOM, tile_x, tile_y]
		image = Image.load_from_file(path)
		if image == null or image.is_empty():
			return 0.0
		_raw_diagnostic_tiles[key] = image
	var color := image.get_pixel(posmod(sample_x, TILE_SIZE), posmod(sample_y, TILE_SIZE))
	return color.r * 255.0 * 256.0 + color.g * 255.0 + color.b * 255.0 / 256.0 - 32768.0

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
	return color

func _create_mesh() -> MeshInstance3D:
	var start_x := TILE_X_MIN * TILE_SIZE
	var end_x := (TILE_X_MAX + 1) * TILE_SIZE - 1
	var start_y := TILE_Y_MIN * TILE_SIZE
	var end_y := (TILE_Y_MAX + 1) * TILE_SIZE - 1
	var columns := int(ceil(float(end_x - start_x) / PIXEL_STEP)) + 1
	var rows := int(ceil(float(end_y - start_y) / PIXEL_STEP)) + 1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	vertices.resize(columns * rows)
	normals.resize(columns * rows)
	colors.resize(columns * rows)

	for row in range(rows):
		for column in range(columns):
			var px := mini(start_x + column * PIXEL_STEP, end_x)
			var py := mini(start_y + row * PIXEL_STEP, end_y)
			var local_x := (float(px) - _origin_pixel.x) / _pixel_scale * _ground_scale
			var local_z := -((float(py) - _origin_pixel.y) / _pixel_scale * _ground_scale)
			var elevation := _height_at_global_pixel(px, py) - _base_height
			var west := _height_at_global_pixel(px - PIXEL_STEP, py)
			var east := _height_at_global_pixel(px + PIXEL_STEP, py)
			var north := _height_at_global_pixel(px, py - PIXEL_STEP)
			var south := _height_at_global_pixel(px, py + PIXEL_STEP)
			var meters_per_sample := float(PIXEL_STEP) / _pixel_scale * _ground_scale
			var dx := (east - west) / (2.0 * meters_per_sample)
			var dz := (north - south) / (2.0 * meters_per_sample)
			var slope := Vector2(dx, dz).length()
			var index := row * columns + column
			vertices[index] = Vector3(local_x, elevation, local_z)
			normals[index] = Vector3(-dx, 1.0, -dz).normalized()
			colors[index] = _terrain_color(_height_at_global_pixel(px, py), slope, local_x, local_z)

	for row in range(rows - 1):
		for column in range(columns - 1):
			var a := row * columns + column
			var b := a + 1
			var c := a + columns
			var d := c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.mesh = array_mesh
	return instance
