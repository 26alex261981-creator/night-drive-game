# WORKFLOW — обязательный порядок работы

## 1. Каноническая версия и единственная рабочая ветка
- Репозиторий: `26alex261981-creator/night-drive-game`.
- Единственная рабочая ветка: `main`.
- Каноническая контрольная сборка пользователя: Android APK #894 / versionCode 894.
- Её source SHA: `754300b687076c1eefec8b02b7ae60c9839b4921`.
- GitHub Actions run: `51004305874`; APK artifact: `17525380232`.
- Артефакт создан `2026-12-22T08:02:58Z` (около 18:03 UTC+10), пользователь сообщил о загрузке на телефон около 18:05.
- APK SHA-256: `355a8307444135e3a0ea873925e16e8bcf3afa3f55e71aa74f67b76f55453326`.
- `main` должна начинать рабочую историю от source SHA #894. Документационные коммиты после него допустимы, если игровой baseline не подменён.
- Предыдущая документационная main сохранена в `archive/pre-installed-apk-baseline-2026-12-22`.
- APK #902 (run `51010665755`, SHA `888e44a92a84aa8463da4343c55852ab7a8f75f7`) — отдельная более поздняя сборка, НЕ контрольная версия, которую пользователь отметил временем 18:05.
- Старый main сохранён в `archive/pre-consolidation-main-2026-12-22`.
- Другие ветки исторические/архивные, не использовать для новых изменений. Индекс: `archive/BRANCH_ARCHIVE_INDEX.md`. Физически они не удалены.

## 2. Текущий этап — только звук
Разрешено: оригинальные записи Honda CR-Z/Subaru Levorg, подготовка loop, аудио-скрипты, playback, микширование, уровни, pitch/RPM, аудио-тесты и необходимые CI.
Запрещено без нового прямого согласования: изменения трассы, маршрута, DEM, уклонов, road meshes/collisions/shoulders, окружения, GLB/моделей/визуала автомобилей, vehicle physics и управления.
Если аудиозадача требует изменения неаудиофайла, ограничить его строго интеграцией звука.

## 3. Сохранность проекта
Не удалять и не перемещать:
- `godot/tracks/nakhodka/` (route.geojson, anchors.txt, forks.json, projection.json, route_sources_report.json, route_validation.json);
- `godot/data/` (DEM tiles + manifest, roads/buildings GeoJSON);
- `data/route-centerline.geojson`, `tools/` (route/DEM builders, validators);
- Godot project, export presets, scenes, scripts, GEVP addon;
- утверждённые vehicle GLB и wrapper scenes;
- оригинальные WAV, игровые audio resources, UI, licenses/notices.
Сохранять стабильные `res://` paths.

## 4. Порядок работы
1. Прочитать CURRENT README, WORKFLOW, manifest, PROJECT_STATUS.
2. Получить фактический HEAD `main`; читать/менять только точный ref `main`.
3. Сверять с контрольным APK #894 (source SHA + APK SHA-256); не считать APK #902 базой.
4. Проверять исходные аудиозаписи, генератор, controller, AudioStreamPlayers, импорты, workflow и тесты.
5. Проверять loop seam, click/pop, RMS/peak, отсутствие провалов, idle/throttle/acceleration/coast/road-speed behavior отдельно для каждой машины.
6. CI подтверждает техническую работу, но не заменяет реальное прослушивание на Android. Не объявлять device audio verified без факта.
7. APK выпускать только по согласованию. Перед выдачей проверить source SHA, package, versionCode, offline assets, подписи v1/v2/v3 и SHA-256.
8. После изменения обновлять CURRENT manifest и PROJECT_STATUS; незавершённые проверки помечать PENDING.

## 5. Проверенные данные APK #894
- Package `com.nakhodka.roadrace`, versionName `0.1.0`, versionCode `894`.
- APK SHA-256 `355a8307444135e3a0ea873925e16e8bcf3afa3f55e71aa74f67b76f55453326`.
- Подписи: v1=false, v2=true, v3=true. Это установленный baseline, но не релиз по требованию полной подписи.
- APK #902 позже появился в GitHub, но пользователь обозначил именно сборку около 18:05 как последнюю установленную.
- В новой сессии не считать, что фоновая работа выполнялась между обращениями; сверять GitHub/CI заново.
