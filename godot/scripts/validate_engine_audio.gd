extends SceneTree

const SUBARU_LOOP := "res://audio/engines/subaru_levorg_engine_loop.ogg"
const HONDA_LOOP := "res://audio/engines/honda_crz_engine_loop.ogg"
const RIVAL_MAX_DISTANCE := 80.0

func _initialize() -> void:
	call_deferred("_run_audio_checks")

func _run_audio_checks() -> void:
	# Give AudioStreamPlayer3D an explicit listener, just as the gameplay camera does.
	var listener_root := Node3D.new()
	listener_root.name = "AudioValidationListener"
	root.add_child(listener_root)
	var camera := Camera3D.new()
	listener_root.add_child(camera)
	camera.current = true
	var listener := AudioListener3D.new()
	camera.add_child(listener)
	listener.make_current()

	# Run both possible selections: Subaru player/Honda rival and Honda player/Subaru rival.
	for player_is_honda in [false, true]:
		var player_vehicle := VehicleController.new()
		player_vehicle.name = "AudioTest_Player"
		player_vehicle.configure_vehicle(player_is_honda)
		player_vehicle.enable_camera = false
		player_vehicle.ai_controlled = false
		player_vehicle.position = Vector3(0.0, 2.0, 0.0)
		root.add_child(player_vehicle)

		var rival_vehicle := VehicleController.new()
		rival_vehicle.name = "AudioTest_Rival"
		rival_vehicle.configure_vehicle(not player_is_honda)
		rival_vehicle.enable_camera = false
		rival_vehicle.ai_controlled = true
		rival_vehicle.position = Vector3(20.0, 2.0, 0.0)
		root.add_child(rival_vehicle)

		await process_frame

		var player_path := HONDA_LOOP if player_is_honda else SUBARU_LOOP
		var rival_path := SUBARU_LOOP if player_is_honda else HONDA_LOOP
		if not _check_player_engine(player_vehicle, player_path):
			return
		if not _check_rival_engine(rival_vehicle, rival_path):
			return

		var player_audio := player_vehicle.get_node("RecordedEngineAudio") as AudioStreamPlayer
		var rival_audio := rival_vehicle.get_node("RecordedEngineAudio") as AudioStreamPlayer3D
		if player_audio.stream == rival_audio.stream:
			_fail("Player and rival unexpectedly share the same AudioStream resource.")
			return

		# Verify pitch responds to the drivetrain RPM on both cars.
		var player_idle_pitch := player_audio.pitch_scale
		player_vehicle.motor_rpm = player_vehicle.max_rpm
		player_vehicle.throttle_input = 1.0
		player_vehicle._process(0.5)
		if player_audio.pitch_scale <= player_idle_pitch:
			_fail("Player engine pitch did not rise with RPM.")
			return

		var rival_idle_pitch := rival_audio.pitch_scale
		rival_vehicle.motor_rpm = rival_vehicle.max_rpm
		rival_vehicle.throttle_input = 1.0
		rival_vehicle._process(0.5)
		if rival_audio.pitch_scale <= rival_idle_pitch:
			_fail("Rival engine pitch did not rise with RPM.")
			return

		# Native AudioStreamPlayer3D follows the car and applies distance attenuation.
		var emitter_before := rival_audio.global_position
		rival_vehicle.global_position += Vector3(0.0, 0.0, -15.0)
		await process_frame
		if rival_audio.global_position.distance_to(emitter_before) < 14.9:
			_fail("Rival 3D engine emitter did not follow its vehicle.")
			return

		# Wait long enough to cross the Honda loop duration; loop playback must continue
		# without the old per-frame play() restart behavior that caused audible clicks.
		var player_stream_length := (player_audio.stream as AudioStreamOggVorbis).get_length()
		var rival_stream_length := (rival_audio.stream as AudioStreamOggVorbis).get_length()
		await create_timer(maxf(player_stream_length, rival_stream_length) + 0.25).timeout
		if not player_audio.is_playing() or not rival_audio.is_playing():
			_fail("An engine stream stopped instead of continuing its native OGG loop.")
			return

		print("ENGINE AUDIO PASS: player=%s rival=%s, both OGG streams looping, RPM pitch active, rival 3D attenuation=%dm." % [
			"Honda CR-Z" if player_is_honda else "Subaru Levorg",
			"Subaru Levorg" if player_is_honda else "Honda CR-Z",
			int(RIVAL_MAX_DISTANCE)
		])

		# Stop the AudioServer playbacks before releasing the physics fixtures.
		player_vehicle.call("_release_engine_audio")
		rival_vehicle.call("_release_engine_audio")
		player_vehicle.free()
		rival_vehicle.free()
		await process_frame

	listener_root.free()
	await create_timer(0.5).timeout
	print("ENGINE AUDIO VALIDATION OK: both cars work in both player/rival roles; native distance attenuation verified.")
	quit(0)

func _check_player_engine(vehicle: VehicleController, expected_path: String) -> bool:
	var audio := vehicle.get_node_or_null("RecordedEngineAudio") as AudioStreamPlayer
	if audio == null:
		_fail("%s: player AudioStreamPlayer was not created." % vehicle.name)
		return false
	if not audio.is_playing():
		_fail("%s: player engine audio did not start." % vehicle.name)
		return false
	var stream := audio.stream as AudioStreamOggVorbis
	if stream == null or not stream.loop or stream.get_length() < 1.0:
		_fail("%s: player engine OGG is invalid or not looping." % vehicle.name)
		return false
	if stream.resource_name != expected_path.get_file():
		_fail("%s: wrong player recording. Expected %s, got %s." % [vehicle.name, expected_path, stream.resource_name])
		return false
	if audio.volume_db > -1.5 or audio.volume_db < -20.0:
		_fail("%s: player engine volume is outside the safe audible range." % vehicle.name)
		return false
	return true

func _check_rival_engine(vehicle: VehicleController, expected_path: String) -> bool:
	var audio := vehicle.get_node_or_null("RecordedEngineAudio") as AudioStreamPlayer3D
	if audio == null:
		_fail("%s: rival AudioStreamPlayer3D was not created." % vehicle.name)
		return false
	if not audio.is_playing():
		_fail("%s: rival engine audio did not start." % vehicle.name)
		return false
	var stream := audio.stream as AudioStreamOggVorbis
	if stream == null or not stream.loop or stream.get_length() < 1.0:
		_fail("%s: rival engine OGG is invalid or not looping." % vehicle.name)
		return false
	if stream.resource_name != expected_path.get_file():
		_fail("%s: wrong rival recording. Expected %s, got %s." % [vehicle.name, expected_path, stream.resource_name])
		return false
	if not is_equal_approx(audio.max_distance, RIVAL_MAX_DISTANCE):
		_fail("%s: rival max_distance is not %dm." % [vehicle.name, int(RIVAL_MAX_DISTANCE)])
		return false
	if audio.attenuation_model != AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE:
		_fail("%s: rival does not use native inverse-distance attenuation." % vehicle.name)
		return false
	if audio.unit_size <= 0.0:
		_fail("%s: rival unit_size is invalid." % vehicle.name)
		return false
	if audio.max_db > 0.0:
		_fail("%s: rival max_db allows unintended gain above 0 dB." % vehicle.name)
		return false
	return true

func _fail(message: String) -> void:
	push_error("ENGINE AUDIO VALIDATION FAILED: " + message)
	for child in root.get_children():
		child.free()
	quit(1)
