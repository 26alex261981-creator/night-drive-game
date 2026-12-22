# CURRENT — единственная актуальная точка входа

**Основная и единственная рабочая ветка: `main`.** Репозиторий: `26alex261981-creator/night-drive-game`.

## Главная контрольная версия — APK, установленный около 18:05
- APK build/versionCode: **894**, versionName `0.1.0`.
- GitHub Actions run: `51004305874`, run #894.
- Ветка и исходный commit сборки: `fix/road-geometry-terrain-audio-bundle`, `754300b687076c1eefec8b02b7ae60c9839b4921`.
- APK artifact ID: `17525380232`, размер архива: 157,466,759 bytes.
- Время создания артефакта: `2026-12-22T08:02:58Z` (18:02:58 UTC+10), совпадает с сообщённой пользователем загрузкой на телефон около 18:05.
- APK SHA-256: `355a8307444135e3a0ea873925e16e8bcf3afa3f55e71aa74f67b76f55453326`.
- Package: `com.nakhodka.roadrace`; Android label: Nakhodka Road Race.
- [Открыть run #894 и артефакты](https://github.com/26alex261981-creator/night-drive-game/actions/runs/51004305874).
- APK artifact download: https://github.com/26alex261981-creator/night-drive-game/actions/runs/51004305874/artifacts/17525380232
- Подпись APK: v1=false, v2=true, v3=true. Это подтверждённая установленная контрольная сборка, но не релизный APK по требованию полной подписи.

## Текущее состояние веток
- Единственная рабочая ветка: `main`.
- `main` восстановлена ровно на исходный commit APK #894: `754300b687076c1eefec8b02b7ae60c9839b4921`.
- Предыдущий main с документационными изменениями сохранён в `archive/pre-installed-apk-baseline-2026-12-22`.
- APK #902 сохранён отдельно как более поздняя, но не установленная контрольная сборка: run `51010665755`, source SHA `888e44a92a84aa8463da4343c55852ab7a8f75f7`, backup branch `backup/last-apk-2026-12-22-build-902`. Не подменять им APK #894.
- Старый main до консолидации сохранён в `archive/pre-consolidation-main-2026-12-22`.
- Остальные ветки считать историческими/архивными; индекс — `archive/BRANCH_ARCHIVE_INDEX.md`. Физическое удаление старых refs не выполнено, доступные операции не предоставляют безопасного удаления веток.

## Текущий этап — только звук
Продолжаем с исходников APK #894. Разрешены только оригинальные записи, аудиопетли, аудиологика, микширование, звуковые проверки и необходимые аудио-CI. Не менять трассу, DEM, уклоны, дорожную геометрию/коллизии, окружение, GLB, модели, сцены машин, визуальные параметры, физику или управление без нового прямого согласования.

## Не терять исходники
Сохранять в репозитории:
- `godot/tracks/nakhodka/` — маршрут, 41 anchors, forks, projection, route source/validation reports;
- `godot/data/` — DEM tiles и manifest, roads/buildings GeoJSON;
- `data/route-centerline.geojson` и `tools/` — исходные данные, генераторы и проверки трассы;
- `godot/project.godot`, export presets, сцены, скрипты, GEVP addon;
- утверждённые GLB и wrapper scenes;
- оригинальные WAV, игровые аудиофайлы, UI, лицензии и notices.
Ничего из этого не удалять и не перемещать при архивировании веток.

## Начало каждой новой сессии
Прочитать этот файл, `CURRENT/WORKFLOW.md`, `CURRENT/manifest.json`, `PROJECT_STATUS.md`; затем получить фактический HEAD `main` и сверить его с manifest. Всегда читать файлы с точным ref.
