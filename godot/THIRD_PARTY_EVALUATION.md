# Racing foundation evaluation

This note records the integration decision and the concrete inspection of Kenney's source. The canonical Nakhodka route and our vehicle simulation remain authoritative.

## Kenney Starter Kit Racing — inspected source

Source: https://github.com/KenneyNL/Starter-Kit-Racing

Pinned source revision inspected: `2f2e5f2646dda89cb21d4e8539bab60c6e955dc8`.

- Engine target: Godot 4.6; project license MIT. Included 3D models, sprites and sounds are stated to be CC0; the skid sound is separately credited to Landeplage and stated CC0.
- The vehicle scene is `scenes/vehicle.tscn`; it instances `scripts/vehicle.gd`, a default GLB, smoke particles, skid/engine/impact audio, a `RigidBody3D` sphere and a `RayCast3D`.
- The controller is deliberately arcade-style: a 1000 kg sphere with high angular damping and a single ground ray, with the visual body positioned separately. It is not a wheel-by-wheel suspension/tire simulation and must not replace our existing four-wheel raycast controller.
- The sample course in `scenes/main.tscn` is a `GridMap` built from a mesh library. We will not use it as the Nakhodka route: our canonical GeoJSON route remains unchanged.
- The README's model adapter convention expects a `body` plus four named wheel nodes (`wheel-front-left`, `wheel-front-right`, `wheel-back-left`, `wheel-back-right`). This is a useful art-rig convention for later Levorg/CR-Z models.
- Useful reusable ideas: replaceable vehicle art, smoke/skid presentation, engine/impact/skid audio, and sample low-poly props. These are candidates for selective porting, not a wholesale game replacement.
- The pinned source has now passed an automated Godot 4.8 import and headless main-scene smoke test in both its original Forward Plus configuration and an isolated Mobile-renderer copy. The Mobile run emits expected SSAO/SSIL unsupported-feature warnings because the sample environment enables those Forward+-only effects. This establishes project import/runtime startup compatibility in headless CI, not visual quality or device compatibility.

## Seerban godot-vehicle — physics reference

Source: https://github.com/Seerban/godot-vehicle

- Engine target: Godot 4.6; repository code is MIT licensed.
- More useful as a vehicle-physics reference: individual raycast wheels, suspension spring/damping, anti-roll behavior, per-wheel longitudinal/lateral tire grip, drivetrain bias, engine output, braking, drag, and downforce.
- The project is WIP and its full game depends on a global singleton, custom component resources, Terrain3D, and other assets with separate attribution/license requirements.
- Do not copy the entire game or its external art pack. Port only self-contained physics concepts/classes after checking dependencies and adapting coordinate conventions.

## First selective integration pass (2026-12-17)

- Added two rear-wheel skid-smoke emitters to the project-owned four-wheel vehicle controller. They activate only while the handbrake is held, the vehicle is moving, rear tire lateral slip exceeds the threshold, and the wheel has ground contact. They shut off when contact is lost.
- The effect is implemented with native `CPUParticles3D` and a small unshaded alpha billboard mesh. This avoids Forward+-only particle features and external runtime dependencies, making it suitable for the Mobile renderer and offline builds.
- The smoke effect is a native adaptation of the Kenney sample's skid-smoke presentation, not a copied Kenney binary asset. The vehicle now also supports the Kenney `engine.ogg` and `skid.ogg` loops. Android CI stages those two files from the pinned upstream revision before Godot import/export, and they are bundled into the APK for offline playback. The source files are not duplicated in Git; their CC0 and Landeplage credit notes are recorded in `godot/audio/kenney/THIRD_PARTY_NOTICES.md`.
- Extended `validate_game.gd` to require exactly two rear-wheel smoke emitters in addition to the existing four wheel meshes, chassis and camera. Audio nodes are optional when source assets are not staged (for example in the headless source-only validation job); Android packaging stages them before import.
- Device visual/performance validation on Poco F3 remains outstanding. Smoke density, alpha blending and CPU cost need an on-device check before tuning for release.

## Integration decision and safeguards

1. Keep the canonical 261-vertex route and 41 ordered Yandex checkpoints unchanged.
2. Keep our existing four-wheel raycast vehicle controller as the simulation base; do not substitute Kenney's sphere controller.
3. Evaluate Kenney as a visual/effects/audio asset source. Before copying its binary assets, pin the exact source revision and preserve its MIT/CC0 notices and third-party sound credit.
4. Build a dedicated adapter scene for each final vehicle model. The model must not own physics; it attaches to our existing chassis/physics rig.
5. Validate the imported asset project under Godot 4.8 Mobile and on Poco F3 / Adreno 650 before enabling it in the shipping scene.
6. The game must remain fully offline. No runtime asset downloads or network dependencies.

## Project baseline

- Godot 4.8 stable, Mobile renderer, experimental branch only until device validation.
- First Android performance target: Poco F3 / Adreno 650.
- The route, road generation, terrain, collision, vehicle simulation and mobile controls remain project-owned.
- Third-party models, textures, audio, plugins, and scripts require explicit license records. Never assume that a repository's MIT code license also covers assets credited to other creators.


## Godot 4.8 compatibility research (documentation checked 2026-12-17)

Official references:
- Kenney Starter Kit Racing asset listing: https://store.godotengine.org/asset/kenney/starter-kit-racing/
- Godot 4.6 to 4.7 migration guide: https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.7.html
- Godot 4.7 to 4.8 migration guide: https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.8.html
- Godot 4.8 renderer overview: https://docs.godotengine.org/en/4.8/tutorials/rendering/renderers.html

Findings:
- Kenney's official asset listing identifies Godot 4.6 as its minimum/target version, labels the asset unstable/experimental, and describes its arcade controller, GridMap track and CC0 art/audio. It does not certify Godot 4.8 specifically.
- Godot's 4.6-to-4.7 migration guide says migration is relatively safe for most games/apps. Its listed GDScript incompatibility includes a RichTextLabel ImageUpdateMask enum rename; the Kenney controller and vehicle scene inspected so far do not use RichTextLabel.
- Godot's 4.7-to-4.8 migration guide says migration is relatively safe for most games/apps. The listed removed GDScript methods are GDScriptTextDocument editor stubs, not normal runtime vehicle APIs. Other listed changes concern Image compression API and editor/GDExtension behavior; no known use has been found in the inspected Kenney runtime controller/vehicle scene.
- This is a source-level risk assessment, not proof of import/runtime compatibility. Kenney's project uses Forward Plus, while this project targets Mobile. Godot's renderer documentation confirms Mobile and Forward+ differ in feature/performance support; materials, shaders, lighting, shadows, particles and environment must be checked under Mobile.
- Automated compatibility result (2026-12-17): pinned revision 2f2e5f2646dda89cb21d4e8539bab60c6e955dc8 imported successfully with Godot 4.8.0 in both Forward Plus and Mobile renderer configurations. The Mobile copy's main scene also passed a headless runtime smoke test. No import or GDScript parse blocker was observed. The only renderer-specific warnings were that SSAO and SSIL are unavailable in Mobile. This does not certify visual rendering, frame rate, touch controls, physics feel, or compatibility on Poco F3; those still require device testing.
- Keep the asset's upstream metadata unchanged. Record only the verified scope above; do not claim visual/device compatibility until tested on Poco F3. Before selective runtime porting, disable or replace Forward+-only SSAO/SSIL in the Mobile environment and evaluate glow, shadows and particle effects.


## Automated compatibility test

Workflow: https://github.com/26alex261981-creator/night-drive-game/actions/workflows/kenney-compatibility.yml

- The workflow downloads only the pinned Kenney revision into temporary CI directories; it does not modify the shipping project or introduce runtime network access.
- Godot 4.8 original-project import: passed.
- Godot 4.8 Mobile-copy import: passed.
- Godot 4.8 Mobile main-scene headless smoke test: passed.
- Expected warnings: SSAO is supported only by Forward+/Compatibility; SSIL is supported only by Forward+. The sample main-environment.tres enables both. Mobile adaptation should remove/replace these effects, not switch the Nakhodka project back to Forward+.
- CI success is not a substitute for a visual/device test on the Poco F3.
