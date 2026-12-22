extends SceneTree

const ENGINE_AUDIO_ASSETS := [
	{"path": "res://audio/engines/library/shared/idle.ogg", "label": "shared idle"},
	{"path": "res://audio/engines/library/shared/cruise.ogg", "label": "shared cruise"},
	{"path": "res://audio/engines/library/shared/high_revs.ogg", "label": "shared high revs"},
	{"path": "res://audio/engines/library/subaru/turbo.ogg", "label": "Subaru turbo"},
]


func _initialize() -> void:
	var failures: Array[String] = []
	for asset in ENGINE_AUDIO_ASSETS:
		var asset_path: String = asset["path"]
		var label: String = asset["label"]
		if not ResourceLoader.exists(asset_path):
			failures.append("%s: file/resource is missing" % label)
			continue

		var loaded: Resource = ResourceLoader.load(asset_path)
		if loaded == null:
			failures.append("%s: Godot could not decode the resource" % label)
			continue
		if not (loaded is AudioStreamOggVorbis):
			failures.append("%s: expected AudioStreamOggVorbis, got %s" % [label, loaded.get_class()])
			continue

		var stream := loaded as AudioStreamOggVorbis
		var duration := stream.get_length()
		if duration <= 0.0:
			failures.append("%s: decoded duration is not positive" % label)
			continue

		# Looping is configured by the future runtime loader. Setting it here
		# validates the property without changing any project file on disk.
		stream.loop = true
		print("ENGINE AUDIO ASSET PASS: %s | %.3f sec | loop property writable" % [label, duration])

	if not failures.is_empty():
		for failure in failures:
			push_error("ENGINE AUDIO ASSET FAIL: " + failure)
		quit(1)
		return

	print("ENGINE AUDIO ASSET CHECK: all %d Ogg/Vorbis assets decoded successfully." % ENGINE_AUDIO_ASSETS.size())
	quit(0)
