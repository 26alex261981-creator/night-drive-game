# Nakhodka Road Race — Godot project

This is the separate Godot 4 project. The legacy browser game is intentionally left untouched.

## Current milestone

- Loads the canonical GeoJSON route from the shared project data.
- Preserves the 261-point road centerline and the 41 ordered Yandex control points in the source file.
- Projects geographic coordinates into a local metric coordinate system.
- Generates a continuous asphalt ribbon and a daytime preview scene.
- Adds a temporary vehicle placeholder; production vehicle physics and licensed vehicle assets are next.

## Open

Open this `godot/` directory in Godot 4.5 or later and run the main scene.

## Route source

`data/route-centerline.geojson` is the authoritative route geometry. Do not edit or simplify it without explicit route review. The underlying road network data is OpenStreetMap-derived and subject to ODbL attribution.

## Planned milestones

1. Confirm route and scale in the Godot runtime.
2. Import terrain elevation and build a terrain mesh.
3. Build the custom vehicle physics controller and mobile controls.
4. Import properly licensed Subaru Levorg VM4 (2014) and Honda CR-Z (2013) GLB assets.
5. Add road furniture, buildings, vegetation, race UI, audio, and Android export.
