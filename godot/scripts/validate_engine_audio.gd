extends SceneTree

class AudioTestVehicle extends VehicleController:
	func _ready() -> void:
		# Exercise the real audio methods without initializing the physics rig.
		pass

const IDLE := "res://audio/engines/library/shared/idle.ogg"
const CRUISE := "res://audio/engines/library/shared/cruise.ogg"
const HIGH_REVS := "res://audio/engines/library/shared/high_revs.ogg"
const TURBO := "res://audio/engines/library/subaru/turbo.ogg"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for path in [IDLE, CRUISE, HIGH_REVS, TURBO]:
		var stream := load(path) as AudioStreamOggVorbis
		if stream == null or stream.get_length() < 1.0:
			_fail("Missing or invalid OGG layer: " + path)
			return
	for is_honda in [false, true]:
		for is_ai in [false, true]:
			var vehicle := AudioTestVehicle.new()
			vehicle.configure_vehicle(is_honda)
			vehicle.enable_camera = false
			vehicle.ai_controlled = is_ai
			root.add_child(vehicle)
			vehicle._setup_engine_audio()
			await process_frame
			var count := 3 if is_honda else 4
			if vehicle._engine_audio_layer_players.size() != count:
				_fail("Incorrect engine layer count.")
				return
			for i in range(count):
				var player: Node = vehicle._engine_audio_layer_players[i]
				var stream := player.get("stream") as AudioStreamOggVorbis
				if not player.call("is_playing") or stream == null or not stream.loop:
					_fail("An engine layer failed to play or loop.")
					return
				if is_ai and not (player is AudioStreamPlayer3D):
					_fail("Rival audio must use 3D emitters.")
					return
				if not is_ai and not (player is AudioStreamPlayer):
					_fail("Player audio must use non-positional emitters.")
					return
			var high_revs_before: float = float(vehicle._engine_audio_layer_players[2].get("volume_db"))
			vehicle.motor_rpm = vehicle.max_rpm
			vehicle.throttle_input = 1.0
			vehicle._process(0.5)
			if float(vehicle._engine_audio_layer_players[2].get("volume_db")) <= high_revs_before:
				_fail("High-revs layer did not fade in with RPM.")
				return
			if not is_honda and vehicle._engine_audio_layer_players[3].get("volume_db") <= -60.0:
				_fail("Subaru turbo layer did not respond to load.")
				return
			vehicle.call("_release_engine_audio")
			vehicle.free()
			await process_frame
		print("ENGINE AUDIO PASS: %s" % ("Honda CR-Z" if is_honda else "Subaru Levorg"))
	print("ENGINE AUDIO VALIDATION OK")
	quit(0)

func _fail(message: String) -> void:
	push_error("ENGINE AUDIO VALIDATION FAILED: " + message)
	quit(1)
