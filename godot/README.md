# Nakhodka Road Race — Godot project

The Godot project is developed separately from the legacy browser game.

## Engine baseline

- Engine baseline: **Godot 4.8 stable**.
- Renderer baseline: **Mobile (Vulkan)** for the intended Android build.
- Target device for first performance validation: Poco F3 / Adreno 650.
- The renderer must be tested on the target device before treating this migration as complete. Keep the project on an isolated branch until import, runtime, and APK checks pass.
- Do not switch to Forward+ by default for the Android build; evaluate it separately only if measured visual gains justify its performance cost.

## Canonical route

- `data/route-centerline.geojson` is the authoritative route geometry.
- It contains 261 centerline vertices and 41 ordered Yandex control points.
- Do not edit, reorder, simplify, or replace these coordinates without explicit route review.
- The route is projected into local metric coordinates at runtime.

## Current implementation status

- Builds an asphalt ribbon and collision from the canonical route.
- Loads terrain elevation from AWS Terrain Tiles (Mapzen Terrarium, zoom 15).
- **Important: terrain is not yet fully offline.** A fresh installation currently downloads elevation tiles and caches them under `user://dem_cache`. This must be replaced by baked, bundled terrain data before an offline release.
- Uses a custom `RigidBody3D` vehicle prototype with raycast suspension and simplified tire forces.
- The visible car is still a temporary box-based proxy, not a realistic Levorg model.
- Touch controls are generated for Android; keyboard controls are available on desktop.
- Automated headless route and game-system checks are included.

## Visual and vehicle roadmap

1. Validate the Godot 4.8 Mobile renderer and Android export on the target Adreno device.
2. Evaluate reusable open-source racing starter projects and licensed vehicle/environment assets; integrate components rather than importing an unrelated full game.
3. Replace the box proxy with a properly licensed Subaru Levorg VM4 2014 model, including wheels, glass, lights, interior, and material maps.
4. Replace simplified vehicle forces with a tuned vehicle physics model: suspension geometry, tire grip, drivetrain, braking, and weight transfer.
5. Bake real elevation data into project resources so the route and terrain work without network access.
6. Improve road cross-section, shoulders, markings, barriers, roadside vegetation, buildings, lighting, and distant scenery.
7. Profile and optimize the Android build without sacrificing the visual target unnecessarily.

## Android build

The Android export workflow uses the matching Godot 4.8 Android source template and validates route data, game systems, APK signatures, package ID, SDK levels, ABI, ZIP integrity, and checksums. APKs from experimental branches are retained as workflow artifacts; only the `godot-dev` branch publishes the named release.

## Attribution

The road-network source data is OpenStreetMap-derived and subject to ODbL attribution. Any third-party starter kit, vehicle, texture, or environment asset must have its license checked and attribution preserved before inclusion.
