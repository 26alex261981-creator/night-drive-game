# Nakhodka Road Race — Godot project

This is the separate Godot 4 project. The legacy browser game is intentionally left untouched.

## Current milestone

- Loads the canonical GeoJSON route from the shared project data.
- Preserves the 261-point road centerline and the 41 ordered Yandex control points in the source file.
- Projects geographic coordinates into a local metric coordinate system.
- Generates a continuous asphalt ribbon and a daytime preview scene.
- Builds a terrain mesh from Terrarium elevation tiles (zoom 15), with static collision.
- Caches downloaded elevation tiles in `user://dem_cache` after the first successful download.
- Adds a temporary blue vehicle proxy driven by a custom `RigidBody3D` controller with raycast suspension, tire forces, steering, braking, and handbrake.
- Generates static collision for the road mesh and a solid collision floor in the terrain fallback, so the car cannot fall through when DEM loading fails.
- Runs a headless smoke test for route geometry, road mesh/collision, fallback ground, and the vehicle rig before Android export.
- Adds on-screen touch controls for Android and keyboard controls for desktop.
- The current car is a physics test proxy, not a licensed or photorealistic Subaru Levorg model.
- An Android ARM64 debug export preset and GitHub Actions APK build workflow are configured. Successful builds are published as a 14-day workflow artifact.

## Open

Open this `godot/` directory in Godot 4.5 or later and run the main scene.

## Terrain source

Elevation is fetched on first launch from AWS Terrain Tiles in Mapzen Terrarium PNG encoding. The 15 required zoom-15 tiles are cached locally so subsequent launches do not need to download them again. An internet connection is required for the initial terrain download on a fresh install.

## Route source

`data/route-centerline.geojson` is the authoritative route geometry. Do not edit or simplify it without explicit route review. The underlying road network data is OpenStreetMap-derived and subject to ODbL attribution.

## Planned milestones

1. Run the scene on Android and tune suspension, steering, and camera from real gameplay.
2. Verify terrain alignment and road/terrain collision in the running build.
3. Import properly licensed Subaru Levorg VM4 (2014) and Honda CR-Z (2013) GLB assets.
4. Add buildings, vegetation, roadside details, race UI, and audio.
5. Configure Android export and produce a test APK.


Android packaging uses the Gradle source template unpacked from Godot's `android_source.zip` in CI.

APK CI validates Android APK Signature Scheme v2 and v3, package ID, min/target SDK, ARM64 ABI, ZIP integrity, and SHA-256. Legacy v1 is not currently verified and is not advertised as enabled.
