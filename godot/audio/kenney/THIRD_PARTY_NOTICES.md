# Kenney Starter Kit Racing audio notices

Source: https://github.com/KenneyNL/Starter-Kit-Racing
Pinned revision: `2f2e5f2646dda89cb21d4e8539bab60c6e955dc8`

The Android CI workflow stages only the tire-skid effect from this source:

- `audio/skid.ogg` — CC0 1.0 Universal; sound effect credited upstream to Landeplage.

Vehicle engine loops are prepared from the project's own Honda CR-Z and Subaru Levorg source recordings. The Android build creates separate seamless idle WAV loops for each car before Godot import. No Kenney engine loop is used for either vehicle.

The skid effect is bundled inside the APK at build time. The game does not download audio assets or make network requests at runtime.
