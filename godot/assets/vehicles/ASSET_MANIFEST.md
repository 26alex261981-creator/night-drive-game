# Vehicle asset manifest — 22 December 2026

## Project branch policy
- Canonical project branch: `main`.
- This manifest records the approved vehicle assets at consolidation and is informational only.
- Current work phase is audio-only. Do not alter these GLB assets, wrapper scenes, materials, plates, lighting or vehicle visuals without a new explicit request.
- Route and project-wide source-of-truth pointers: `CURRENT/README.md`, `CURRENT/WORKFLOW.md`, `CURRENT/manifest.json`.

## Active approved production assets
These are the only vehicle visuals used by the current race and showroom scenes.

| Vehicle | GLB | Factory color | Registration |
|---|---|---|---|
| Subaru Levorg VM4 2014 | `subaru_levorg_vm4_2014_E8H.glb` | E8H Galaxy Blue Metallic | Р490ОК 125 |
| Honda CR-Z ZF2 2013 | `honda_crz_zf2_2013_B584P.glb` | B584P Deep Sapphire Blue Pearl II | Т717СЕ 125 |

## Integration details
- Wrapper scenes: `scenes/vehicles/levorg_vm4_glb.tscn`, `scenes/vehicles/honda_crz_zf2_glb.tscn`.
- Race and showroom load the imported GLBs.
- Source GLB geometry, materials and plates are preserved.
- The GLBs have merged wheel geometry; the controller retains four independent physics wheel probes, but visual wheel rotation is not yet implemented.
- Old procedural models/scenes are archived in `archive/legacy-procedural/` and are not active.

## Rear lighting
- Original red rear-lamp sections are used for running/brake emission.
- Brake input brightens the red stop sections.
- Reverse drive remains available, but white reverse-lamp emission is intentionally disabled.
- CI smoke tests cover both cars. Visual appearance still requires on-device confirmation.

## Track
The route validation report records 178 vertices over approximately 5.473 km, mean vertex step 30.92 m, maximum step 146.78 m, and maximum anchor offset 9.807 m across 41 original anchors. No RDP simplification or interpolation was used.
