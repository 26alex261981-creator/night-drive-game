# Recorded engine audio integration (Godot 4.8)

This package uses the two engine recordings already present in the project:

- `godot/audio/engines/subaru_levorg_engine_loop.ogg`
- `godot/audio/engines/honda_crz_engine_loop.ogg`

## Runtime behavior

- The selected/player car uses `AudioStreamPlayer`, so its engine remains audible regardless of camera placement.
- The rival car uses Godot's native `AudioStreamPlayer3D` attached at the front-engine position.
- Rival audio uses `ATTENUATION_INVERSE_DISTANCE`, `unit_size = 12`, and `max_distance = 80`. Godot automatically makes it louder nearby and quieter as the rival moves away, then cuts it off outside the maximum distance.
- Both OGG streams have native `AudioStreamOggVorbis.loop = true`.
- Engine pitch follows simulated RPM; throttle adds a small volume lift.
- No per-frame stop/restart loop is used. That old pattern could restart the first transient repeatedly and create clicks.
- The integration does not override the user's Master bus volume or mute setting.

## Files

Overlay the included `godot/scripts/vehicle_controller.gd` onto the matching project version and keep both OGG recordings at the paths above. The validation script is optional at runtime and can be run in CI or the Godot editor:

```sh
godot --headless --editor --path godot --quit
godot --headless --path godot --script res://scripts/validate_engine_audio.gd
```

The validation covers both combinations (Subaru player/Honda rival and Honda player/Subaru rival), checks that both streams start and loop, verifies RPM pitch response, and confirms that the rival uses the built-in 3D distance attenuation.

This is an audio-only change. It does not modify track geometry, route data, vehicle models, or vehicle physics.
