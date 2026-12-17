# Kenney Starter Kit Racing audio notices

Source: https://github.com/KenneyNL/Starter-Kit-Racing
Pinned revision: `2f2e5f2646dda89cb21d4e8539bab60c6e955dc8`

The Android CI workflow stages only these source files into the Godot project before import/export:

- `audio/engine.ogg` — CC0 1.0 Universal.
- `audio/skid.ogg` — CC0 1.0 Universal; sound effect credited upstream to Landeplage.

The upstream README states that included 3D models and sounds are CC0. The skid sound is separately credited to Landeplage and is also stated to be CC0. See the upstream README and license for the full notices.

The audio files are bundled inside the APK at build time. The game does not download assets or make network requests at runtime. The source audio is staged by CI from the pinned upstream archive and is not duplicated in this repository.
