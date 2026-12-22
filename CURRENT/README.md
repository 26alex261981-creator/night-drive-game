# CURRENT — единственная актуальная точка входа

**Основная и единственная рабочая ветка: `main`.** Репозиторий: `26alex261981-creator/night-drive-game`.

- Текущий закреплённый исходный commit: `86d092ba898e649c18eb9cde0ac43f5cc2b71854` (до обновления этих манифестов).
- Проект: Godot 4.8, Android, Mobile renderer; корень проекта `godot/`.
- Сохранённый APK для отката: build #902, run `51010665755`, commit `888e44a92a84aa8463da4343c55852ab7a8f75f7`, artifact `17526279410`. Это резервная сборка, не финальный релиз: v2/v3 подписи подтверждены, v1 — нет.
- Предыдущий HEAD `main` сохранён в `archive/pre-consolidation-main-2026-12-22`.
- Аудио-работа продолжается только в звуковых файлах, аудио-скриптах и необходимых шагах CI. **Не менять трассу, DEM, дорожную геометрию, машины, GLB, сцены машин и их визуальные параметры без отдельного нового согласования.**

## Обязательное чтение в начале каждой сессии
1. `CURRENT/README.md`
2. `CURRENT/WORKFLOW.md`
3. `CURRENT/manifest.json`
4. `PROJECT_STATUS.md`

Всегда получать фактический HEAD `main` с GitHub и указывать точный ref при чтении файлов. Не продолжать работу с исторических веток.

## Не удалять — основные данные и исходники
- Трасса: `godot/tracks/nakhodka/` (route, 41 anchors, forks, projection, source report, validation).
- Геоданные: `godot/data/` (DEM и manifest, roads/buildings GeoJSON), исходная линия `data/route-centerline.geojson`.
- Генераторы и проверки трассы: `tools/`, включая build, DEM crosscheck, route validation.
- Игра: `godot/project.godot`, `godot/scenes/`, `godot/scripts/`, `godot/addons/gevp/`, `godot/export_presets.cfg`.
- Утверждённые машины и сцены: `godot/assets/vehicles/`, `godot/scenes/vehicles/`.
- Оригинальные WAV-записи в корне и аудиоресурсы `godot/audio/`.
- UI, материалы, лицензии и манифесты.

Эти материалы не являются мусором и не подлежат чистке при архивировании веток.

## Ветки
Все ветки, кроме `main`, считать историческими/архивными и не использовать для новых изменений. Индекс исходных refs и SHA находится в `archive/BRANCH_ARCHIVE_INDEX.md`. Удаление старых refs не выполнено: используемый GitHub-интерфейс не предоставляет безопасной операции удаления веток. Не утверждать, что они физически удалены.
