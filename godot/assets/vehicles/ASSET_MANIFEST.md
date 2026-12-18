# Canonical project state — 18 December 2026

This is the only active working line for the Nakhodka Road Race project.

## Active project
- Repository: 26alex261981-creator/night-drive-game
- Active working branch: `work/dec18-baseline`
- Working HEAD at the time of this manifest update: `a5fafdab66f5fd4928fc5b6741b921bed92a05d9`
- Historical verified Android build: GitHub Actions run #130, ID `50222424472`
- Build branch: `feature/road-surface-pass`
- Build commit: `01ad4ee0a137af5f2a03ce1ac3fdd3d187cf8abf`
- Run #130 succeeded on 18 Dec 2026, 04:08–04:11 UTC (14:08–14:11 Nakhodka time).

Use `work/dec18-baseline` for all further development. Do not start from `main`, old releases, or any other historical branch. `feature/road-surface-pass` is retained only as the immutable source reference for successful build #130; do not develop on it.

Branches explicitly not to use: `feature/offline-nakhodka-world`, `fix/android-signing-diagnostics`, `godot-dev`, `main`, and `upgrade/godot-4.8-mobile-renderer`. They are historical branches, not alternate project versions. Do not switch to them or merge their contents into the active line unless the user explicitly asks.

## The only canonical 3D vehicle models

The two current Library files are the only approved working GLBs. All earlier numbered candidates, prototype files, and intermediate ZIP packages were retired from the Library.

### Honda CR-Z ZF2, 2013
- Canonical Library file: `honda_2013_ready(5).glb`
- Vehicle paint: Honda B584P — Deep Sapphire Blue Pearl II.
- GLB material name explicitly identifies `Honda_B584P_Deep_Sapphire_Blue_II_Pearl`.
- Registration node/material: `Plate_Т717СЕ 125`; front and rear plate nodes are present.
- Preserve accepted body geometry, plate geometry/placement, proportions, and scale.
- Do not substitute B504P or RP46P.
- Visual target: near-black blue in shadow (#050A18), deep sapphire in light (#12357A), restrained violet pearl at grazing angles (#2E1A5E), fine dense pearl and glossy clearcoat.

### Subaru Levorg VM4, 2014
- Canonical Library file: `subaru_2014_ready(5).glb`
- Required paint: Subaru E8H — Galaxy Blue Metallic (dark blue).
- Registration node/material: `Plate_Р490ОК 125`; front and rear plate nodes are present.
- Preserve accepted body geometry, plate geometry/placement, proportions, and scale.
- Do not alter Subaru during Honda paint iterations.

## Godot import policy
- Stable project-local filenames when importing: `honda_crz_zf2_2013_B584P.glb` and `subaru_levorg_vm4_2014_E8H.glb`.
- The two GLBs currently exist in the Library; they have not yet been copied into this Git branch. Do not claim that they are already bundled in the Godot project.
- Copy only these two exact approved GLBs into `godot/assets/vehicles/` when preparing the next project commit.
- Update vehicle scenes to reference project-local assets only after both files are present and verified.
- Keep the source GLBs unchanged; record future asset changes in Git commits.

## Track state and validation
- Continue from the route data in `work/dec18-baseline`, not from older route prototypes.
- The route validation report in this baseline has a misleading `validated` status: its reported mean step is about 30.575 m, maximum step about 146.78 m, and it contains a duplicate point. The route-source report rejects the candidates against the stricter density limits. Do not call the route fully validated or finished until its geometry passes the density checks while preserving the 41 original map anchors.
- Do not replace the real road with an interpolated placeholder.

## Cleanup rule
Treat the two GLBs above and the current project line above as the only active working state. Do not resurrect or browse retired model candidates or historical branches when continuing this project.
