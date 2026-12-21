extends Node3D

const ROUTE_PATH := "res://tracks/nakhodka/route.geojson"
const SPLASH_IMAGE_PATH := "res://assets/ui/main_menu_background.png"
const LEGACY_SPLASH_IMAGE_PATH := "res://assets/ui/nakhodka_loading_splash.jpg.b64"
const ROAD_WIDTH := 6.0
const LEVORG_MODEL: PackedScene = preload("res://scenes/vehicles/levorg_vm4_glb.tscn")
const HONDA_MODEL: PackedScene = preload("res://scenes/vehicles/honda_crz_zf2_glb.tscn")
const CHECKPOINT_INTERVAL := 200.0

var _player: VehicleController
var _rival: VehicleController
var _route_points := PackedVector3Array()
var _checkpoint_positions: Array[Vector3] = []
var _checkpoint_forwards: Array[Vector3] = []
var _next_checkpoint := 0
var _race_started_msec := 0
var _race_finished := false
var _speed_label: Label
var _time_label: Label
var _progress_label: Label
var _result_label: Label
var _selection_layer: CanvasLayer
var _race_setup_complete := false
var _terrain_builder: TerrainBuilder
var _loading_layer: CanvasLayer
var _loading_label: Label
var _loading_bar: ProgressBar
var _startup_started_msec := 0

func _ready() -> void:
	_startup_started_msec = Time.get_ticks_msec()
	var loading_screen_started_msec := Time.get_ticks_msec()
	_create_startup_loading_screen()
	_log_startup("DONE LOADING SCREEN SETUP: %.2f s" % (float(Time.get_ticks_msec() - loading_screen_started_msec) / 1000.0))
	await _set_startup_stage("Подготовка окружения…", 0.03)
	var stage_started_msec := Time.get_ticks_msec()
	_setup_environment()
	_log_startup("DONE ENVIRONMENT SETUP: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	await _set_startup_stage("Чтение маршрута…", 0.08)
	stage_started_msec = Time.get_ticks_msec()
	var route_bundle := RouteLoader.load_route_data(ROUTE_PATH)
	_log_startup("DONE ROUTE LOAD/PARSE: %.2f s (%d points)" % [float(Time.get_ticks_msec() - stage_started_msec) / 1000.0, int(route_bundle.get("points", PackedVector3Array()).size())])
	var route_points: PackedVector3Array = route_bundle.get("points", PackedVector3Array())
	if route_points.size() < 2:
		if is_instance_valid(_loading_layer):
			_loading_layer.queue_free()
			_loading_layer = null
		push_error("Validated real-road route is not bundled; refusing to load a placeholder track.")
		_show_world_data_error("Не найдена проверенная геометрия трассы. Игра не подменяет её прямыми линиями или выдуманными точками.")
		return

	var route_data: Vector2 = route_bundle.get("origin", Vector2.ZERO)
	set_meta("route_origin", route_data)
	_terrain_builder = TerrainBuilder.new()
	var terrain_builder := _terrain_builder
	await _set_startup_stage("Загрузка высот DEM…", 0.12)
	var terrain_started_msec := Time.get_ticks_msec()
	var terrain_result: Dictionary = await terrain_builder.build(
		float(route_data.x), float(route_data.y), self, route_points
	)
	_log_startup("DONE DEM: %.2f s" % (float(Time.get_ticks_msec() - terrain_started_msec) / 1000.0))
	if not terrain_result.get("ok", false):
		if is_instance_valid(_loading_layer):
			_loading_layer.queue_free()
			_loading_layer = null
		push_error("DEM terrain unavailable: " + str(terrain_result.get("error", "unknown error")))
		_show_world_data_error(str(terrain_result.get("error", "unknown error")))
		return

	await _set_startup_stage("Построение дороги…", 0.68)
	stage_started_msec = Time.get_ticks_msec()
	for i in range(route_points.size()):
		route_points[i].y = terrain_builder.mesh_height_for_local_position(route_points[i]) + 0.468
		if i % 128 == 0:
			await get_tree().process_frame
	_route_points = route_points
	_log_startup("DONE ROUTE HEIGHT ALIGNMENT: %.2f s (%d points)" % [float(Time.get_ticks_msec() - stage_started_msec) / 1000.0, route_points.size()])

	stage_started_msec = Time.get_ticks_msec()
	var asphalt := RoadBuilder.create_asphalt_material()
	_log_startup("DONE ASPHALT TEXTURE/MATERIAL: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	# Dense longitudinal sampling is required across every engineered
	# crossfall zone and its fade tie-ins, not only the original factory trial.
	var cut_fill_road_ranges: Array[Vector2] = [
		Vector2(1308.0, 1434.5),
		Vector2(1450.5, 1454.5),
		Vector2(1845.5, 1972.0),
		Vector2(1983.0, 2077.0),
		Vector2(2153.0, 2269.5),
		Vector2(2403.0, 2414.5),
		Vector2(2444.5, 2495.5),
		Vector2(2539.5, 2680.5),
		Vector2(2685.0, 2885.0),
		Vector2(2892.0, 3380.5),
		Vector2(4560.0, 4605.0)
	]
	# The isolated DEM peak around 1452.5 m needs a tighter 2.5 cm
	# longitudinal interval and 96 lateral strips to follow its narrow facets.
	var fine_cut_fill_road_ranges: Array[Vector2] = [Vector2(1450.5, 1454.5)]
	await _set_startup_stage("Формирование асфальтового полотна…", 0.695)
	var road_started_msec := Time.get_ticks_msec()
	var road := await RoadBuilder.build_road(
		route_points, ROAD_WIDTH, 0.008, asphalt, terrain_builder, 0.060,
		0.5, 24, 4560.0, 4605.0, 0.1, self, 2685.0, 2885.0, 0.1,
		cut_fill_road_ranges, 0.1, 48, fine_cut_fill_road_ranges, 0.025, 96
	)
	_log_startup("DONE ASPHALT MESH: %.2f s" % (float(Time.get_ticks_msec() - road_started_msec) / 1000.0))
	road.name = "CanonicalRoadCenterline"
	add_child(road)
	await _set_startup_stage("Создание физики дорожного полотна…", 0.715)
	var collision_started_msec := Time.get_ticks_msec()
	RoadBuilder.add_mesh_collision(road, self)
	_log_startup("DONE ROAD COLLISION: %.2f s" % (float(Time.get_ticks_msec() - collision_started_msec) / 1000.0))
	await _set_startup_stage("Формирование обочин и разметки…", 0.735)
	var details_started_msec := Time.get_ticks_msec()
	await RoadBuilder.add_road_details(route_points, ROAD_WIDTH, self, terrain_builder, 0.060)
	_log_startup("DONE ROAD DETAILS: %.2f s" % (float(Time.get_ticks_msec() - details_started_msec) / 1000.0))
	await _set_startup_stage("Загрузка зданий и окружения…", 0.76)

	var context_started_msec := Time.get_ticks_msec()
	var context_result := await NakhodkaContextBuilder.build_context(
		float(route_data.x), float(route_data.y), terrain_builder, self, route_points, asphalt
	)
	_log_startup("DONE CONTEXT: %.2f s" % (float(Time.get_ticks_msec() - context_started_msec) / 1000.0))
	if not context_result.get("ok", false):
		push_warning("Local map context unavailable: " + str(context_result.get("error", "unknown error")))
	else:
		print("Loaded local mapped context: %d road/path segments, %d buildings, %d trees, %d grass tufts, %d shrubs and %d collidable rock outcrops." % [int(context_result.get("segments", 0)), int(context_result.get("buildings", 0)), int(context_result.get("vegetation", 0)), int(context_result.get("grass", 0)), int(context_result.get("shrubs", 0)), int(context_result.get("rocks", 0))])

	await _set_startup_stage("Завершение загрузки…", 0.97)
	stage_started_msec = Time.get_ticks_msec()
	_show_vehicle_selection()
	_log_startup("DONE VEHICLE SELECTION UI: %.2f s" % (float(Time.get_ticks_msec() - stage_started_msec) / 1000.0))
	if is_instance_valid(_loading_layer):
		_loading_layer.queue_free()
		_loading_layer = null
	_log_startup("READY")
	print("Loaded canonical route: %d vertices. DEM elevation range: %.1f–%.1f m." % [
		route_points.size(),
		float(terrain_result.min_height),
		float(terrain_result.max_height)
	])


func _create_startup_loading_screen() -> void:
	_loading_layer = CanvasLayer.new()
	_loading_layer.name = "StartupLoading"
	_loading_layer.layer = 100
	add_child(_loading_layer)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.012, 0.025, 0.040, 1.0)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_layer.add_child(backdrop)
	var layout := VBoxContainer.new()
	layout.anchor_left = 0.10
	layout.anchor_top = 0.40
	layout.anchor_right = 0.90
	layout.anchor_bottom = 0.60
	layout.add_theme_constant_override("separation", 18)
	_loading_layer.add_child(layout)
	var title := Label.new()
	title.text = "NAKHODKA ROAD RACE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	layout.add_child(title)
	_loading_label = Label.new()
	_loading_label.text = "Запуск игры…"
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_loading_label)
	_loading_bar = ProgressBar.new()
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 1.0
	_loading_bar.value = 0.0
	_loading_bar.show_percentage = false
	layout.add_child(_loading_bar)
	_log_startup("BEGIN")

func _set_startup_stage(message: String, progress: float) -> void:
	if is_instance_valid(_loading_label):
		_loading_label.text = message
	if is_instance_valid(_loading_bar):
		_loading_bar.value = clampf(progress, 0.0, 1.0)
	_log_startup(message)
	await get_tree().process_frame

func _log_startup(message: String) -> void:
	var file := FileAccess.open("user://startup.log", FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open("user://startup.log", FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	var log_line := "[%d ms] %s" % [Time.get_ticks_msec() - _startup_started_msec, message]
	print("STARTUP: " + log_line)
	file.store_line(log_line)
	file.close()

func _setup_environment() -> void:
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.18, 0.42, 0.72)
	sky_material.sky_horizon_color = Color(0.72, 0.82, 0.9)
	sky_material.ground_bottom_color = Color(0.12, 0.16, 0.12)
	sky_material.ground_horizon_color = Color(0.55, 0.62, 0.58)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	# A very light distance haze separates the far forest from the road without
	# washing out nearby cars, roadside details or the playable driving area.
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.62, 0.70, 0.72)
	environment.fog_density = 0.00055
	environment.fog_sky_affect = 0.22
	environment.fog_aerial_perspective = 0.18
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	sun.name = "WorldSun"
	sun.rotation_degrees = Vector3(-48.0, -28.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	# Keep crisp real-time shadows near the player without rendering the full 5.47 km route.
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 320.0
	add_child(sun)

func _show_world_data_error(message: String) -> void:
	var layer := CanvasLayer.new()
	layer.name = "WorldDataError"
	add_child(layer)
	var label := Label.new()
	label.text = "НЕТ ДАННЫХ МИРА\\n" + message + "\\nПроверьте локальные ресурсы сборки."
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.add_theme_font_size_override("font_size", 22)
	layer.add_child(label)

func _load_splash_texture() -> Texture2D:
	# Prefer the newly uploaded PNG. Keep the original encoded splash as a safe fallback.
	if ResourceLoader.exists(SPLASH_IMAGE_PATH):
		var texture := load(SPLASH_IMAGE_PATH) as Texture2D
		if texture != null:
			return texture
		push_warning("New splash PNG could not be loaded; trying the legacy artwork.")

	if not FileAccess.file_exists(LEGACY_SPLASH_IMAGE_PATH):
		push_warning("Splash artwork is missing; using the built-in menu background.")
		return null
	var encoded := FileAccess.get_file_as_string(LEGACY_SPLASH_IMAGE_PATH).strip_edges()
	if encoded.is_empty():
		push_warning("Legacy splash artwork file is empty.")
		return null
	var image := Image.new()
	var decode_error := image.load_jpg_from_buffer(Marshalls.base64_to_raw(encoded))
	if decode_error != OK:
		push_warning("Legacy splash artwork could not be decoded: %s" % error_string(decode_error))
		return null
	return ImageTexture.create_from_image(image)

func _show_vehicle_selection() -> void:
	_selection_layer = CanvasLayer.new()
	_selection_layer.name = "VehicleSelection"
	_selection_layer.layer = 10
	add_child(_selection_layer)

	# Load the uploaded splash PNG; the legacy base64 artwork remains a fallback.
	var splash_started_msec := Time.get_ticks_msec()
	var splash_texture := _load_splash_texture()
	_log_startup("DONE SPLASH IMAGE LOAD/DECODE: %.2f s" % (float(Time.get_ticks_msec() - splash_started_msec) / 1000.0))
	if splash_texture != null:
		var splash := TextureRect.new()
		splash.name = "NakhodkaSplashBackground"
		splash.texture = splash_texture
		splash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		splash.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_selection_layer.add_child(splash)

	var shade := ColorRect.new()
	shade.color = Color(0.008, 0.018, 0.035, 0.18)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_selection_layer.add_child(shade)

	var header := PanelContainer.new()
	header.name = "NakhodkaSplashTitle"
	header.anchor_left = 0.0
	header.anchor_top = 0.0
	header.anchor_right = 1.0
	header.anchor_bottom = 0.20
	var header_style := StyleBoxFlat.new()
	header_style.bg_color = Color(0.008, 0.018, 0.035, 0.76)
	header_style.corner_radius_bottom_left = 14
	header_style.corner_radius_bottom_right = 14
	header.add_theme_stylebox_override("panel", header_style)
	_selection_layer.add_child(header)
	var header_layout := VBoxContainer.new()
	header_layout.alignment = BoxContainer.ALIGNMENT_CENTER
	header_layout.add_theme_constant_override("separation", 2)
	header.add_child(header_layout)
	var game_title := Label.new()
	game_title.text = "NAKHODKA ROAD RACE"
	game_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_title.add_theme_font_size_override("font_size", 30)
	header_layout.add_child(game_title)
	var game_subtitle := Label.new()
	game_subtitle.text = "РЕАЛЬНЫЕ ДОРОГИ НАХОДКИ • ДВЕ МАШИНЫ • ОДНА ГОНКА"
	game_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_subtitle.add_theme_font_size_override("font_size", 12)
	header_layout.add_child(game_subtitle)

	# Each selection control sits in the lower area directly beneath its car.
	# Separate left/right hit areas keep the artwork and both vehicles unobstructed.
	var levorg_button := Button.new()
	levorg_button.name = "SelectSubaruButton"
	levorg_button.text = "SUBARU LEVORG VM4 2014\nВЫБРАТЬ АВТОМОБИЛЬ"
	levorg_button.anchor_left = 0.525
	levorg_button.anchor_top = 0.855
	levorg_button.anchor_right = 0.945
	levorg_button.anchor_bottom = 0.975
	levorg_button.offset_left = 0.0
	levorg_button.offset_top = 0.0
	levorg_button.offset_right = 0.0
	levorg_button.offset_bottom = 0.0
	levorg_button.custom_minimum_size = Vector2(0, 58)
	levorg_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	levorg_button.add_theme_font_size_override("font_size", 15)
	_style_vehicle_select_button(levorg_button)
	levorg_button.pressed.connect(_start_race.bind(false))
	_selection_layer.add_child(levorg_button)

	var honda_button := Button.new()
	honda_button.name = "SelectHondaButton"
	honda_button.text = "HONDA CR-Z 2013\nВЫБРАТЬ АВТОМОБИЛЬ"
	honda_button.anchor_left = 0.055
	honda_button.anchor_top = 0.855
	honda_button.anchor_right = 0.475
	honda_button.anchor_bottom = 0.975
	honda_button.offset_left = 0.0
	honda_button.offset_top = 0.0
	honda_button.offset_right = 0.0
	honda_button.offset_bottom = 0.0
	honda_button.custom_minimum_size = Vector2(0, 58)
	honda_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	honda_button.add_theme_font_size_override("font_size", 15)
	_style_vehicle_select_button(honda_button)
	honda_button.pressed.connect(_start_race.bind(true))
	_selection_layer.add_child(honda_button)
	levorg_button.grab_focus()

func _style_vehicle_select_button(button: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.012, 0.035, 0.060, 0.88)
	normal.border_color = Color(0.42, 0.72, 0.92, 0.95)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(12)
	normal.content_margin_left = 8.0
	normal.content_margin_right = 8.0
	normal.content_margin_top = 5.0
	normal.content_margin_bottom = 5.0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.035, 0.12, 0.18, 0.96)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.08, 0.20, 0.28, 0.98)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	button.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))


func _start_race(choose_honda: bool) -> void:
	if _race_setup_complete:
		push_warning("Ignoring duplicate vehicle selection; race setup has already completed.")
		return
	if _route_points.size() < 2:
		push_error("Cannot start race: canonical route has fewer than two points.")
		return
	var start_distance := _find_start_grid_distance(_route_points)
	if start_distance < 0.0:
		push_error("Race start cancelled because no collision-free grid was found.")
		return
	if is_instance_valid(_selection_layer):
		_selection_layer.queue_free()
	_selection_layer = null
	var start_position := _sample_route(_route_points, start_distance)
	var start_next := _sample_route(_route_points, minf(_route_length(_route_points), start_distance + 5.0))
	print("Selected stable start grid at %.1f m along route." % start_distance)
	_add_start_car(start_position, start_next, choose_honda)
	_build_race_hud()
	_build_checkpoints(_route_points)
	_build_touch_controls()
	_race_setup_complete = true
	_race_started_msec = Time.get_ticks_msec()
	print("Race selection: player=%s rival=%s" % [
		"Honda CR-Z" if choose_honda else "Subaru Levorg",
		"Subaru Levorg" if choose_honda else "Honda CR-Z"
	])

func _add_start_car(start: Vector3, next_point: Vector3, choose_honda: bool) -> void:
	# Keep the road's vertical grade so the chassis and suspension align to the
	# actual 3D surface at the start line instead of forcing a flat pitch.
	var forward := (next_point - start).normalized()
	forward.y = 0.0
	forward = forward.normalized()
	var side := Vector3(-forward.z, 0.0, forward.x).normalized()
	var player_model: PackedScene = HONDA_MODEL if choose_honda else LEVORG_MODEL
	var rival_model: PackedScene = LEVORG_MODEL if choose_honda else HONDA_MODEL
	var player_name := "Honda_CRZ_Player" if choose_honda else "Levorg_Player"
	var rival_name := "Levorg_Rival" if choose_honda else "Honda_CRZ_Rival"

	_player = VehicleController.new()
	_player.name = player_name
	_player.configure_vehicle(choose_honda)
	_player.vehicle_model_scene = player_model
	_player.model_yaw_offset = PI if choose_honda else 0.0
	_player.enable_camera = true
	# Set the rigid body's initial transform before entering the physics world.
	# Adding it at world origin first can register a transient collision with the DEM.
	_player.transform = Transform3D(
		Basis.looking_at(forward, Vector3.UP),
		start - side * 1.25 + Vector3.UP * _player.get_static_ride_height()
	)
	add_child(_player)

	_rival = VehicleController.new()
	_rival.name = rival_name
	_rival.configure_vehicle(not choose_honda)
	_rival.vehicle_model_scene = rival_model
	_rival.model_yaw_offset = 0.0 if choose_honda else PI
	_rival.enable_camera = false
	_rival.ai_controlled = true
	_rival.transform = Transform3D(
		Basis.looking_at(forward, Vector3.UP),
		start + side * 1.25 + Vector3.UP * _rival.get_static_ride_height()
	)
	add_child(_rival)

	var rival_driver := RivalDriver.new()
	rival_driver.name = "Rival_AI"
	add_child(rival_driver)
	rival_driver.setup(_rival, _route_points)

	_add_start_grid_markings(start, forward, side)
	_checkpoint_positions.append(_player.global_position)
	_checkpoint_forwards.append(forward)


func _add_start_grid_markings(start: Vector3, forward: Vector3, side: Vector3) -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.96, 0.96, 0.91)
	paint.roughness = 0.82
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var accent := StandardMaterial3D.new()
	accent.albedo_color = Color(1.0, 0.66, 0.12)
	accent.roughness = 0.8
	accent.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.035, 0.04, 0.045)
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var basis := Basis.looking_at(forward, Vector3.UP)
	var road_level := start
	if _terrain_builder != null:
		road_level.y = _terrain_builder.mesh_height_for_local_position(start) + 0.055
	else:
		road_level.y += 0.055
	var slot_centers := [road_level - side * 1.25, road_level + side * 1.25]
	for slot_index in range(slot_centers.size()):
		var center: Vector3 = slot_centers[slot_index]
		var line_material: Material = paint if slot_index == 0 else accent
		_add_start_marking_box("Grid_%d_Left" % slot_index, center - side * 1.03, basis, Vector3(0.10, 0.035, 6.8), line_material)
		_add_start_marking_box("Grid_%d_Right" % slot_index, center + side * 1.03, basis, Vector3(0.10, 0.035, 6.8), line_material)
		_add_start_marking_box("Grid_%d_Front" % slot_index, center + forward * 3.35, basis, Vector3(2.06, 0.035, 0.10), line_material)
		_add_start_marking_box("Grid_%d_Back" % slot_index, center - forward * 3.35, basis, Vector3(2.06, 0.035, 0.10), line_material)

	# A black/white checker stripe makes the start unmistakable and follows
	# the DEM cross-slope tile by tile instead of hovering as one flat slab.
	var tile_count := 10
	var tile_width := (ROAD_WIDTH + 0.2) / float(tile_count)
	for tile_index in range(tile_count):
		var lateral := -ROAD_WIDTH * 0.5 - 0.1 + tile_width * (float(tile_index) + 0.5)
		var tile_position := road_level + side * lateral + forward * 4.35
		if _terrain_builder != null:
			tile_position.y = _terrain_builder.mesh_height_for_local_position(tile_position) + 0.035
		_add_start_marking_box("Start_Checker_%02d" % tile_index, tile_position, basis,
			Vector3(tile_width, 0.035, 0.42), paint if tile_index % 2 == 0 else black)
	var accent_position := road_level - forward * 4.0
	if _terrain_builder != null:
		accent_position.y = _terrain_builder.mesh_height_for_local_position(accent_position) + 0.035
	_add_start_marking_box("Start_Grid_Accent", accent_position, basis, Vector3(4.8, 0.035, 0.10), accent)

	# Lightweight visual gantry: posts sit outside the driving lane and the
	# overhead sign is high enough for both approved car models to pass under.
	var gantry_material := StandardMaterial3D.new()
	gantry_material.albedo_color = Color(0.95, 0.66, 0.12)
	gantry_material.roughness = 0.72
	var post_offset := ROAD_WIDTH * 0.5 + 0.72
	for post_index in range(2):
		var lateral := -post_offset if post_index == 0 else post_offset
		var post_base := road_level + side * lateral
		if _terrain_builder != null:
			post_base.y = _terrain_builder.mesh_height_for_local_position(post_base) + 0.055
		_add_start_marking_box("Start_Gantry_Post_%d" % post_index,
			post_base + forward * 4.35 + Vector3.UP * 1.75, basis,
			Vector3(0.22, 3.5, 0.22), gantry_material)
	var top_position := road_level + forward * 4.35 + Vector3.UP * 3.48
	_add_start_marking_box("Start_Gantry_Top", top_position, basis,
		Vector3(ROAD_WIDTH + 1.65, 0.24, 0.24), gantry_material)
	var start_label := Label3D.new()
	start_label.name = "Start_Label"
	start_label.text = "СТАРТ"
	start_label.font_size = 72
	start_label.modulate = Color(1.0, 0.88, 0.42)
	start_label.outline_size = 12
	start_label.position = road_level + forward * 4.35 + Vector3.UP * 4.15
	# Label3D's readable face points toward local -Z; reverse the gantry
	# heading so approaching traffic sees the text from its front, not mirrored.
	start_label.rotation = Vector3(0.0, atan2(forward.x, forward.z) + PI, 0.0)
	add_child(start_label)

func _add_start_marking_box(node_name: String, position: Vector3, basis: Basis, size: Vector3, material: Material) -> void:
	var marking := MeshInstance3D.new()
	marking.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	marking.mesh = mesh
	marking.material_override = material
	marking.global_transform = Transform3D(basis, position)
	add_child(marking)


func _process(_delta: float) -> void:
	if not is_instance_valid(_player):
		return
	var speed := _player.linear_velocity.length() * 3.6
	_speed_label.text = "%03d km/h" % roundi(speed)
	if _race_finished:
		return
	var elapsed := float(Time.get_ticks_msec() - _race_started_msec) / 1000.0
	_time_label.text = _format_time(elapsed)
	_progress_label.text = "КОНТРОЛЬНЫЕ ТОЧКИ  %d / %d" % [_next_checkpoint, _checkpoint_positions.size() - 1]

func _build_race_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RaceHUD"
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	_speed_label = Label.new()
	_speed_label.text = "000 km/h"
	_speed_label.position = Vector2(28, 24)
	_speed_label.add_theme_font_size_override("font_size", 32)
	root.add_child(_speed_label)

	_time_label = Label.new()
	_time_label.text = "00:00.000"
	_time_label.position = Vector2(30, 66)
	_time_label.add_theme_font_size_override("font_size", 22)
	root.add_child(_time_label)

	_progress_label = Label.new()
	_progress_label.text = "КОНТРОЛЬНЫЕ ТОЧКИ  0 / 0"
	_progress_label.anchor_left = 0.5
	_progress_label.anchor_right = 0.5
	_progress_label.offset_left = -180
	_progress_label.offset_right = 180
	_progress_label.offset_top = 28
	_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress_label.add_theme_font_size_override("font_size", 18)
	root.add_child(_progress_label)

	_result_label = Label.new()
	_result_label.visible = false
	_result_label.anchor_left = 0.5
	_result_label.anchor_top = 0.42
	_result_label.anchor_right = 0.5
	_result_label.anchor_bottom = 0.42
	_result_label.offset_left = -250
	_result_label.offset_right = 250
	_result_label.offset_top = -45
	_result_label.offset_bottom = 45
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_result_label.add_theme_font_size_override("font_size", 34)
	root.add_child(_result_label)

func _build_checkpoints(points: PackedVector3Array) -> void:
	var total := _route_length(points)
	var distance := CHECKPOINT_INTERVAL
	var index := 0
	while distance < total - 25.0:
		var sample := _sample_route(points, distance)
		var forward := _route_tangent(points, distance)
		_checkpoint_positions.append(sample + Vector3.UP * _player.get_static_ride_height())
		_checkpoint_forwards.append(forward)
		_add_checkpoint_area(sample + Vector3.UP * 1.0, index)
		index += 1
		distance += CHECKPOINT_INTERVAL
	_add_finish_area(points[points.size() - 1] + Vector3.UP * 1.0)

func _add_checkpoint_area(position: Vector3, checkpoint_index: int) -> void:
	var area := Area3D.new()
	area.name = "Checkpoint_%02d" % checkpoint_index
	area.position = position
	area.collision_layer = 0
	area.collision_mask = 1
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var sphere := SphereShape3D.new()
	sphere.radius = 9.0
	shape.shape = sphere
	area.add_child(shape)
	area.body_entered.connect(_on_checkpoint_body_entered.bind(checkpoint_index))
	add_child(area)

func _add_finish_area(position: Vector3) -> void:
	var forward := _route_tangent(_route_points, _route_length(_route_points))
	var side := Vector3(-forward.z, 0.0, forward.x).normalized()
	var ground_point := position
	if _terrain_builder != null:
		ground_point.y = _terrain_builder.mesh_height_for_local_position(position)
	var basis := Basis.looking_at(forward, Vector3.UP)

	# A thin, full-width trigger makes the finish a real line to cross rather
	# than a large invisible sphere around the last route point.
	var area := Area3D.new()
	area.name = "FinishLine"
	area.global_transform = Transform3D(basis, ground_point + Vector3.UP * 1.6)
	area.collision_layer = 0
	area.collision_mask = 1
	var shape := CollisionShape3D.new()
	shape.name = "CollisionShape3D"
	var finish_box := BoxShape3D.new()
	finish_box.size = Vector3(ROAD_WIDTH + 3.0, 4.0, 1.4)
	shape.shape = finish_box
	area.add_child(shape)
	area.body_entered.connect(_on_finish_body_entered)
	add_child(area)

	# Sample each checker tile independently so the finish marking follows
	# the rendered DEM cross-slope instead of floating on one flat plane.
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.96, 0.96, 0.92)
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.035, 0.04, 0.045)
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var tile_count := 10
	var tile_width := (ROAD_WIDTH + 0.2) / float(tile_count)
	for tile_index in range(tile_count):
		var lateral := -ROAD_WIDTH * 0.5 - 0.1 + tile_width * (float(tile_index) + 0.5)
		var tile_position := ground_point + side * lateral
		if _terrain_builder != null:
			tile_position.y = _terrain_builder.mesh_height_for_local_position(tile_position) + 0.035
		else:
			tile_position.y += 0.035
		_add_start_marking_box("Finish_Checker_%02d" % tile_index, tile_position, basis,
			Vector3(tile_width, 0.035, 0.58), white if tile_index % 2 == 0 else black)

	# Keep both gantry feet on the sampled terrain. The crossbar is placed
	# above the higher foot so the structure remains clear of the road.
	var gantry_material := StandardMaterial3D.new()
	gantry_material.albedo_color = Color(0.95, 0.66, 0.12)
	gantry_material.roughness = 0.72
	var post_offset := ROAD_WIDTH * 0.5 + 0.72
	var highest_post_base_y := ground_point.y
	for post_index in range(2):
		var lateral := -post_offset if post_index == 0 else post_offset
		var post_base := ground_point + side * lateral
		if _terrain_builder != null:
			post_base.y = _terrain_builder.mesh_height_for_local_position(post_base) + 0.055
		else:
			post_base.y += 0.055
		highest_post_base_y = maxf(highest_post_base_y, post_base.y)
		var post_position := post_base + Vector3.UP * 1.75
		_add_start_marking_box("Finish_Gantry_Post_%d" % post_index, post_position, basis,
			Vector3(0.22, 3.5, 0.22), gantry_material)
	var top_position := ground_point
	top_position.y = highest_post_base_y + 3.62
	_add_start_marking_box("Finish_Gantry_Top", top_position, basis,
		Vector3(ROAD_WIDTH + 1.65, 0.24, 0.24), gantry_material)
	var finish_label := Label3D.new()
	finish_label.name = "Finish_Label"
	finish_label.text = "ФИНИШ"
	finish_label.font_size = 72
	finish_label.modulate = Color(1.0, 0.88, 0.42)
	finish_label.outline_size = 12
	finish_label.position = top_position + Vector3.UP * 0.67
	finish_label.rotation = Vector3(0.0, atan2(forward.x, forward.z) + PI, 0.0)
	add_child(finish_label)
	print("FINISH LINE: trigger width=%.1f m; %d terrain-sampled checker tiles; gantry feet sampled against DEM." % [finish_box.size.x, tile_count])

func _on_checkpoint_body_entered(body: Node3D, checkpoint_index: int) -> void:
	if body != _player or _race_finished or checkpoint_index != _next_checkpoint:
		return
	_next_checkpoint += 1
	_progress_label.text = "КОНТРОЛЬНЫЕ ТОЧКИ  %d / %d" % [_next_checkpoint, _checkpoint_positions.size() - 1]
	print("Checkpoint %d reached." % (_next_checkpoint))

func _on_finish_body_entered(body: Node3D) -> void:
	if body != _player or _race_finished:
		return
	if _next_checkpoint < _checkpoint_positions.size() - 1:
		return
	_race_finished = true
	var elapsed := float(Time.get_ticks_msec() - _race_started_msec) / 1000.0
	_result_label.text = "ФИНИШ!\nВРЕМЯ  " + _format_time(elapsed)
	_result_label.visible = true
	_progress_label.text = "МАРШРУТ ПРОЙДЕН"
	print("Race finished in %s" % _format_time(elapsed))

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_restart_at_checkpoint()

func _restart_at_checkpoint() -> void:
	if not is_instance_valid(_player) or _route_points.size() < 2 or _terrain_builder == null:
		return
	if _race_finished:
		_race_finished = false
		_result_label.visible = false
		_race_started_msec = Time.get_ticks_msec()
	# Recover at the nearest point on the actual drivable route, not at the
	# next checkpoint. This also works after a fall or when the car is far
	# outside the road corridor.
	var nearest_distance := 0.0
	var nearest_distance_squared := INF
	var accumulated_distance := 0.0
	var player_xz := Vector2(_player.global_position.x, _player.global_position.z)
	for segment_index in range(_route_points.size() - 1):
		var a := _route_points[segment_index]
		var b := _route_points[segment_index + 1]
		var a_xz := Vector2(a.x, a.z)
		var segment_xz := Vector2(b.x - a.x, b.z - a.z)
		var segment_length := segment_xz.length()
		if segment_length < 0.001:
			continue
		var t := clampf((player_xz - a_xz).dot(segment_xz) / (segment_length * segment_length), 0.0, 1.0)
		var closest_xz := a_xz + segment_xz * t
		var distance_squared := player_xz.distance_squared_to(closest_xz)
		if distance_squared < nearest_distance_squared:
			nearest_distance_squared = distance_squared
			nearest_distance = accumulated_distance + segment_length * t
		accumulated_distance += segment_length
	# Try the nearest route point first, then nearby alternatives in both
	# directions. Avoid recovering inside a roadside object or another car.
	var total_route_distance := _route_length(_route_points)
	var safe_recovery_distance := -1.0
	for step_index in range(8):
		var offset := float(step_index) * 5.0
		var candidate_distances: Array[float] = [nearest_distance]
		if step_index > 0:
			candidate_distances = [
				clampf(nearest_distance - offset, 0.0, total_route_distance),
				clampf(nearest_distance + offset, 0.0, total_route_distance)
			]
		for candidate_distance in candidate_distances:
			var candidate_point := _sample_route(_route_points, candidate_distance)
			var candidate_forward := _route_tangent(_route_points, candidate_distance)
			if candidate_forward.length_squared() < 0.5:
				continue
			if _is_start_slot_clear(candidate_point, candidate_forward, 0.0, _player):
				safe_recovery_distance = candidate_distance
				break
		if safe_recovery_distance >= 0.0:
			break
	if safe_recovery_distance < 0.0:
		push_warning("No collision-free road segment was found for vehicle recovery; keeping the current position.")
		return
	var recovery_point := _sample_route(_route_points, safe_recovery_distance)
	var recovery_forward := _route_tangent(_route_points, safe_recovery_distance)
	recovery_point.y = _terrain_builder.mesh_height_for_local_position(recovery_point) + _player.get_static_ride_height() + 0.01
	_player.global_transform = Transform3D(Basis.looking_at(recovery_forward, Vector3.UP), recovery_point)
	_player.linear_velocity = Vector3.ZERO
	_player.angular_velocity = Vector3.ZERO
	_player.sleeping = false
	# Recovery moves the rigid body discontinuously; refresh wheel raycasts and
	# damper history at the destination before the next physics integration.
	_player.reset_suspension_after_teleport()

func _route_length(points: PackedVector3Array) -> float:
	# Race distance is measured along the map plane, not in 3D space.
	# Including DEM elevation in segment length inflated the 5.47 km route
	# to 7.53 km and shifted every route-distance based test/checkpoint.
	var total := 0.0
	for i in range(points.size() - 1):
		var a := Vector2(points[i].x, points[i].z)
		var b := Vector2(points[i + 1].x, points[i + 1].z)
		total += a.distance_to(b)
	return total

func _sample_route(points: PackedVector3Array, target_distance: float) -> Vector3:
	var remaining := target_distance
	for i in range(points.size() - 1):
		var a := Vector2(points[i].x, points[i].z)
		var b := Vector2(points[i + 1].x, points[i + 1].z)
		var segment := a.distance_to(b)
		if remaining <= segment:
			return points[i].lerp(points[i + 1], remaining / maxf(segment, 0.001))
		remaining -= segment
	return points[points.size() - 1]

func _route_tangent(points: PackedVector3Array, target_distance: float) -> Vector3:
	var before := _sample_route(points, maxf(0.0, target_distance - 1.0))
	var after := _sample_route(points, minf(_route_length(points), target_distance + 1.0))
	var tangent := after - before
	tangent.y = 0.0
	return tangent.normalized()

func _is_start_slot_clear(center: Vector3, forward: Vector3, lane_offset: float, exclude_body: CollisionObject3D = null) -> bool:
	var side := Vector3(-forward.z, 0.0, forward.x)
	var car_position := center + side * lane_offset
	var query := PhysicsShapeQueryParameters3D.new()
	var clearance_shape := BoxShape3D.new()
	clearance_shape.size = Vector3(1.95, 1.10, 4.85)
	query.shape = clearance_shape
	query.transform = Transform3D(
		Basis.looking_at(forward, Vector3.UP),
		car_position + Vector3.UP * (0.40 + 0.47)
	)
	query.collision_mask = 1
	query.margin = 0.02
	if exclude_body != null and is_instance_valid(exclude_body):
		query.exclude = [exclude_body.get_rid()]
	var overlaps := get_world_3d().direct_space_state.intersect_shape(query, 16)
	return overlaps.is_empty()

func _is_start_grid_supported(center: Vector3, forward: Vector3) -> bool:
	var side := Vector3(-forward.z, 0.0, forward.x)
	for lane_index in range(2):
		var lane_offset: float = -1.25 if lane_index == 0 else 1.25
		for axle_index in range(2):
			var axle_offset: float = -1.325 if axle_index == 0 else 1.325
			for track_index in range(2):
				var track_offset: float = -0.7725 if track_index == 0 else 0.7725
				var wheel_position: Vector3 = center + forward * axle_offset + side * (lane_offset + track_offset)
				var ray_query := PhysicsRayQueryParameters3D.create(
					wheel_position + Vector3.UP * 3.0,
					wheel_position + Vector3.DOWN * 3.0
				)
				ray_query.collision_mask = 1
				var hit := get_world_3d().direct_space_state.intersect_ray(ray_query)
				if hit.is_empty():
					return false
				var collider := hit.get("collider") as Node
				if collider == null or not collider.is_in_group("Road"):
					return false
	return true

func _find_start_grid_distance(points: PackedVector3Array) -> float:
	var route_length := _route_length(points)
	var best_distance := -1.0
	var best_score := INF
	var found_clear_candidate := false
	var search_end := minf(route_length - 20.0, 1500.0)
	var distance := 20.0
	while distance <= search_end:
		var center := _sample_route(points, distance)
		var forward := _route_tangent(points, distance)
		if not _is_start_grid_supported(center, forward):
			distance += 5.0
			continue
		if not _is_start_slot_clear(center, forward, -1.25) or not _is_start_slot_clear(center, forward, 1.25):
			distance += 5.0
			continue
		found_clear_candidate = true
		var side := Vector3(-forward.z, 0.0, forward.x)
		var min_height := INF
		var max_height := -INF
		# Evaluate both start-grid lanes and all eight wheel contact patches.
		for lane_index in range(2):
			var lane_offset: float = -1.25 if lane_index == 0 else 1.25
			for axle_index in range(2):
				var axle_offset: float = -1.325 if axle_index == 0 else 1.325
				for track_index in range(2):
					var track_offset: float = -0.7725 if track_index == 0 else 0.7725
					var wheel_position: Vector3 = center + forward * axle_offset + side * (lane_offset + track_offset)
					var height: float = _terrain_builder.mesh_height_for_local_position(wheel_position)
					min_height = minf(min_height, height)
					max_height = maxf(max_height, height)
		var before := _sample_route(points, maxf(0.0, distance - 4.0))
		var after := _sample_route(points, minf(route_length, distance + 4.0))
		var horizontal_distance := Vector2(after.x - before.x, after.z - before.z).length()
		var grade := absf(after.y - before.y) / maxf(horizontal_distance, 0.1)
		var before_tangent := _route_tangent(points, maxf(0.0, distance - 8.0))
		var after_tangent := _route_tangent(points, minf(route_length, distance + 8.0))
		var turn_angle := acos(clampf(before_tangent.dot(after_tangent), -1.0, 1.0))
		var score := (max_height - min_height) * 2.0 + grade * 2.0 + turn_angle * 0.5
		if score < best_score:
			best_score = score
			best_distance = distance
		distance += 5.0
	return best_distance

func _format_time(seconds: float) -> String:
	var minutes := int(seconds) / 60
	var remainder := fmod(seconds, 60.0)
	return "%02d:%06.3f" % [minutes, remainder]

func _build_touch_controls() -> void:
	if not OS.has_feature("mobile") and OS.get_name() != "Android" and OS.get_name() != "iOS":
		return
	var layer := CanvasLayer.new()
	layer.name = "TouchControls"
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(root)
	_add_hold_button(root, "◀", "steer_left", Vector2(24, -112), Vector2(82, 82), false)
	_add_hold_button(root, "▶", "steer_right", Vector2(116, -112), Vector2(82, 82), false)
	_add_hold_button(root, "ГАЗ", "accelerate", Vector2(-112, -208), Vector2(94, 94), true)
	_add_hold_button(root, "ТОРМОЗ", "brake", Vector2(-216, -112), Vector2(94, 82), true)
	_add_hold_button(root, "РУЧНИК", "handbrake", Vector2(-112, -104), Vector2(94, 72), true)
	_add_hold_button(root, "ЗАДНИЙ ХОД", "reverse", Vector2(-216, -208), Vector2(94, 82), true)
	_add_restart_touch_button(root)
	_add_back_touch_button(root)

func _add_restart_touch_button(root: Control) -> void:
	var button := Button.new()
	button.text = "СБРОС"
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(92, 54)
	button.size = Vector2(92, 54)
	button.anchor_left = 1.0
	button.anchor_right = 1.0
	button.offset_left = -116
	button.offset_right = -24
	button.offset_top = 24
	button.offset_bottom = 78
	button.add_theme_font_size_override("font_size", 16)
	button.modulate = Color(1.0, 1.0, 1.0, 0.78)
	button.pressed.connect(_restart_at_checkpoint)
	root.add_child(button)


func _add_back_touch_button(root: Control) -> void:
	# Keep the menu action in the upper-left corner, away from throttle/brake.
	var button := Button.new()
	button.name = "BackToVehicleSelection"
	button.text = "МЕНЮ"
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(92, 48)
	button.size = Vector2(92, 48)
	button.anchor_left = 0.0
	button.anchor_right = 0.0
	button.offset_left = 24
	button.offset_right = 116
	button.offset_top = 24
	button.offset_bottom = 72
	button.add_theme_font_size_override("font_size", 16)
	button.modulate = Color(1.0, 1.0, 1.0, 0.82)
	button.pressed.connect(_return_to_vehicle_selection)
	root.add_child(button)

func _return_to_vehicle_selection() -> void:
	# Reload the main scene to safely release the race HUD, vehicles, AI and
	# checkpoint nodes, then rebuild the existing vehicle-selection screen.
	get_tree().reload_current_scene()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _race_setup_complete:
		_return_to_vehicle_selection()
		get_viewport().set_input_as_handled()


func _add_hold_button(root: Control, caption: String, action: String, offset: Vector2, button_size: Vector2, right_side: bool) -> void:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = button_size
	button.size = button_size
	button.add_theme_font_size_override("font_size", 18)
	button.modulate = Color(1.0, 1.0, 1.0, 0.78)
	if right_side:
		button.anchor_left = 1.0
		button.anchor_right = 1.0
	else:
		button.anchor_left = 0.0
		button.anchor_right = 0.0
	button.anchor_top = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = offset.x
	button.offset_right = offset.x + button_size.x
	button.offset_top = offset.y
	button.offset_bottom = offset.y + button_size.y
	button.button_down.connect(_set_touch_action.bind(action, true))
	button.button_up.connect(_set_touch_action.bind(action, false))
	root.add_child(button)


func _set_touch_action(action: String, pressed: bool) -> void:
	if not is_instance_valid(_player):
		return
	_player.touch_actions[action] = 1.0 if pressed else 0.0
