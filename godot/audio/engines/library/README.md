# Engine loop library

Prepared source assets for a later engine-audio integration. These files are intentionally **not wired into the vehicle controller yet**.

## Asset map

| File | Intended use |
|---|---|
| `shared/idle.ogg` | Shared idle layer for Honda CR-Z and Subaru Levorg |
| `shared/cruise.ogg` | Shared mid-range / cruising layer for both cars |
| `shared/high_revs.ogg` | Shared high-RPM layer for both cars |
| `subaru/turbo.ogg` | Additional load-dependent layer for Subaru Levorg only |

All four files are Ogg/Vorbis assets. The original uploaded files in `godot/` are left untouched. Existing legacy engine files elsewhere in `godot/audio/engines/` are not replaced by this library.

## Important source limitation

These are generic synthesized four-cylinder game sound effects, not recordings of the exact production Honda CR-Z or Subaru Levorg engines. Vehicle identity must be shaped by per-vehicle playback tuning and layer balance; do not present the source as authentic OEM recordings.

## Planned playback behavior

- Drive playback from the simulated motor RPM, not road speed (both cars use CVT logic).
- Keep a stable idle when parked and throttle is released; allow deliberate stationary revs.
- Blend idle, cruise and high-rev layers smoothly by RPM/load with headroom to avoid clipping.
- Add the Subaru turbo layer only under meaningful engine load; never at idle.
- Keep player-car audio non-positional and AI-car audio positional, matching the current controller design.
- Preserve RPM smoothing and redline gating; do not create periodic limiter sounds from loop boundaries.
- Enable looping in Godot at load time and verify each stream imports as AudioStreamOggVorbis.

## Per-car assignment

- Honda CR-Z: shared idle + cruise + high-revs; no turbo layer.
- Subaru Levorg: shared idle + cruise + high-revs + Subaru turbo layer.

The shared files are deliberately reused; the two vehicles must be differentiated through profile-specific RPM ranges, pitch response, layer balance and gain rather than by claiming separate source recordings exist.

## Validation

Run after Godot has imported the project:

```sh
godot --headless --path godot --script res://scripts/validate_engine_audio_assets.gd
```

The validator checks that all four files exist, decode as Ogg/Vorbis resources and report a non-zero duration. It sets looping only on the in-memory resources for the check; it does not modify project files or connect playback to a vehicle.

## Attribution and license

Source: Vinish.dev — Car Engine Loops  
License: Creative Commons Attribution 4.0 International (CC BY 4.0).  
Attribution: Sound effects by vinish.dev (https://vinish.dev/free-sound-effects), CC BY 4.0.
