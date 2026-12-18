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

var _tiles: Dictionary = {}
var _origin_pixel := Vector2.ZERO
var _pixel_scale := float((1 << TILE_ZOOM) * TILE_SIZE) / EARTH_CIRCUMFERENCE
var _base_height := 0.0

func build(route_origin_lon: float, route_origin_lat: float, parent: Node) -> Dictionary:
	var cache_dir := ProjectSettings.globalize_path("user://dem_cache")
	var dir_error := DirAccess.make_dir_recursive_absolute(cache_dir)
	if dir_error != OK and dir_error != ERR_ALREADY_EXISTS:
		return {"ok": false, "error": "Не удалось создать каталог кэша DEM: " + error_string(dir_error)}
	_origin_pixel = _geo_to_global_pixel(route_origin_lon, route_origin_lat)
	var pending_requests: Array[Dictionary] = []

	for tile_y in range(TILE_Y_MIN, TILE_Y_MAX + 1):
		for tile_x in range(TILE_X_MIN, TILE_X_MAX + 1):
			var key := Vector2i(tile_x, tile_y)
			var cache_path := _cache_path(tile_x, tile_y)
			var cached := _load_cached_tile(cache_path)
			if cached != null:
				_tiles[key] = cached
				continue

			var request := HTTPRequest.new()
			request.timeout = 25.0
			parent.add_child(request)
			var url := "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/%d/%d/%d.png" % [TILE_ZOOM, tile_x, tile_y]
			var error := request.request(url)
			if error != OK:
				request.queue_free()
				_cleanup_requests(pending_requests)
				return {"ok": false, "error": "Не удалось запустить загрузку DEM tile %d/%d/%d" % [TILE_ZOOM, tile_x, tile_y]}
			pending_requests.append({"request": request, "key": key, "cache_path": cache_path})

	var expected_tiles := (TILE_X_MAX - TILE_X_MIN + 1) * (TILE_Y_MAX - TILE_Y_MIN + 1)
	if _tiles.size() + pending_requests.size() != expected_tiles:
		_cleanup_requests(pending_requests)
		return {"ok": false, "error": "Неполный набор DEM-тайлов: %d из %d" % [_tiles.size() + pending_requests.size(), expected_tiles]}

	for task in pending_requests:
		var request: HTTPRequest = task["request"]
		var response: Array = await request.request_completed
		request.queue_free()
		if response.size() < 4 or response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
			_cleanup_requests(pending_requests)
			return {"ok": false, "error": "Сервер высот не ответил успешно для тайла " + str(task["key"])}
		var image := Image.new()
		if image.load_png_from_buffer(response[3]) != OK:
			_cleanup_requests(pending_requests)
			return {"ok": false, "error": "Повреждён PNG тайла " + str(task["key"])}
		_tiles[task["key"]] = image
		var cache_file := FileAccess.open(task["cache_path"], FileAccess.WRITE)
		if cache_file != null:
			cache_file.store_buffer(response[3])

	var min_height := INF
	var max_height := -INF
	for py in range(TILE_Y_MIN * TILE_SIZE, (TILE_Y_MAX + 1) * TILE_SIZE, PIXEL_STEP):
		for px in range(TILE_X_MIN * TILE_SIZE, (TILE_X_MAX + 1) * TILE_SIZE, PIXEL_STEP):
			var h := _height_at_global_pixel(px, py)
			min_height = minf(min_height, h)
			max_height = maxf(max_height, h)
	_base_height = min_height

	var mesh_instance := _create_mesh()
	mesh_instance.name = "DEM_Terrain_15"
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.20, 0.30, 0.17)
	material.roughness = 1.0
	mesh_instance.material_override = material
	parent.add_child(mesh_instance)

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "DEM_Terrain_Collision"
	var collision := CollisionShape3D.new()
	collision.shape = mesh_instance.mesh.create_trimesh_shape()
	terrain_body.add_child(collision)
	parent.add_child(terrain_body)

	return {
		"ok": true,
		"mesh": mesh_instance,
		"min_height": min_height,
		"max_height": max_height,
		"base_height": _base_height
	}

func height_for_local_position(local_position: Vector3) -> float:
	var px := _origin_pixel.x + local_position.x * _pixel_scale
	var py := _origin_pixel.y - local_position.z * _pixel_scale
	return _height_at_global_pixel(px, py) - _base_height

func _geo_to_global_pixel(lon_deg: float, lat_deg: float) -> Vector2:
	var n := float(1 << TILE_ZOOM)
	var lon := deg_to_rad(lon_deg)
	var lat := deg_to_rad(clampf(lat_deg, -85.0, 85.0))
	var x := (lon + PI) / (2.0 * PI) * n * TILE_SIZE
	var y := (1.0 - log(tan(PI * 0.25 + lat * 0.5)) / PI) * 0.5 * n * TILE_SIZE
	return Vector2(x, y)

func _cache_path(tile_x: int, tile_y: int) -> String:
	return "user://dem_cache/%d_%d_%d.png" % [TILE_ZOOM, tile_x, tile_y]

func _load_cached_tile(cache_path: String) -> Image:
	if not FileAccess.file_exists(cache_path):
		return null
	var cached := Image.new()
	if cached.load(cache_path) == OK:
		return cached
	return null

func _cleanup_requests(tasks: Array[Dictionary]) -> void:
	for task in tasks:
		var request: HTTPRequest = task["request"]
		if is_instance_valid(request):
			request.queue_free()

func _height_at_global_pixel(global_px: float, global_py: float) -> float:
	var x0 := floori(global_px)
	var y0 := floori(global_py)
	var fx := global_px - float(x0)
	var fy := global_py - float(y0)
	var h00 := _height_at_integer_pixel(x0, y0)
	var h10 := _height_at_integer_pixel(x0 + 1, y0)
	var h01 := _height_at_integer_pixel(x0, y0 + 1)
	var h11 := _height_at_integer_pixel(x0 + 1, y0 + 1)
	var top := lerpf(h00, h10, fx)
	var bottom := lerpf(h01, h11, fx)
	return lerpf(top, bottom, fy)

func _height_at_integer_pixel(global_px: int, global_py: int) -> float:
	var tile_x := floori(float(global_px) / TILE_SIZE)
	var tile_y := floori(float(global_py) / TILE_SIZE)
	var image: Image = _tiles.get(Vector2i(tile_x, tile_y))
	if image == null:
		return 0.0
	var pixel_x := posmod(global_px, TILE_SIZE)
	var pixel_y := posmod(global_py, TILE_SIZE)
	var color := image.get_pixel(pixel_x, pixel_y)
	return color.r * 255.0 * 256.0 + color.g * 255.0 + color.b * 255.0 / 256.0 - 32768.0

func _create_mesh() -> MeshInstance3D:
	var start_x := TILE_X_MIN * TILE_SIZE
	var end_x := (TILE_X_MAX + 1) * TILE_SIZE
	var start_y := TILE_Y_MIN * TILE_SIZE
	var end_y := (TILE_Y_MAX + 1) * TILE_SIZE
	var columns := int(ceil(float(end_x - start_x) / PIXEL_STEP)) + 1
	var rows := int(ceil(float(end_y - start_y) / PIXEL_STEP)) + 1

	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(columns * rows)

	for row in range(rows):
		for column in range(columns):
			var px := mini(start_x + column * PIXEL_STEP, end_x - 1)
			var py := mini(start_y + row * PIXEL_STEP, end_y - 1)
			var local_x := (float(px) - _origin_pixel.x) / _pixel_scale
			var local_z := -((float(py) - _origin_pixel.y) / _pixel_scale)
			var elevation := _height_at_global_pixel(px, py) - _base_height
			vertices[row * columns + column] = Vector3(local_x, elevation, local_z)

	for row in range(rows - 1):
		for column in range(columns - 1):
			var a := row * columns + column
			var b := a + 1
			var c := a + columns
			var d := c + 1
			indices.append_array(PackedInt32Array([a, b, c, b, d, c]))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.mesh = array_mesh
	return instance
