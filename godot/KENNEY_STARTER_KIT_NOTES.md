# Kenney Starter Kit Racing — integration notes

The original asset pack is pinned as a Git submodule at:
- https://github.com/KenneyNL/Starter-Kit-Racing
- Commit: 2f2e5f2646dda89cb21d4e8539bab60c6e955dc8

License:
- Source/template code: MIT (retain the upstream LICENSE).
- Included models, textures, and sounds: CC0 as stated by Kenney.

Important compatibility note:
- The upstream Starter Kit project currently declares Godot 4.6 as its minimum and is marked unstable in the Godot Asset Store.
- This game remains on Godot 4.5.1 for now. Do not replace the Nakhodka main scene, project settings, route, or vehicle controller with the starter kit's demo project.
- Treat the submodule as a source library. We will selectively instance compatible GLB models and use CC0 audio in our own scenes, after import validation. The Kenney truck/kart-style models are props/test assets, not substitutes for the intended Subaru Levorg and Honda CR-Z.

Git:
- Clone with `git clone --recurse-submodules`.
- For an existing checkout: `git submodule update --init --recursive`.
