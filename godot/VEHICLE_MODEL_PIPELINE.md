# Vehicle model integration contract

## Active production assets
- Subaru Levorg VM4 2014: `assets/vehicles/subaru_levorg_vm4_2014_E8H.glb`, E8H Galaxy Blue Metallic, plates Р490ОК 125.
- Honda CR-Z ZF2 2013: `assets/vehicles/honda_crz_zf2_2013_B584P.glb`, B584P Deep Sapphire Blue Pearl II, plates Т717СЕ 125.
- Active wrappers: `scenes/vehicles/levorg_vm4_glb.tscn` and `scenes/vehicles/honda_crz_zf2_glb.tscn`.

## Integration
The imported GLB scenes are complete visual assemblies. Their wheel geometry is merged and does not expose four independently animated wheel pivots. `VehicleController` therefore keeps its own four physics wheel probes, chassis collision, suspension, tire forces, steering, drivetrain, AI, camera, audio and touch controls, while rendering the GLB as a single static visual assembly.

Do not replace the active GLBs with procedural blockouts. Historical procedural files are archived in `archive/legacy-procedural/`.

## Lighting and reverse
- Red brake sections are emissive when braking.
- Negative drive input remains reverse movement.
- Reverse movement must not set the white reverse-lamp emission channel.
- Add regression checks for reverse movement and disabled reverse-lamp illumination separately.

## Known visual limitation
Because the source GLBs merge wheel geometry, individual visual wheel rotation/steering animation is not currently possible without editing/re-exporting the source models or splitting wheel meshes. The physics wheel probes remain active.

## Validation
After any model or controller change:
1. Run Godot 4.8 import and headless smoke tests.
2. Verify both GLB wrappers, front/rear registration meshes, original rear-lamp materials, and showroom instantiation.
3. Verify braking and reverse states separately.
4. Build Android APK and test on device; CI success alone is not a physical-device test.
