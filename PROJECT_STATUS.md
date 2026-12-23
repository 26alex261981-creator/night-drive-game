# PROJECT STATUS — Nakhodka Road Race

Обновлено: 2026-12-23. Единственная рабочая ветка: `work/verified-apk-1301`. Контрольная сборка пользователя: **APK №1301**.

## Рабочая контрольная сборка
- Build number: **1301** (не версия 13.0.1).
- Source branch: `audio/fix-ogg-engine-runtime-2026-12-22`.
- Source commit: `298086eee6a502413fda0978cd5b7f71bbe3c55e`.
- GitHub Actions run ID: `51218627258`, workflow run number: `301`.
- APK package: `com.nakhodka.roadrace`.
- APK size: 168,958,740 bytes.
- APK SHA-256: `f81f0b00d164bdc9c0abd30603ae31217f77b826d8ba2c4fe64f25655e77ea61`.
- Пользователь установил APK №1301 и подтвердил, что звук работает.

## Приведение репозитория в порядок
- Единственная рабочая ветка — `work/verified-apk-1301`.
- `main` выровнена с рабочей веткой и используется только как read-only зеркало для Graphify.
- Старый HEAD main сохранён в `archive/main-pre-1301-reset-2026-12-23`.
- Исторические refs сохранены в GitHub и перечислены в `archive/BRANCH_ARCHIVE_INDEX.md`; физически удалить refs доступные GitHub-инструменты не позволяют.
- Graphify Free не индексирует произвольные named branches; `main` синхронизирована с рабочей веткой. Graphify готов: snapshot `c7ad89927f462d6987182565ae86c71529d67527`, 635 узлов / 994 связи. После snapshot менялась только документация, игровой код не менялся.

## Что было удалено
Удалены только четыре точные дублирующие OGG-копии из корня `godot/`: `engine_idle_loop.ogg`, `engine_cruise_loop.ogg`, `engine_rev_loop.ogg`, `turbo_engine_loop.ogg`. Их Git blob SHA совпадали с файлами в `godot/audio/engines/library/`, а игровые скрипты/сцены используют пути к библиотеке. Исходные WAV и активные OGG сохранены.

## Что сохранено
- Оригинальные записи `Subaru sound.wav`, `honda sound.wav`.
- Активные OGG-слои Honda/Subaru в `godot/audio/engines/library/`.
- GLB Honda CR-Z B584P и Subaru Levorg E8H, wrapper scenes.
- Реальная трасса, 41 anchor, forks, projection и validation reports.
- DEM tiles/manifest, roads/buildings GeoJSON, route centerline.
- Godot project, scenes, scripts, GEVP addon, инструменты генерации/проверки, UI и notices.

## Не изменялось
- APK №1301 не пересобирался.
- Трасса, продольный профиль, поперечные уклоны, DEM, road geometry/collisions, окружение, автомобили, физика и управление не менялись.
- Текущий cleanup ограничен документацией, ветвлением и удалением четырёх проверенных дубликатов.

## Правило следующей работы
Перед задачей прочитать `CURRENT/README.md`, `CURRENT/WORKFLOW.md`, `CURRENT/manifest.json`; работать только от актуального HEAD `work/verified-apk-1301`. Новые изменения и APK не смешивать с контрольной сборкой №1301.
