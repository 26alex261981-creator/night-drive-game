# Engine audio library integration (Godot 4.8)

Runtime assets:
- shared idle, cruise and high-revs OGG layers for both cars;
- Subaru-specific turbo OGG layer for Subaru Levorg only.

Honda CR-Z uses three shared layers. Subaru Levorg uses all four. RPM smoothly crossfades idle, cruise and high-revs; throttle/load and RPM blend in the Subaru turbo layer. Player audio uses non-positional AudioStreamPlayer; rivals use AudioStreamPlayer3D with inverse-distance attenuation, 12 m unit size and 80 m maximum distance. OGG streams loop natively and are not restarted each frame.

The four files are generic synthesized four-cylinder game sound effects from Vinish.dev — Car Engine Loops, licensed CC BY 4.0, not authentic OEM recordings.

Validation:
```sh
godot --headless --editor --path godot --quit
godot --headless --path godot --script res://scripts/validate_engine_audio.gd
```

Audio-only change: route, road geometry, vehicle physics, models and environment remain untouched.
