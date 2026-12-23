# CURRENT — единственная актуальная точка входа

**Единственная рабочая ветка: `work/verified-apk-1301`.**  
**Контрольная сборка: Android APK №1301.** Не трактовать номер 1301 как версию 13.0.1.

## Зафиксированная рабочая сборка №1301
- Source branch: `audio/fix-ogg-engine-runtime-2026-12-22`.
- Source commit: `298086eee6a502413fda0978cd5b7f71bbe3c55e`.
- GitHub Actions run ID: `51218627258`, workflow run number: `301`.
- Run: https://github.com/26alex261981-creator/night-drive-game/actions/runs/51218627258
- APK package: `com.nakhodka.roadrace`.
- APK size: 168,958,740 bytes.
- APK SHA-256: `f81f0b00d164bdc9c0abd30603ae31217f77b826d8ba2c4fe64f25655e77ea61`.
- Artifact ID: `17613578975`.
- Пользователь установил сборку №1301 на Android и подтвердил, что звук работает.

## Правила ветвления
- Все новые изменения делать только в `work/verified-apk-1301`.
- `main` синхронизирована с рабочей веткой и служит read-only зеркалом для Graphify, которому на текущем тарифе доступна индексация default branch. Не коммитить работу напрямую в `main`.
- `audio/fix-ogg-engine-runtime-2026-12-22` — сохранённая ветка происхождения APK №1301; не использовать её как рабочую.
- Все прочие ветки — архивная история. Их список находится в `archive/BRANCH_ARCHIVE_INDEX.md`; не брать оттуда изменения без отдельного согласования.
- Исходная вершина прежней `main` сохранена в `archive/main-pre-1301-reset-2026-12-23`.
- Физическое удаление branch refs недоступно через подключённые GitHub-инструменты. Старые refs сохранены, но исключены из рабочего процесса.

## Graphify
Graphify Free не позволяет выбрать произвольную ветку для индексации. Поэтому `main` приведена к тому же исходному дереву, что и `work/verified-apk-1301`; переиндексация запущена. До завершения индекса не считать прежний граф на старом commit актуальным.

## Что сохраняем
Не удалять и не перемещать:
- исходные записи `Subaru sound.wav`, `honda sound.wav`;
- четыре активных OGG-слоя в `godot/audio/engines/library/`;
- GLB Subaru Levorg и Honda CR-Z и их wrapper scenes;
- трассу, 41 anchor, forks, projection, validation reports;
- DEM, roads/buildings GeoJSON, исходную центральную линию;
- Godot project, сцены, скрипты, GEVP addon, инструменты генерации и проверки.

При уборке удалены только четыре точные дублирующие копии OGG из корня `godot/`: они совпадали по Git blob SHA с активными файлами в библиотеке и не использовались скриптами или сценами. Исходные WAV и активные OGG сохранены.

## Контроль изменений
- APK №1301 не пересобирался и не изменялся.
- Геометрия трассы, DEM, окружение, модели, физика и управление не менялись.
- Перед следующей задачей прочитать этот файл, `CURRENT/WORKFLOW.md`, `CURRENT/manifest.json` и `PROJECT_STATUS.md`.
