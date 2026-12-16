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
- Adds on-screen touch controls for Android and keyboard controls for desktop.
- The current car is a physics test proxy, not a licensed or photorealistic Subaru Levorg model.

## Open

Open this `godot/` directory in Godot 4.5 or later and run the main scene.

## Terrain source

Elevation is fetched on first launch from AWS Terrain Tiles in Mapzen Terrarium PNG encoding. The 15 required zoom-15 tiles are cached locally so subsequent launches do not need to download them again. An internet connection is required for the initial terrain download on a fresh install.

## Route source

`data/route-centerline.geojson` is the authoritative route geometry. Do not edit or simplify it without explicit route review. The underlying road network data is OpenStreetMap-derived and subject to ODbL attribution.

## Planned milestones

1. Confirm route and scale in the Godot runtime.
2. Import terrain elevation and build a terrain mesh.
3. Tune terrain alignment against the real route in a running Godot build.
4. Build the custom vehicle physics controller and mobile controls.
5. Import properly licensed Subaru Levorg VM4 (2014) and Honda CR-Z (2013) GLB assets.
6. Add road furniture, buildings, vegetation, race UI, audio, and Android export.
