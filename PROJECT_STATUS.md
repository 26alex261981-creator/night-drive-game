# PROJECT STATUS — Nakhodka Road Race

Обновлено: 2026-12-22. Единственная рабочая ветка: `main`. Источник истины: `CURRENT/README.md`, `CURRENT/WORKFLOW.md`, `CURRENT/manifest.json`.

## Главная контрольная сборка пользователя
- **APK #894**, versionCode 894, versionName 0.1.0.
- Run: `51004305874`; исходный commit: `754300b687076c1eefec8b02b7ae60c9839b4921`.
- Artifact: `17525380232`; создан `2026-12-22T08:02:58Z` (около 18:03 UTC+10), что совпадает с сообщённой загрузкой на телефон около 18:05.
- APK SHA-256: `355a8307444135e3a0ea873925e16e8bcf3afa3f55e71aa74f67b76f55453326`.
- Package `com.nakhodka.roadrace`, version `0.1.0 (894)`.
- Подпись: v1=false, v2=true, v3=true. Это установленная пользователем контрольная версия, но не релиз с полной подписью.
- [GitHub Actions run #894](https://github.com/26alex261981-creator/night-drive-game/actions/runs/51004305874).

## Ветка
- `main` восстановлена на точный исходный commit APK #894 `754300b687076c1eefec8b02b7ae60c9839b4921`.
- Предыдущая документационная main сохранена в `archive/pre-installed-apk-baseline-2026-12-22`.
- Предыдущий main до первой консолидации сохранён в `archive/pre-consolidation-main-2026-12-22`.
- APK #902 (run `51010665755`, SHA `888e44a92a84aa8463da4343c55852ab7a8f75f7`) более поздний, но пользователь не обозначил его как сборку, загруженную около 18:05. Он остаётся отдельной резервной/сравнительной версией, не baseline.
- Другие ветки классифицированы в `archive/BRANCH_ARCHIVE_INDEX.md`; физическое удаление refs не выполнено.

## Сохранность исходников
Трасса, DEM, roads/buildings GeoJSON, исходная центральная линия, anchors/forks/projection/reports, генераторы/валидаторы, Godot scenes/scripts/addons, утверждённые GLB, оригинальные WAV, UI и notices сохраняются. Ничего не удалять и не перемещать ради уборки веток.

## Текущий этап — только звук
Продолжать изменения только по аудио Honda CR-Z и Subaru Levorg, генерации loops, playback, микшированию и аудио-проверкам. Не менять трассу, DEM, дорожную геометрию, окружение, машины/GLB/визуал, физику и управление без нового прямого согласования.
Проверка аудио на физическом телефоне: PENDING.
Новая APK для текущих изменений: NOT BUILT.

## Следующая сессия
Прочитать CURRENT README/WORKFLOW/manifest и этот статус; получить актуальный HEAD main с GitHub; сравнить с baseline APK #894. Не выбирать APK #902 по признаку более высокого номера.
