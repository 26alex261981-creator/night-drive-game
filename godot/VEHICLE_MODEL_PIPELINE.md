# Vehicle model integration contract

The player vehicle uses a project-owned physics controller. A visual model is optional and is assigned to `VehicleController.vehicle_model_scene` as a Godot `PackedScene`. If the resource is absent or fails validation, the procedural placeholder remains visible.

## Required scene hierarchy

The imported scene root must inherit `Node3D` and contain these named descendants:

- `body` — the complete visible body shell (one node containing the body meshes is sufficient).
- `wheel-front-left`
- `wheel-front-right`
- `wheel-back-left`
- `wheel-back-right`

The names are case-sensitive. Wheel nodes are moved by the controller to the four suspension contact points and the front pair receives steering rotation. Keep each wheel's pivot at its axle center.

## Coordinate and scale convention

- Godot 3D convention: vehicle forward is local `-Z`, up is `+Y`, left/right is `-X/+X`.
- Model root origin should be centered between the axles, on the longitudinal centerline, at the ground plane.
- Use meters. The current physics chassis is approximately 4.45 m long and 1.82 m wide; tune the imported art to the real vehicle dimensions rather than scaling the physics body to fit an incorrectly authored model.
- Apply object transforms in the source DCC tool before export. Avoid animation tracks on the wheel nodes; the game controller owns steering and wheel contact placement.
- Body and wheel meshes should use mobile-friendly materials and reasonable texture sizes. Avoid unnecessary transparent surfaces and high-cost shader features.

## Current implementation status

The procedural Levorg VM4 model is now being refined with a generated smooth cross-section body shell, curved shoulder profiles, corrected wheel-spoke orientation, brake discs and calipers. The Honda CR-Z uses the same curved-shell approach with its own proportions and paint material. Both remain project-owned procedural meshes; no external model file is required. A first procedural Levorg VM4 visual block-out is now present at `scenes/vehicles/levorg_vm4_procedural.tscn`, implemented by `scripts/levorg_vm4_model.gd` and assigned to the player vehicle. It includes a dark-blue wagon silhouette, roof/glass, bumpers, grille, lighting, mirrors, roof rails, plate text, and four wheel assemblies with tire/rim/hub geometry. It is a low-poly procedural approximation, not a scan, OEM CAD model, or final photorealistic asset. Body proportions and detailed surfacing still need visual review and refinement.

The project-owned physics controller remains separate. The CI smoke test now instantiates this actual model scene and verifies its body, four named wheels, exterior detail assembly, and fallback chassis hiding. Headless validation passed on the current adapter/model commit. Android device appearance and performance have not yet been verified.


## Vehicle identity and appearance

- Subaru Levorg VM4 (2014): dark blue body, registration plate `Р490ОК 125`; current scene `scenes/vehicles/levorg_vm4_procedural.tscn`.
- Honda CR-Z ZF2 facelift (2013): Honda factory paint code `B584P`, Deep Sapphire Blue II Metallic (screen reference approximately `#001E40`), registration plate `Т717СЕ 125`; scene `scenes/vehicles/honda_crz_zf2_procedural.tscn`.
- The Honda colour is represented as a dark blue metallic approximation. A display swatch is not a calibrated paint match; final appearance needs comparison under the game lighting and, ideally, a verified OEM paint sample.

Both procedural scenes are covered by headless validation for curved body mesh/material, brake hardware, four wheel nodes and the Honda's exact plate text. CI has passed the Godot 4.8 import and smoke test after these geometry changes. The visual result has not yet been inspected in a real-time rendered device capture. It is not yet a selectable in-game vehicle; the current main scene still spawns the Levorg. Per-vehicle wheelbase, mass and chassis tuning should be configured before adding a car-selection screen.


## Vehicle showroom preview

A dedicated inspection scene is available at `scenes/vehicle_showroom.tscn`.
Open it in Godot and run it to inspect the current Levorg VM4 and Honda CR-Z ZF2 procedural models side by side under a staged lighting setup. It does not replace `scenes/main.tscn` and is not used as the game's startup scene.

The current procedural pass includes lofted body shells, vehicle-specific proportions, exterior character-line and grille details, glass, lights, wheel assemblies, brake discs/calipers, basic right-hand-drive cabin geometry, and the user-specified registration plates. These are still procedural blockout meshes rather than scanned/OEM production meshes; inspect the showroom on-device before treating proportions, materials or visual quality as final.
