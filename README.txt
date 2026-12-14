# Ночной заезд — Android project

Это мобильная аркадная гонка с управлением касанием. `index.html` — автономная браузерная версия.
Папка `android-project` — проект Android Studio с WebView-обёрткой.

## Как запустить игру прямо на телефоне
Откройте `index.html` в браузере Android (или перенесите файл на телефон). Удобнее всего — открыть через Chrome.

## Как собрать APK
1. Откройте папку `android-project` в Android Studio на компьютере.
2. Дождитесь синхронизации Gradle и установки Android SDK 35.
3. Build → Build Bundle(s) / APK(s) → Build APK(s).
4. APK появится в `app/build/outputs/apk/debug/`.

В текущей среде Android SDK/Gradle отсутствуют, поэтому готовый APK здесь собрать не удалось.
