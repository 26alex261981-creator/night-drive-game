# Canonical project state — 19 December 2026

## Active project
- Repository: 26alex261981-creator/night-drive-game
- Active working branch: `work/dec18-baseline`
- Baseline: build #150, with the approved vehicle GLBs added in the next commit.
- Do not develop from `main` or historical branches.

## Approved production vehicle assets
The following approved GLBs are stored in `godot/assets/vehicles/` and are the only vehicle visuals to use:
- `subaru_levorg_vm4_2014_E8H.glb` — Subaru Levorg VM4, 2014, E8H Galaxy Blue Metallic; rear/front registration `Р490ОК 125`.
- `honda_crz_zf2_2013_B584P.glb` — Honda CR-Z ZF2, 2013, B584P Deep Sapphire Blue Pearl II; rear/front registration `Т717СЕ 125`.

The original GLB geometry, materials, proportions, and plate meshes are preserved. Do not replace these assets with procedural stand-ins or alter the source GLBs.

## Godot integration
- Race and showroom scenes load the approved GLBs through `godot/scenes/vehicles/*_glb.tscn` wrappers.
- The imported models contain merged wheel geometry rather than four named wheel pivots. The controller therefore renders the complete imported vehicle as one visual assembly.
- Vehicle physics, collision, suspension probes, steering, drivetrain, AI, camera, audio and touch controls remain in the existing controller and are not modified by the visual integration.
- The old procedural scenes/scripts remain available as historical fallback assets but are no longer selected by the race or showroom.

## Track state and validation
- Continue from the route data in `work/dec18-baseline`.
- The route validation report in this baseline has a misleading `validated` status: its reported mean step is about 30.575 m, maximum step about 146.78 m, and it contains a duplicate point. The route-source report rejects the candidates against stricter density limits. Do not call the route fully validated or finished until its geometry passes density checks while preserving the 41 original map anchors.
- Do not replace the real road with an interpolated placeholder.
