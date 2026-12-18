# Vehicle model asset manifest

This project continues from the verified 18 December 2026 Android build.

## Immutable project baseline
- Repository: 26alex261981-creator/night-drive-game
- Baseline commit: 01ad4ee0a137af5f2a03ce1ac3fdd3d187cf8abf
- Baseline branch: feature/road-surface-pass
- Working branch created from that exact commit: work/dec18-baseline
- Successful GitHub Actions run: #130 (run ID 50222424472)

Do not restart from main or replace this baseline with an older release.

## Canonical vehicle assets to preserve

### Honda CR-Z ZF2, 2013
- Required factory paint: Honda B584P — Deep Sapphire Blue Pearl II.
- Do not substitute B504P or RP46P.
- Visual target: near-black blue in shadow (#050A18), deep sapphire in light (#12357A), restrained violet pearl at grazing angles (#2E1A5E), fine dense pearl and glossy clearcoat.
- Registration: Т717СЕ 125.
- Keep existing plate geometry, placement, proportions and vehicle scale unchanged.
- A prior B584P candidate was produced as `honda_2013_B584P_ready.glb` in the working files. The later `honda_2013_ready(5).glb` is not accepted as canonical until its paint code is verified; do not silently use it if it is B504P.

### Subaru Levorg VM4, 2014
- Required paint: Subaru E8H — Galaxy Blue Metallic (dark blue).
- Registration: Р490ОК 125.
- Keep the accepted plate geometry and placement unchanged.
- Latest ready model candidate in the Library: `subaru_2014_ready(5).glb`.

## Import policy
- Keep these source GLBs in this directory when the exact final binaries are available.
- Use stable filenames: `honda_crz_zf2_2013_B584P.glb` and `subaru_levorg_vm4_2014_E8H.glb`.
- Preserve source GLBs; do not overwrite them during Godot import or later model iterations.
- Update the Godot vehicle scenes to reference these project-local assets only after both files are present and verified.
- Never change the Subaru while iterating on Honda paint.
- Record future asset changes in Git commits so the approved pair remains recoverable.

## Import status
This manifest is committed first to reserve the canonical paths and preserve the decisions. The binary GLB payloads have not yet been copied into this Git branch; do not treat the procedural vehicle scenes or this manifest as proof that the source GLBs are already bundled.
