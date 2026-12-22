extends SceneTree

func _initialize() -> void:
	call_deferred("_run_audio_checks")

func _run_audio_checks() -> void:
	var profiles := [
		{"name": "Subaru Levorg", "honda": false, "path": "res://audio/engines/subaru_levorg_idle_loop.wav"},
		{"name": "Honda CR-Z", "honda": true, "path": "res://audio/engines/honda_crz_idle_loop.wav"}
	]
	for profile in profiles:
		var path: String = profile.path
		if not ResourceLoader.exists(path):
			_fail("Missing generated engine loop: " + path)
			return
		var stream := load(path) as AudioStreamWAV
		if stream == null or stream.get_length() < 1.2:
			_fail("Engine loop failed to load or is too short: " + path)
			return
		if stream.data.is_empty() or stream.mix_rate < 22050:
			_fail("Engine loop contains invalid PCM data: " + path)
			return
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = 0

		var vehicle := VehicleController.new()
		vehicle.configure_vehicle(bool(profile.honda))
		vehicle.linear_velocity = Vector3.ZERO
		vehicle.motor_rpm = vehicle.idle_rpm + 900.0
		vehicle.throttle_input = 0.0
		if not is_equal_approx(vehicle._get_engine_audio_target_rpm(), vehicle.idle_rpm):
			_fail(profile.name + ": stationary no-throttle audio RPM did not stay at idle.")
			vehicle.free()
			return
		vehicle.throttle_input = 0.2
		if not is_equal_approx(vehicle._get_engine_audio_target_rpm(), vehicle.motor_rpm):
			_fail(profile.name + ": stationary throttle did not raise audio RPM.")
			vehicle.free()
			return
		vehicle.throttle_input = 0.0
		vehicle.linear_velocity = Vector3(0.0, 0.0, -5.0)
		if not is_equal_approx(vehicle._get_engine_audio_target_rpm(), vehicle.motor_rpm):
			_fail(profile.name + ": rolling RPM was not retained.")
			vehicle.free()
			return

		var player := AudioStreamPlayer.new()
		player.stream = stream
		root.add_child(player)
		player.play()
		await process_frame
		if not player.is_playing():
			_fail(profile.name + ": generated WAV did not start playback.")
			player.queue_free()
			vehicle.free()
			return

		vehicle._engine_audio_global_player = player
		vehicle._engine_audio_smoothed_rpm = vehicle.idle_rpm
		vehicle._engine_audio_restart_wait = 0.0
		vehicle._process(0.5)
		player.stop()
		vehicle._process(0.5)
		if player.is_playing():
			_fail(profile.name + ": stopped stream restarted before the 1-second grace period.")
			player.queue_free()
			vehicle.free()
			return
		vehicle._process(0.6)
		await process_frame
		if not player.is_playing():
			_fail(profile.name + ": stopped stream did not recover after sustained stop.")
			player.queue_free()
			vehicle.free()
			return

		print("AUDIO ONLY PASS: %s duration=%.2fs rate=%dHz, idle/throttle/rolling RPM, playback and delayed recovery." % [
			profile.name, stream.get_length(), stream.mix_rate
		])
		player.stop()
		player.queue_free()
		vehicle._engine_audio_global_player = null
		vehicle.free()

	print("AUDIO ONLY VALIDATION OK: both recorded vehicle loops and runtime playback behavior passed.")
	quit(0)

func _fail(message: String) -> void:
	push_error("AUDIO ONLY VALIDATION FAILED: " + message)
	quit(1)

# Audio-only APK build trigger; no track or vehicle-physics changes.
