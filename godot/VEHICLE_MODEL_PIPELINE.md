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

- Godot 3D convention: vehicle forward is local `-Z`, up is `+Y), left/right is `-X/+X`.
- Model root origin should be centered between the axles, on the longitudinal centerline, at the ground plane.
- Use meters. The current physics chassis is approximately 4.45 m long and 1.82 m wide; tune the imported art to the real vehicle dimensions rather than scaling the physics body to fit an incorrectly authored model.
- Apply object transforms in the source DCC tool before export. Avoid animation tracks on the wheel nodes; the game controller owns steering and wheel contact placement.
- Body and wheel meshes should use mobile-friendly materials and reasonable texture sizes. Avoid unnecessary transparent surfaces and high-cost shader features.

## Current limitation

No final Levorg GLB has been committed or assigned yet. The adapter and an automated fixture test are in place, but the live game still uses its procedural fallback until a correctly prepared model is supplied. This document does not claim that a finished Subaru model exists.
