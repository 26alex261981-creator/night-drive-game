# PROJECT STATUS — Nakhodka Road Race

Обновлено: 2026-12-22. Единственная рабочая ветка: `main`. Машиночитаемое состояние: `CURRENT/manifest.json`.

## Единая рабочая версия
- Основная ветка: `main`.
- Исходный commit при консолидации: `86d092ba898e649c18eb9cde0ac43f5cc2b71854`.
- Предыдущий HEAD main сохранён: `archive/pre-consolidation-main-2026-12-22`.
- Рабочая копия-источник при консолидации: `fix/road-geometry-terrain-audio-bundle`.
- Все остальные ветки объявлены историческими/архивными. Индекс имён и SHA: `archive/BRANCH_ARCHIVE_INDEX.md`. Физическое удаление refs не выполнено из-за отсутствия безопасной операции удаления в доступном GitHub-интерфейсе.

## Резервная APK
- APK #902, run `51010665755`, source SHA `888e44a92a84aa8463da4343c55852ab7a8f75f7`.
- Artifact: `17526279410`; [скачать из GitHub Actions](https://github.com/26alex261981-creator/night-drive-game/actions/runs/51010665755/artifacts/17526279410).
- Package: `com.nakhodka.roadrace`, version `0.1.0 (902)`.
- Подпись: v1=false, v2=true, v3=true. Это резерв, не финальный релиз.
- В Android workflow на source commit `86d092b...` добавлено требование v1/v2/v3. Сборка на этом commit ещё не подтверждена.

## Сохранность трассы и игры
Все данные трассы остаются в репозитории:
- `godot/tracks/nakhodka/`: маршрут, 41 anchors, forks, projection, source report и validation report.
- `godot/data/`: DEM tiles и manifest, дороги и здания GeoJSON.
- `data/route-centerline.geojson`: исходная центральная линия.
- `tools/`: генераторы маршрута/DEM и проверки.
- Сохранены Godot project/scenes/scripts, GEVP addon, утверждённые GLB и vehicle scenes, UI, оригинальные WAV, аудио и лицензии.
- Удаление/перемещение этих ресурсов запрещено при архивировании веток.

## Текущий этап — только звук
- Продолжать работу только над оригинальными записями Honda CR-Z и Subaru Levorg, подготовкой петель, аудиологикой, микшированием и проверками.
- Не менять трассу, DEM, уклоны, дорожные меши/коллизии/обочины, окружение, машины, GLB, визуал машин, физику или управление без нового прямого согласования.
- Ранее CI подтверждал подготовку/загрузку WAV-петель; это не заменяет прослушивание на реальном Android.
- Проверка аудио на физическом устройстве: PENDING.
- Новая APK для текущего main: NOT BUILT / NOT VERIFIED.

## Правило следующей сессии
Прочитать `CURRENT/README.md`, `CURRENT/WORKFLOW.md`, `CURRENT/manifest.json`, этот файл; затем получить фактический HEAD `main` с GitHub. Не выбирать другие ветки и не считать, что между сессиями выполнялась фоновая работа.
