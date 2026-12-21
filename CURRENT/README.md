# CURRENT — актуальное состояние проекта

**Это единственная стартовая точка для продолжения разработки.** Перед чтением любых исходников сначала прочитать этот файл, затем `CURRENT/WORKFLOW.md` и `CURRENT/manifest.json`.

## Репозиторий и ветки
- Репозиторий: `26alex261981-creator/night-drive-game`.
- Проект Godot: `godot/`, Godot 4.8, Mobile renderer.
- Главная сцена: `godot/scenes/main.tscn`.
- Последняя установленная пользователем контрольная сборка: Android APK #185, run `50577891010`, commit `643bba64836301681838a39204f46871f515b49e`, ветка `fix/reverse-audio-rideheight-controls`.
- APK #185: https://github.com/26alex261981-creator/night-drive-game/releases/download/android-latest/NakhodkaRoadRace.apk
- База для текущей работы: `fix/reverse-audio-rideheight-controls`.
- Текущая рабочая ветка изменений дороги/окружения: `feature/road-grounding-environment-textures`, PR #15.
- Текущий HEAD рабочей ветки: `7dbf97ac9d8621e4dfef51a9dcd01c7a6cd88c32` (документация). Android workflow source SHA: `3d860a9d668fd97d34c9caf595b96ca1b111fed3`; игровой исходник: `09fbc414289a94220bd90ff63883f5c7d9f46a28`.
- В окружении добавлены геометрические детали фасадов и настоящие ветви деревьев, встроенные в общий mesh для сохранения малого числа draw calls.
- Стартовая линия теперь выполнена шахматной разметкой по DEM с отдельной надписью «СТАРТ» и верхней аркой; финиш сохраняет собственную арку и маркировку.
- **Пользователь разрешил APK 21.12.2026.** Android workflow #186 запущен/ожидает выполнения на SHA `d9617717d9b687a25d609b2fe140b344bb9717c3`; пока не считать APK собранным, пока артефакт не получен и не проверен.

## Активные игровые ресурсы
- Машины: `godot/assets/vehicles/subaru_levorg_vm4_2014_E8H.glb`, `godot/assets/vehicles/honda_crz_zf2_2013_B584P.glb`.
- Сцены-обёртки: `godot/scenes/vehicles/levorg_vm4_glb.tscn`, `godot/scenes/vehicles/honda_crz_zf2_glb.tscn`.
- Двигатели в игре: `godot/audio/engines/subaru_levorg_engine_loop.ogg`, `godot/audio/engines/honda_crz_engine_loop.ogg`.
- Стартовый арт: `godot/assets/ui/main_menu_background.png`; загрузочная заставка: `godot/assets/ui/nakhodka_loading_splash.jpg.b64`.
- Маршрут: `godot/tracks/nakhodka/route.geojson`; DEM, дороги и здания: `godot/data/`; исходная центральная линия также хранится в `data/route-centerline.geojson`.
- Скрипты игры: `godot/scripts/`; аддон физики: `godot/addons/gevp/`.

## Что не подключать как игровые ресурсы
- `archive/legacy-procedural/` — старые процедурные прототипы машин, только архив.
- Корневые `honda sound.wav` и `Subaru sound.wav` — исходные записи, не runtime-аудиофайлы; игра использует OGG в `godot/audio/engines/`.
- `tools/` — инструменты генерации/проверки, не runtime-контент.
- `CURRENT/` и `PROJECT_STATUS.md` — документация, не игровые ресурсы.
- Любые другие ветки, кроме явно названных выше, не использовать как основу без отдельного сравнения истории и файлов.

## Важные правила
- Не менять `main` без отдельного прямого согласования.
- Не подменять утверждённые GLB процедурными моделями.
- Не удалять DEM, route GeoJSON, локальные здания/дороги, аудио, модели, сцены или проверочные инструменты как «мусор».
- Состояние «проверено» ставить только после успешного CI на точном HEAD; физическую проверку телефона отмечать отдельно.
- Старые ветки не удалены: сначала безопасно сверять и архивировать/удалять только при наличии соответствующего инструмента. Не переписывать их ради косметики.
