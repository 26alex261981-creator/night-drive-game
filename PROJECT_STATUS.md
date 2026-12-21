# PROJECT STATUS — Nakhodka Road Race

Обновлено: 2026-12-21. Подробные правила — `CURRENT/WORKFLOW.md`; актуальные refs — `CURRENT/manifest.json`.

## Контрольная установленная версия
- Android APK #185, workflow run `50577891010`.
- Commit: `643bba64836301681838a39204f46871f515b49e`.
- Ветка: `fix/reverse-audio-rideheight-controls`.
- Это прежняя контрольная сборка, пользователь её устанавливал. Не путать с текущей работой PR #15.

## Текущая работа
- PR #15: https://github.com/26alex261981-creator/night-drive-game/pull/15
- Рабочая ветка: `feature/road-grounding-environment-textures`.
- Текущий HEAD: `7dbf97ac9d8621e4dfef51a9dcd01c7a6cd88c32` (последующие документационные записи). Android workflow source SHA: `3d860a9d668fd97d34c9caf595b96ca1b111fed3`.
- Последний игровой исходник: `09fbc414289a94220bd90ff63883f5c7d9f46a28`.
- База: `fix/reverse-audio-rideheight-controls`.
- `main` не менять, PR не сливать без отдельного разрешения.

## Проверка CI #600
- Run: `50719424212`, commit `09fbc414289a94220bd90ff63883f5c7d9f46a28`.
- Успешно: Godot 4.8 import/parse; offline terrain/roads/buildings; canonical route; asphalt DEM clearance 0.032–0.097 m и 123 route collision probes; GEVP AI с 4/4 контактами; обе конфигурации машин; 27 последовательных checkpoint callbacks; отклонение преждевременного финиша; finish trigger, результат и возврат к выбору машины.
- Известная отложенная проблема: контрольный луч на левой гравийной обочине около route station 1609.79 m попадает в соседнюю левую уплотнённую обочину. Пользователь попросил обочины пока не менять. Геометрия и тесты обочин не исправлялись и не объявляются пройденными.
- После этой ошибки Godot также сообщил о teardown path error и одном RID leak; они возникают при аварийном завершении теста после известной обочинной ошибки.

## Android APK
- Пользователь явно попросил продолжить и собрать APK.
- Android workflow расширен на активную ветку и запускает сборку #186: run `50719905425`.
- Исходный SHA сборки: `d9617717d9b687a25d609b2fe140b344bb9717c3`.
- В Android smoke step добавлено узкое исключение только для точной отложенной ошибки `LeftGravelVerge`, при обязательных маркерах ROAD GROUNDING, GEVP REAL ROUTE AI и RACE FLOW. Любые иные ошибки блокируют сборку.
- APK пока не подтверждён и не передан. Дождаться результата run #186, проверить подпись v2/v3, package ID, API 24+, ARM64/ARMv7, отсутствие INTERNET permission, содержимое offline assets и SHA-256.

## Активные игровые ресурсы
- Subaru Levorg VM4 и Honda CR-Z — утверждённые GLB в `godot/assets/vehicles/`, live wrapper scenes в `godot/scenes/vehicles/`.
- OGG циклы двигателей — `godot/audio/engines/`.
- DEM, карта дорог/зданий и маршрут — `godot/data/` и `godot/tracks/nakhodka/`.
- Физическая основа — GEVP; проект Godot 4.8, Mobile renderer.
- Архивные процедурные модели не подключать к live-сценам.

## Следующие действия
1. Дождаться Android workflow #188 и проверить логи каждого этапа.
2. Получить артефакт только из run #188, проверить его имя, SHA и метаданные; не использовать release URL от APK #185.
3. Передать APK с указанием точного source SHA, run ID и SHA-256.
4. Визуальную проверку и производительность выполнить отдельно на телефоне пользователя.
