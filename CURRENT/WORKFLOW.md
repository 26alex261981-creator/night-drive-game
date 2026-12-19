# Workflow — Nakhodka Road Race

## Branch policy
- Current integration branch: `release/clean-start-screen-and-gameplay`.
- Baseline working branch: `work/dec18-baseline`.
- The changes in this integration branch must be validated before they are considered release-ready.
- Do not modify `main` without a separate explicit request.
- Preserve `backup/vehicles-original-no-lighting`; never rewrite it.

## Active project
- Godot 4.8 project: `godot/`.
- Main scene: `res://scenes/main.tscn`.
- Android package: `com.nakhodka.roadrace`.
- Runtime is offline; all required assets must be packaged in the project.

## Active vehicle assets
- Subaru Levorg VM4 2014: `godot/assets/vehicles/subaru_levorg_vm4_2014_E8H.glb`, E8H, plate Р490ОК 125.
- Honda CR-Z ZF2 2013: `godot/assets/vehicles/honda_crz_zf2_2013_B584P.glb`, B584P, plate Т717СЕ 125.
- Active wrappers are the `*_glb.tscn` scenes.
- Procedural blockouts are archived in `godot/archive/legacy-procedural/` and must not be reconnected to the live race scene.

## Route contract
- Use `godot/tracks/nakhodka/route.geojson` and 41 original anchors.
- Current report: 178 vertices, ~5472.93 m, mean step ~30.92 m, max step ~146.78 m, max anchor offset ~9.807 m.
- No interpolation or RDP simplification was used.
- Do not replace the real road with placeholder geometry.

## Splash screen
- Local artwork: `godot/assets/ui/nakhodka_loading_splash.jpg.b64`.
- The runtime decodes the base64 JPEG locally; no network access is required.
- Test file existence, JPEG decode, texture creation, title display and vehicle-selection buttons.

## Driving and rear lamps — explicit behavior
- Reverse driving remains enabled. Negative drive input and the Android touch button «НАЗАД» must continue to move the vehicle backwards.
- White reverse-lamp illumination is intentionally disabled. Reverse input must not illuminate white sections of either imported rear lamp.
- Red brake lamps remain active and brighten when the brake input is pressed.
- Test these as separate conditions for Subaru and Honda, for player and AI where applicable:
  1. forward driving;
  2. reverse drive input moves the car backwards;
  3. reverse lamp shader level remains zero;
  4. braking brightens red brake sections;
  5. releasing the brake returns red lamps to idle.

## Vehicle geometry and known limitation
The imported GLBs contain merged wheel geometry. Four physics wheel probes, suspension and steering remain active, but independent visual wheel spin/steering is not currently available. Do not claim visual wheel animation is complete.

## Validation and release
1. Confirm exact branch HEAD.
2. Run Godot 4.8 import/headless validation and smoke tests.
3. Run Android APK export and integrity checks on the same commit SHA.
4. Inspect the exact generated APK and report its run number and SHA.
5. Test installation, launch, menu, both cars, road, camera, reverse drive and brake lamps on a physical Android device. CI is not a substitute for this test.
6. Update `CURRENT/manifest.json` only after the checks finish; never pre-mark a pending build as verified.

## Archive and cleanup policy
- Keep only active production GLBs in the live vehicle scenes.
- Old procedural prototypes are retained under `godot/archive/legacy-procedural/` for recovery/reference.
- Keep route source data, DEM, local map data, validation scripts and build tools; these are active development inputs, not junk.
- Do not delete history, backup branches, source map anchors, offline resources or validation tools as part of cleanup.
