# Nakhodka Road Race — основной проект Godot

- Godot 4.8 stable, Mobile renderer.
- Main scene: `res://scenes/main.tscn`.
- Android package: `com.nakhodka.roadrace`.
- Ветки и HEAD определяются только по `CURRENT/README.md`, `CURRENT/WORKFLOW.md` и `CURRENT/manifest.json` в корне репозитория. Не использовать старое имя ветки из этого файла как указание для checkout.

## Активные автомобили
- `assets/vehicles/subaru_levorg_vm4_2014_E8H.glb` — Subaru Levorg VM4 2014, E8H, Р490ОК 125.
- `assets/vehicles/honda_crz_zf2_2013_B584P.glb` — Honda CR-Z ZF2 2013, B584P, Т717СЕ 125.
- Wrapper scenes: `scenes/vehicles/*_glb.tscn`.
- Старые процедурные блок-ауты не используются; они сохранены в `archive/legacy-procedural/`.

## Стартовый экран
- Artwork: `assets/ui/nakhodka_loading_splash.jpg.b64`.
- Декодируется из base64 JPEG в рантайме, чтобы поставляться внутри APK и работать офлайн.
- Выбор автомобиля встроен в стартовый экран.

## Трасса и офлайн-ресурсы
- Каноническая трасса: `tracks/nakhodka/route.geojson`.
- Контрольные точки: `tracks/nakhodka/anchors.txt` (41 точка).
- DEM: `data/dem/`.
- Локальные дороги и здания: `data/nakhodka-roads.geojson`, `data/nakhodka-buildings.geojson`.
- Runtime не должен обращаться к сети.

## Игровые системы
- `scripts/main.gd` — трасса, выбор машины, HUD, контрольные точки, соперник и сенсорное управление.
- `scripts/vehicle_controller.gd` — физика, управление, камера, звук и стоп-сигналы.
- `scripts/road_builder.gd`, `terrain_builder.gd`, `context_builder.gd` — дорога, рельеф и окружение.
- Задний ход автомобиля реализован отрицательным drive input; белые фонари заднего хода намеренно не загораются.
- Красные стоп-сигналы активируются тормозом.

## Колёса и ограничения
Импортированные GLB содержат объединённые меши колёс. Физические raycast-контакты, подвеска и руление работают независимо, но визуальное вращение/анимация каждого колеса ещё не реализованы.

## Проверки
GitHub Actions выполняет Godot import/headless validation, smoke tests и Android export. Успешный CI не заменяет установку и проверку APK на физическом Android-устройстве.
