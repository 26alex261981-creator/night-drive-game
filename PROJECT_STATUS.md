# PROJECT STATUS — Nakhodka Road Race

Обновлено: 2026-12-20. Подробные правила — `CURRENT/WORKFLOW.md`; актуальные refs — `CURRENT/manifest.json`.

## Контрольная установленная версия
- Android APK #185, workflow run `50577891010`.
- Commit: `643bba64836301681838a39204f46871f515b49e`.
- Ветка: `fix/reverse-audio-rideheight-controls`.
- Пользователь скачал и установил этот APK.
- Прямая ссылка: https://github.com/26alex261981-creator/night-drive-game/releases/download/android-latest/NakhodkaRoadRace.apk

## Текущая работа — без APK
- PR #15: https://github.com/26alex261981-creator/night-drive-game/pull/15
- Рабочая ветка: `feature/road-grounding-environment-textures`.
- Последний коммит: `6bfa3fdd3c1387dbee775735e16eac97896a9379`.
- База: `fix/reverse-audio-rideheight-controls`.
- Меняется привязка асфальта к DEM, высота дорожной разметки/обочинных объектов, детализация грунта, травы, папоротников и зданий.
- Добавлены фасадные детали и ветви широколиственных деревьев как геометрия, не только текстуры.
- Стартовая линия обновлена: шахматная разметка по высоте DEM, верхняя арка и надпись «СТАРТ»; финиш проверяется отдельно.
- APK для этих изменений не собирался. Пользователь просил пока работать только с исходниками.

## Проверки PR #15
- Import/parse: успешно.
- Offline terrain/roads/buildings validation: успешно.
- Canonical route validation: успешно.
- Copernicus GLO-30 cross-check: успешно.
- Smoke test: успешный CI на точном HEAD ещё не получен; предыдущие запуски #523–#525 продолжаются на более ранних SHA. Текущая ветка добавила проверку ветвей деревьев; дождаться CI на актуальном HEAD.
- Следовательно, текущие изменения дороги/текстур пока НЕ считать полностью проверенными и не сливать до успешного CI и визуальной проверки.

## Активные игровые ресурсы
- Subaru Levorg VM4 и Honda CR-Z — утверждённые GLB в `godot/assets/vehicles/`, live wrapper scenes в `godot/scenes/vehicles/`.
- OGG циклы двигателей — `godot/audio/engines/`.
- DEM, карта дорог/зданий и маршрут — `godot/data/` и `godot/tracks/nakhodka/`.
- Игровые скрипты и аддон — `godot/scripts/`, `godot/addons/gevp/`.
- Полный список и правила — `CURRENT/README.md`.

## Следующие действия
1. Проверить завершение CI #528 на code SHA `6bfa3fdd3c1387dbee775735e16eac97896a9379` (документационные коммиты не меняют игровые исходники).
2. Исправить все реальные ошибки, если появятся; не подменять smoke-test заглушками.
3. Провести отдельную визуальную оценку дороги на DEM и новых текстур.
4. Сохранить текущую ветку/PR до проверки; APK не собирать до прямой просьбы пользователя.
5. Старые ветки и PR пока не удалены. Перед очисткой сравнить уникальные коммиты; не затрагивать baseline #185, рабочую ветку PR #15 и `main`.
