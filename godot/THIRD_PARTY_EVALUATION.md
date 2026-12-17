# Racing foundation evaluation

This note records why the project is not being replaced wholesale by a third-party demo.

## Kenney Starter Kit Racing

Source: https://github.com/KenneyNL/Starter-Kit-Racing

- Engine target: Godot 4.6; MIT project license.
- Included vehicle/track models and sounds are stated to be CC0.
- Useful reusable material: simple vehicle presentation, skid/smoke effects, audio examples, and low-poly props.
- Not suitable as the core simulation or track foundation: its vehicle motion is arcade-style and based around a physics sphere; its sample course is a GridMap. Replacing our canonical 261-point route with that GridMap would violate the project requirements and is not planned.

## Seerban godot-vehicle

Source: https://github.com/Seerban/godot-vehicle

- Engine target: Godot 4.6; repository code is MIT licensed.
- More useful as a vehicle-physics reference: individual raycast wheels, suspension spring/damping, anti-roll behavior, per-wheel longitudinal/lateral tire grip, drivetrain bias, engine output, braking, drag, and downforce.
- The project is explicitly WIP and its full game depends on a global singleton, custom component resources, Terrain3D, and other assets with separate attribution/license requirements.
- Do not copy the entire game or its external art pack. Evaluate and port only the self-contained physics concepts/classes after checking their dependencies and adapting coordinate conventions to this project.

## Project decision

- Keep the Nakhodka route and road generation independent of third-party track editors.
- Use Godot 4.8 stable with the Mobile renderer as the Android baseline; validate on Poco F3 / Adreno 650 before locking the renderer.
- Prefer a modular custom AWD raycast vehicle setup inspired by the more complete wheel/tire model, with replaceable licensed GLB vehicle art.
- Treat third-party models, textures, audio, plugins, and scripts as separate assets with explicit license records. Never assume that a repository's MIT code license also covers assets credited to other creators.
